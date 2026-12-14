package com.cinerok.cinerok

import androidx.media3.common.Effect
import java.util.concurrent.atomic.AtomicReference

internal object CineRokEffectFactory {
    // Keep the known-good V2 path as the production default until V5 passes
    // device-level preview and export validation.
    private const val ENABLE_EXPERIMENTAL_FX003_V5 = false

    fun create(
        effectStack: List<*>,
        evaluateMotion: (Map<*, *>, Long, FloatArray) -> Unit,
        evaluateGlitchAnimation: (Map<*, *>, Long, FloatArray) -> Unit,
        evaluateCameraShake: (Map<*, *>, Long, Int, Int, FloatArray, FloatArray) -> Unit,
        evaluateCameraShakeMotionBlur: (
            Map<*, *>, Map<*, *>, Long, Int, Int, Double, Long, Long, Int,
            FloatArray, FloatArray,
        ) -> Unit,
        runtimeParameters: MutableMap<String, AtomicReference<Map<*, *>>>? = null,
        effectTimeOffsetUs: () -> Long = { 0L },
        effectTimeBaseUs: () -> Long = { 0L },
        effectTimeScale: () -> Double = { 1.0 },
        outputFrameRate: Double = 30.0,
        motionBoundsStartUs: Long = 0L,
        motionBoundsEndUs: Long = Long.MAX_VALUE,
        strictRgbRendering: Boolean = false,
        strictGlitchRendering: Boolean = false,
        strictStreakRendering: Boolean = false,
        strictLensRendering: Boolean = false,
        strictCameraShakeRendering: Boolean = false,
        strictMotionBlurRendering: Boolean = false,
        onLensRenderWarning: (String) -> Unit = {},
        onLensRenderRecovered: () -> Unit = {},
        onLightRenderWarning: (String) -> Unit = {},
        onLightRenderRecovered: () -> Unit = {},
        onMotionBlurRenderWarning: (String) -> Unit = {},
        onMotionBlurRenderRecovered: () -> Unit = {},
    ): List<Effect> {
        val output = mutableListOf<Effect>()
        fun effectLocalTimeUs(effectData: Map<*, *>, frameTimeUs: Long): Long {
            val scale = effectTimeScale().takeIf { it.isFinite() }
                ?.coerceAtLeast(0.0) ?: 1.0
            val offsetUs = effectTimeOffsetUs().coerceAtLeast(0L)
            val runtimeOffsetUs =
                (effectData["runtimeTimeOffsetUs"] as? Number)?.toLong() ?: 0L
            val clipTimeUs = ((frameTimeUs - offsetUs).coerceAtLeast(0L) * scale)
                .toLong()
            val effectLocalUs = (clipTimeUs - runtimeOffsetUs).coerceAtLeast(0L)
            return effectLocalUs + effectTimeBaseUs().coerceAtLeast(0L)
        }
        val orderedEffects = effectStack
            .filterIsInstance<Map<*, *>>()
            .sortedBy { (it["position"] as? Number)?.toInt() ?: 0 }
            .filter { it["enabled"] as? Boolean != false }
        var effectIndex = 0
        while (effectIndex < orderedEffects.size) {
            val effectData = orderedEffects[effectIndex]
            val instanceKey = runtimeKey(effectData)
            val effectState = runtimeParameters?.getOrPut(instanceKey) {
                AtomicReference(effectData)
            } ?: AtomicReference(effectData)
            effectState.set(effectData)
            val nextEffect = orderedEffects.getOrNull(effectIndex + 1)
            val nextBlurParameters =
                nextEffect?.get("parameters") as? Map<*, *> ?: emptyMap<Any, Any>()
            val nextBlurVersion = (nextEffect?.get("algorithmVersion") as? Number)?.toInt() ?: 1
            val nextMotionSource =
                (nextBlurParameters["motionSource"] as? Number)?.toInt() ?: 0
            val canUseCameraTransform = nextBlurVersion <= 1 || nextMotionSource != 2
            if (effectData["effectId"] == "FX007" &&
                nextEffect?.get("effectId") == "FX004" &&
                canUseCameraTransform
            ) {
                val blurKey = runtimeKey(nextEffect)
                val blurState = runtimeParameters?.getOrPut(blurKey) {
                    AtomicReference(nextEffect)
                } ?: AtomicReference(nextEffect)
                blurState.set(nextEffect)
                output.add(
                    CineRokCameraShakeMotionBlurEffect(
                        shakeData = effectState,
                        blurData = blurState,
                        timeAt = ::effectLocalTimeUs,
                        evaluateMotionBlur = { currentShake, currentBlur, localTimeUs, width, height, maxSamples, controls, motionOutput ->
                            evaluateCameraShakeMotionBlur(
                                currentShake,
                                currentBlur,
                                localTimeUs,
                                width,
                                height,
                                outputFrameRate,
                                motionBoundsStartUs,
                                motionBoundsEndUs,
                                maxSamples,
                                controls,
                                motionOutput,
                            )
                        },
                        strictRendering = strictMotionBlurRendering,
                        onRenderWarning = onMotionBlurRenderWarning,
                        onRenderRecovered = onMotionBlurRenderRecovered,
                    ),
                )
                effectIndex += 2
                continue
            }
            when (effectData["effectId"] as? String) {
                "FX001" -> {
                    output.add(
                        CineRokRgbSplitEffect(
                            effectData = effectState,
                            failOnRenderError = strictRgbRendering,
                            motionAt = { currentData, frameTimeUs, motionOutput ->
                                evaluateMotion(
                                    currentData,
                                    effectLocalTimeUs(currentData, frameTimeUs),
                                    motionOutput,
                                )
                            },
                        ),
                    )
                }
                "FX002" -> {
                    // Keep a stable two-pass shader graph while radius and mix
                    // change. Both passes read the same mutable state per frame.
                    output.add(CineRokGaussianBlurEffect(effectState, horizontal = true))
                    output.add(CineRokGaussianBlurEffect(effectState, horizontal = false))
                }
                "FX003" -> {
                    val animationAt = { currentData: Map<*, *>, frameTimeUs: Long, output: FloatArray ->
                        evaluateGlitchAnimation(currentData, frameTimeUs, output)
                    }
                    val presetVersion = (effectData["presetVersion"] as? Number)?.toInt() ?: 1
                    val parameters = effectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
                    val modules = (effectData["modules"] as? List<*>)
                        ?.filterIsInstance<String>()
                        ?.toSet()
                    val presetId = effectData["presetId"] as? String
                    val presetIndex = (parameters["preset"] as? Number)?.toInt() ?: 0
                    val effectAlgorithmVersion =
                        (effectData["algorithmVersion"] as? Number)?.toInt() ?: 0
                    val streakEnabled = (parameters["digitalStreakEnabled"] as? Number)
                        ?.toFloat()?.let { it >= 0.5f } == true
                    val streakVersion = (parameters["digitalStreakVersion"] as? Number)
                        ?.toInt() ?: 0
                    val isCyberGlitch = presetId == "cyber_glitch" ||
                        (presetId == null && presetIndex == 0)
                    val canRenderStreak = !ENABLE_EXPERIMENTAL_FX003_V5 &&
                        presetVersion >= 2 && effectAlgorithmVersion >= 5 &&
                        isCyberGlitch && (modules == null || "proceduralGraphics" in modules) &&
                        streakEnabled && streakVersion >= 1
                    val renderMode = (parameters["renderMode"] as? Number)?.toFloat() ?: 0f
                    val renderStreak = canRenderStreak && renderMode >= 0.5f
                    val graphicOverlayOnly = renderStreak && renderMode < 1.5f
                    output.add(
                        if (presetVersion >= 2) {
                            if (ENABLE_EXPERIMENTAL_FX003_V5) {
                                CineRokCompositeGlitchEffect(
                                    effectData = effectState,
                                    timeAt = ::effectLocalTimeUs,
                                    animationAt = animationAt,
                                    strictRendering = strictGlitchRendering,
                                )
                            } else {
                                CineRokCompositeGlitchStableV2Effect(
                                    effectData = effectState,
                                    timeAt = ::effectLocalTimeUs,
                                    animationAt = animationAt,
                                    bypassPixelDistortion = graphicOverlayOnly,
                                )
                            }
                        } else {
                            CineRokDigitalGlitchEffect(
                                effectData = effectState,
                                timeAt = ::effectLocalTimeUs,
                            )
                        },
                    )
                    if (renderStreak) {
                        output.add(
                            CineRokDigitalStreakEffect(
                                effectData = effectState,
                                timeAt = ::effectLocalTimeUs,
                                animationAt = animationAt,
                                strictRendering = strictStreakRendering,
                            ),
                        )
                    }
                }
                "FX012" -> {
                    output.add(
                        CineRokLensDistortionEffect(
                            effectData = effectState,
                            failOnRenderError = strictLensRendering,
                            timeAt = ::effectLocalTimeUs,
                            onRenderWarning = onLensRenderWarning,
                            onRenderRecovered = onLensRenderRecovered,
                        ),
                    )
                }
                "FX007" -> {
                    output.add(
                        CineRokCameraShakeEffect(
                            effectData = effectState,
                            timeAt = ::effectLocalTimeUs,
                            motionAt = evaluateCameraShake,
                            strictRendering = strictCameraShakeRendering,
                        ),
                    )
                }
                "FX004" -> {
                    val algorithmVersion =
                        (effectData["algorithmVersion"] as? Number)?.toInt() ?: 1
                    if (algorithmVersion >= 2) {
                        output.add(
                            CineRokOpticalFlowMotionBlurEffect(
                                effectData = effectState,
                                timeAt = ::effectLocalTimeUs,
                                outputFrameRate = outputFrameRate,
                                onRenderWarning = onMotionBlurRenderWarning,
                                onRenderRecovered = onMotionBlurRenderRecovered,
                            ),
                        )
                    } else {
                        val message =
                            "Motion Blur V1 needs an enabled Camera Shake effect immediately before it."
                        if (strictMotionBlurRendering) {
                            throw IllegalStateException(message)
                        }
                        runCatching { onMotionBlurRenderWarning(message) }
                    }
                }
                "FX008" -> {
                    output.add(
                        CineRokEchoMotionTrailsEffect(
                            effectData = effectState,
                            timeAt = ::effectLocalTimeUs,
                        ),
                    )
                }
                "FX013" -> {
                    output.add(
                        CineRokLightEffect(
                            effectData = effectState,
                            timeAt = ::effectLocalTimeUs,
                            onRenderWarning = onLightRenderWarning,
                            onRenderRecovered = onLightRenderRecovered,
                        ),
                    )
                }
            }
            effectIndex += 1
        }
        return output
    }

