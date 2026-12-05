package com.cinerok.cinerok

import androidx.media3.common.Effect
import java.util.concurrent.atomic.AtomicReference

internal object CineRokEffectFactory {
    fun create(
        effectStack: List<*>,
        evaluateMotion: (Int, Double, Float, Float, Float, Int, FloatArray) -> Unit,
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
            when (effectData["effectId"] as? String) {
                "FX001" -> {
                    output.add(
                        CineRokRgbSplitEffect(
                            effectData = effectState,
                            motionAt = { mode, frameTimeUs, intensity, speed, direction, seed, motionOutput ->
                                evaluateMotion(
                                    mode,
                                    frameTimeUs.coerceAtLeast(0L) / 1_000_000.0,
                                    intensity,
                                    speed,
                                    direction,
                                    seed,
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
                "${runtimeKey(effectData)}:$effectId:${effectData["position"]}"
            }

    private fun runtimeKey(effectData: Map<*, *>): String =
        (effectData["instanceId"] as? String)
            ?: "${effectData["position"]}:${effectData["effectId"]}"
}
