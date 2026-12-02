package com.cinerok.cinerok

import androidx.media3.common.Effect
import androidx.media3.effect.GaussianBlur

internal object CineRokEffectFactory {
    fun create(
        effectStack: List<*>,
        outputWidth: Int,
        outputHeight: Int,
        evaluateMotion: (Int, Double, Float, Float, Float, Int) -> DoubleArray,
    ): List<Effect> {
        val output = mutableListOf<Effect>()
        for (effectData in effectStack
            .filterIsInstance<Map<*, *>>()
            .sortedBy { (it["position"] as? Number)?.toInt() ?: 0 }
        ) {
            if (effectData["enabled"] as? Boolean == false) continue
            val parameters = effectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            fun parameter(name: String, default: Float): Float =
                (parameters[name] as? Number)?.toFloat() ?: default
            val mix = ((effectData["mix"] as? Number)?.toFloat() ?: 1f)
                .coerceIn(0f, 1f)
            when (effectData["effectId"] as? String) {
                "FX001" -> {
                    val mode = parameter("mode", 0f).toInt().coerceIn(0, 7)
                    val intensity = (parameter("intensity", 100f) / 100f).coerceIn(0f, 1f)
                    val speed = parameter("speed", 0.5f).coerceIn(0f, 1f)
                    val direction = parameter("direction", 0f)
                    val seed = parameter("seed", 1f).toInt().coerceAtLeast(0)
                    output.add(
                        CineRokRgbSplitEffect(
                            mode = mode,
                            intensity = intensity,
                            speed = speed,
                            directionDegrees = direction,
                            seed = seed,
                            redOffsetPercent = parameter("redOffset", 1.5f),
                            blueOffsetPercent = parameter("blueOffset", 1.5f),
                            mix = mix,
                            motionAt = { frameTimeUs ->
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
                        intensity = (parameter("intensity", 35f) / 100f).coerceIn(0f, 1f),
                        frequency = parameter("frequency", 8f),
                        sliceSizePercent = parameter("sliceSize", 8f),
                        rgbOffsetPercent = parameter("rgbOffset", 1.5f),
                        noisePercent = parameter("noise", 20f),
                        seed = parameter("seed", 1f).toInt(),
                        mix = mix,
                    ),
                )
            }
        }
        return output
    }
}
