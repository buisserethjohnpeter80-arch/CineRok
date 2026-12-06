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
        runtimeParameters: MutableMap<String, AtomicReference<Map<*, *>>>? = null,
        effectTimeOffsetUs: () -> Long = { 0L },
        effectTimeBaseUs: () -> Long = { 0L },
        effectTimeScale: () -> Double = { 1.0 },
        strictRgbRendering: Boolean = false,
        strictGlitchRendering: Boolean = false,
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
        for (effectData in effectStack
            .filterIsInstance<Map<*, *>>()
            .sortedBy { (it["position"] as? Number)?.toInt() ?: 0 }
        ) {
            if (effectData["enabled"] as? Boolean == false) continue
            val instanceKey = runtimeKey(effectData)
            val effectState = runtimeParameters?.getOrPut(instanceKey) {
                AtomicReference(effectData)
            } ?: AtomicReference(effectData)
            effectState.set(effectData)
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
                                )
                            }
                        } else {
                            CineRokDigitalGlitchEffect(
                                effectData = effectState,
                                timeAt = ::effectLocalTimeUs,
                            )
                        },
                    )
                }
            }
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
                "${runtimeKey(effectData)}:$effectId:${effectData["position"]}"
            }

    private fun runtimeKey(effectData: Map<*, *>): String =
        (effectData["instanceId"] as? String)
            ?: "${effectData["position"]}:${effectData["effectId"]}"
}