    fun updateRuntimeParameters(
        effectStack: List<*>,
        runtimeParameters: MutableMap<String, AtomicReference<Map<*, *>>>,
    ) {
        for (effectData in effectStack.filterIsInstance<Map<*, *>>()) {
            runtimeParameters[runtimeKey(effectData)]?.set(effectData)
        }
    }

    fun structureSignature(effectStack: List<*>): String =
        effectStack.filterIsInstance<Map<*, *>>()
            .sortedBy { (it["position"] as? Number)?.toInt() ?: 0 }
            .filter { it["enabled"] as? Boolean != false }
            .joinToString("|") { effectData ->
                val effectId = effectData["effectId"] as? String ?: ""
                val parameters = effectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
                val streakEnabled = (parameters["digitalStreakEnabled"] as? Number)
                    ?.toFloat()?.let { it >= 0.5f } == true
                val streakVersion = (parameters["digitalStreakVersion"] as? Number)
                    ?.toInt() ?: 0
                val streakModule = if (effectId == "FX003" && streakEnabled && streakVersion >= 1) {
                    ":streak:${effectData["presetId"]}:${parameters["preset"]}:" +
                        "${parameters["digitalStreakVersion"]}:" +
                        "${parameters["digitalStreakEnabled"]}:${parameters["renderMode"]}"
                } else {
                    ""
                }
                val motionBlurModule = if (effectId == "FX004") {
                    ":motionblur:${effectData["algorithmVersion"]}:" +
                        "${parameters["motionSource"]}:${parameters["quality"]}"
                } else {
                    ""
                }
                "${runtimeKey(effectData)}:$effectId:${effectData["position"]}$streakModule$motionBlurModule"
            }

    private fun runtimeKey(effectData: Map<*, *>): String =
        (effectData["instanceId"] as? String)
            ?: "${effectData["position"]}:${effectData["effectId"]}"
}
