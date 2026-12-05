package com.cinerok.cinerok

import androidx.media3.common.Effect
import androidx.media3.effect.GaussianBlur
import java.util.concurrent.atomic.AtomicReference

internal object CineRokEffectFactory {
    fun create(
        effectStack: List<*>,
        outputWidth: Int,
        outputHeight: Int,
        evaluateMotion: (Int, Double, Float, Float, Float, Int) -> DoubleArray,
        runtimeParameters: MutableMap<String, AtomicReference<Map<*, *>>>? = null,
    ): List<Effect> {
        val output = mutableListOf<Effect>()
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
            val parameters = effectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            fun parameter(name: String, default: Float): Float =
                (parameters[name] as? Number)?.toFloat() ?: default
            val mix = ((effectData["mix"] as? Number)?.toFloat() ?: 1f)
                .coerceIn(0f, 1f)
            when (effectData["effectId"] as? String) {
                "FX001" -> {
                    output.add(
                        CineRokRgbSplitEffect(
                            effectData = effectState,
                            motionAt = { mode, frameTimeUs, intensity, speed, direction, seed ->
                                evaluateMotion(
                                    mode,
                                    frameTimeUs.coerceAtLeast(0L) / 1_000_000.0,
                                    intensity,
                                    speed,
                                    direction,
                                    seed,
                                )
                            },
                        ),
                    )
                }
                "FX002" -> {
                    val outputScale = minOf(outputWidth, outputHeight) / 1080f
                    val sigma = parameter("radius", 8f).coerceIn(0f, 30f) * outputScale * mix
                    if (sigma > 0.01f) output.add(GaussianBlur(sigma))
                }
                "FX003" -> output.add(
                    CineRokDigitalGlitchEffect(
                        effectData = effectState,
                    ),
                )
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
                val base = "${runtimeKey(effectData)}:$effectId:${effectData["position"]}"
                if (effectId != "FX002") base else {
                    val parameters = effectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
                    "$base:${parameters["radius"]}:${effectData["mix"]}"
                }
            }

    private fun runtimeKey(effectData: Map<*, *>): String =
        (effectData["instanceId"] as? String)
            ?: "${effectData["position"]}:${effectData["effectId"]}"
}
