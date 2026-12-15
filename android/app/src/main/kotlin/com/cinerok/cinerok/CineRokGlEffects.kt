package com.cinerok.cinerok

import android.content.Context
import android.opengl.GLES20
import android.util.Log
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import androidx.media3.effect.RgbMatrix
import java.nio.ByteBuffer
import java.io.IOException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.sin
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt
import kotlin.math.tan

private const val COPY_OVERRIDE_TEXTURE_WIDTH = 20
private const val COPY_OVERRIDE_TEXTURE_HEIGHT = 2
internal val cineRokClipAnimationPresetIds = setOf(
    "elastic_impact",
    "cinematic_drift",
    "gravity_drop",
    "magnetic_snap",
    "liquid_motion",
    "perspective_3d",
    "rhythmic_pulse",
    "spiral_motion",
)

@OptIn(UnstableApi::class)
internal class CineRokClipAnimationEffect(
    private val clipData: Map<String, Any?>,
    private val clipDurationUs: Long,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_clip_animation_es2,
            fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Clip Animation",
        ) { program, presentationTimeUs, _, _ ->
            val localUs = presentationTimeUs.coerceIn(0L, clipDurationUs)
            val visual = evaluateClipAnimation(
                clipData,
                localUs,
                clipDurationUs,
            )
            program.setFloatUniform("uDx", visual[0])
            program.setFloatUniform("uDy", visual[1])
            program.setFloatUniform("uScale", visual[2].coerceIn(0.1f, 8f))
            program.setFloatUniform("uRotation", visual[3])
            program.setFloatUniform("uOpacity", visual[4].coerceIn(0f, 1f))
        }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private fun evaluateClipAnimation(
        clip: Map<String, Any?>,
        localUs: Long,
        durationUs: Long,
    ): FloatArray {
        var dx = 0f
        var dy = 0f
        var scale = 1f
        var rotation = 0f
        var opacity = 1f

        fun configuredDuration(animation: Any?): Long {
            val map = animation as? Map<*, *> ?: return 0L
            val id = map["presetId"] as? String ?: return 0L
            val configured = (map["durationUs"] as? Number)?.toLong() ?: 600000L
            return if (id !in cineRokClipAnimationPresetIds || configured <= 0L) {
                0L
            } else {
                configured
            }
        }

        var inDurationUs = configuredDuration(clip["animationIn"])
        var outDurationUs = configuredDuration(clip["animationOut"])
        val requestedDurationUs = inDurationUs + outDurationUs
        if (requestedDurationUs > durationUs && requestedDurationUs > 0L) {
            inDurationUs = (inDurationUs.toDouble() * durationUs / requestedDurationUs)
                .roundToInt().toLong().coerceIn(0L, durationUs)
            outDurationUs = durationUs - inDurationUs
        }

        fun entranceExit(animation: Any?, isIn: Boolean, configuredDuration: Long) {
            val map = animation as? Map<*, *> ?: return
            val id = map["presetId"] as? String ?: return
            if (id.isBlank() || configuredDuration <= 0L) return
            val elapsedUs = if (isIn) localUs else localUs - (durationUs - configuredDuration)
            if (elapsedUs < 0L || elapsedUs > configuredDuration) return
            val p = (elapsedUs.toDouble() / configuredDuration).coerceIn(0.0, 1.0)
            val eased = p * p * (3.0 - 2.0 * p)
            var nextScale = 1.0
            var nextDx = 0.0
            var nextDy = 0.0
            var nextRotation = 0.0
            var nextOpacity = 1.0
            when (id) {
                "elastic_impact" -> {
                    val bounce = exp(-7.0 * p) * sin(p * PI * 5.0)
                    nextScale = if (isIn) 0.88 + 0.12 * eased + 0.045 * bounce
                        else 1.0 - 0.12 * eased + 0.025 * bounce
                    nextOpacity = if (isIn) eased else 1.0 - eased
                }
                "cinematic_drift" -> {
                    nextDx = if (isIn) (1.0 - eased) * 0.075 else -eased * 0.075
                    nextScale = if (isIn) 1.04 - 0.04 * eased else 1.0 + 0.025 * eased
                    nextRotation = if (isIn) (1.0 - eased) * 0.025 else -eased * 0.025
                    nextOpacity = if (isIn) eased else 1.0 - eased
                }
                "gravity_drop" -> {
                    nextDy = if (isIn) -(1.0 - eased) * 0.12 else eased * 0.12
                    nextScale = if (isIn) 1.0 - 0.025 * sin(p * PI)
                        else 1.0 + 0.015 * sin(p * PI)
                    nextOpacity = if (isIn) eased else 1.0 - eased
                }
                "magnetic_snap" -> {
                    val overshoot = exp(-8.0 * p) * sin(p * PI * 3.0)
                    nextDx = if (isIn) (1.0 - eased) * 0.09 + overshoot * 0.018
                        else -eased * 0.09 - overshoot * 0.018
                    nextScale = if (isIn) 0.94 + 0.06 * eased + overshoot * 0.025
                        else 1.0 - 0.06 * eased + overshoot * 0.02
                    nextOpacity = if (isIn) eased else 1.0 - eased
                }
                "liquid_motion" -> {
                    val wave = sin(p * PI * 2.0) * sin(p * PI)
                    nextScale = 1.0 + wave * 0.035
                    nextDx = wave * 0.018
                    nextDy = -wave * 0.014
                    nextOpacity = if (isIn) eased else 1.0 - eased
                }
                "perspective_3d" -> {
                    nextRotation = if (isIn) -(1.0 - eased) * 0.12 else eased * 0.12
                    nextScale = if (isIn) 0.92 + 0.08 * eased else 1.0 - 0.08 * eased
                    nextOpacity = if (isIn) eased else 1.0 - eased
                }
                "rhythmic_pulse" -> {
                    nextScale = 1.0 + 0.025 * sin(p * PI * 2.0) * sin(p * PI)
                    nextOpacity = if (isIn) eased else 1.0 - eased
                }
                "spiral_motion" -> {
                    nextRotation = if (isIn) -(1.0 - eased) * PI * 0.5
                        else eased * PI * 0.5
                    nextScale = if (isIn) 0.88 + 0.12 * eased else 1.0 - 0.12 * eased
                    nextDx = if (isIn) (1.0 - eased) * 0.065 * cos(p * PI * 2.0)
                        else -eased * 0.065 * cos(p * PI * 2.0)
                    nextDy = if (isIn) (1.0 - eased) * 0.065 * sin(p * PI * 2.0)
                        else eased * 0.065 * sin(p * PI * 2.0)
                    nextOpacity = if (isIn) eased else 1.0 - eased
                }
            }
            dx += nextDx.toFloat()
            dy += nextDy.toFloat()
            scale *= nextScale.toFloat()
            rotation += nextRotation.toFloat()
            opacity *= nextOpacity.toFloat()
        }

        entranceExit(clip["animationIn"], true, inDurationUs)
        entranceExit(clip["animationOut"], false, outDurationUs)

        val loop = clip["animationLoop"] as? Map<*, *>
        val loopId = loop?.get("presetId") as? String
        val cycleUs = (loop?.get("durationUs") as? Number)?.toLong() ?: 1000000L
        if (loopId != null && cycleUs > 0L) {
            val p = ((localUs % cycleUs).toDouble() / cycleUs).coerceIn(0.0, 1.0)
            val wave = sin(p * PI * 2.0)
            when (loopId) {
                "cinematic_drift" -> {
                    dx += (wave * 0.06).toFloat()
                    scale *= (1.04 + wave * 0.025).toFloat()
                    rotation += (wave * 0.015).toFloat()
                }
                "liquid_motion" -> {
                    dx += (wave * 0.025).toFloat()
                    dy += (cos(p * PI * 2.0) * 0.02).toFloat()
                    scale *= (1.0 + wave * 0.06).toFloat()
                }
                "rhythmic_pulse" ->
                    scale *= (1.0 + pow(maxOf(0.0, wave), 3.0) * 0.09).toFloat()
                "elastic_impact" ->
                    scale *= (1.0 + exp(-5.0 * p) * sin(p * PI * 4.0) * 0.08).toFloat()
                "gravity_drop" -> {
                    dy += (wave * 0.06).toFloat()
                    scale *= (1.0 + cos(p * PI * 2.0) * 0.025).toFloat()
                }
                "magnetic_snap" -> {
                    dx += (wave * 0.035).toFloat()
                    scale *= (1.0 + (1.0 - cos(p * PI * 2.0)) * 0.04).toFloat()
                }
                "perspective_3d" -> {
                    rotation += (wave * 0.12).toFloat()
                    scale *= (1.02 + cos(p * PI * 2.0) * 0.02).toFloat()
                }
                "spiral_motion" -> {
                    dx += (wave * 0.04).toFloat()
                    dy += (cos(p * PI * 2.0) * 0.04).toFloat()
                    rotation += (p * PI * 2.0).toFloat()
                }
            }
        }
        return floatArrayOf(dx, dy, scale, rotation, opacity.coerceIn(0.0, 1.0).toFloat())
    }
}

@OptIn(UnstableApi::class)
internal class CineRokRgbSplitEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val motionAt: (Map<*, *>, Long, FloatArray) -> Unit,
    private val failOnRenderError: Boolean,
) : GlEffect {
    private val motionFailureLogged = AtomicBoolean(false)
    private val motionOutput = FloatArray(3)
    private val resolutionOutput = FloatArray(2)
    private val redChannelScaleOutput = FloatArray(2)
    private val greenChannelScaleOutput = FloatArray(2)
    private val blueChannelScaleOutput = FloatArray(2)
    private val motionAndAspectOutput = FloatArray(4)
    private val frameOptionsOutput = FloatArray(4)
    private val radialOptionsOutput = FloatArray(4)
    private val displacementOptionsOutput = FloatArray(4)

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_rgb_split_only_es2,
            fallbackFragmentShaderId = if (failOnRenderError) null else R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "RGB Split",
        ) { program, timeUs, width, height ->
            val data = effectData.get()
            val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            fun parameter(name: String, default: Float, minimum: Float, maximum: Float): Float {
                val value = (parameters[name] as? Number)?.toFloat() ?: default
                return (if (value.isFinite()) value else default).coerceIn(minimum, maximum)
            }
            val motion = try {
                motionOutput.fill(0f)
                motionAt(data, timeUs, motionOutput)
                motionOutput.takeIf { values -> values.all { it.isFinite() } }
            } catch (error: Exception) {
                logMotionFailure(error)
                null
            } catch (error: LinkageError) {
                logMotionFailure(error)
                null
            }
            if (motion == null && motionOutput.any { !it.isFinite() }) {
                logMotionFailure(IllegalStateException("C++ returned invalid RGB motion values"))
            }
            if (motion == null && failOnRenderError) {
                throw VideoFrameProcessingException(
                    IllegalStateException("RGB Split could not calculate frame motion"),
                )
            }
            val motionX = motion?.get(0) ?: 0f
            val motionY = motion?.get(1) ?: 0f
            val radial = motion?.get(2) ?: 0f
            val aspect = width.toFloat() / max(height, 1)
            val algorithmVersion = (data["algorithmVersion"] as? Number)?.toInt() ?: 1
            val presetVersion = (data["presetVersion"] as? Number)?.toInt() ?: 1
            val centerX = parameter("radialCenterX", 50f, 0f, 100f) / 100f
            val centerY = parameter("radialCenterY", 50f, 0f, 100f) / 100f
            val farthestX = max(centerX, 1f - centerX)
            val farthestY = max(centerY, 1f - centerY)
            val shortSide = minOf(width, height).toFloat().coerceAtLeast(1f)
            val radialReference = if (presetVersion >= 2) {
                val scaledX = farthestX * width / shortSide
                val scaledY = farthestY * height / shortSide
                kotlin.math.sqrt(scaledX * scaledX + scaledY * scaledY)
            } else {
                val legacyY = farthestY / max(aspect, 0.00001f)
                kotlin.math.sqrt(farthestX * farthestX + legacyY * legacyY)
            }
            resolutionOutput[0] = width.toFloat()
            resolutionOutput[1] = height.toFloat()
            program.setFloatsUniform("uResolution", resolutionOutput)
            val edgeMode = if (algorithmVersion < 2) 0f else parameter("edgeMode", 1f, 0f, 1f)
            val mix = ((data["mix"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f)
            motionAndAspectOutput[0] = motionX
            motionAndAspectOutput[1] = motionY
            motionAndAspectOutput[2] = radial
            motionAndAspectOutput[3] = aspect
            frameOptionsOutput[0] = if (motion == null) 0f else mix
            frameOptionsOutput[1] = algorithmVersion.toFloat()
            frameOptionsOutput[2] = presetVersion.toFloat()
            frameOptionsOutput[3] = edgeMode
            radialOptionsOutput[0] = centerX
            radialOptionsOutput[1] = centerY
            radialOptionsOutput[2] = radialReference.coerceAtLeast(0.00001f)
            radialOptionsOutput[3] = parameter("falloff", 1.5f, 0.1f, 4f)
            displacementOptionsOutput[0] =
                parameter("maxDisplacementRatio", 0.04f, 0.005f, 0.08f)
            displacementOptionsOutput[1] = parameter("redOffset", 1.5f, 0f, 5f)
            displacementOptionsOutput[2] = parameter("blueOffset", 1.5f, 0f, 5f)
            displacementOptionsOutput[3] = 0f
            redChannelScaleOutput[0] = parameter("redOffsetX", 100f, -200f, 200f) / 100f
            redChannelScaleOutput[1] = parameter("redOffsetY", 0f, -200f, 200f) / 100f
            greenChannelScaleOutput[0] = parameter("greenOffsetX", 0f, -200f, 200f) / 100f
            greenChannelScaleOutput[1] = parameter("greenOffsetY", 0f, -200f, 200f) / 100f
            blueChannelScaleOutput[0] = parameter("blueOffsetX", -100f, -200f, 200f) / 100f
            blueChannelScaleOutput[1] = parameter("blueOffsetY", 0f, -200f, 200f) / 100f
            program.setFloatsUniform("uMotionAndAspect", motionAndAspectOutput)
            program.setFloatsUniform("uFrameOptions", frameOptionsOutput)
            program.setFloatsUniform("uRadialOptions", radialOptionsOutput)
            program.setFloatsUniform("uDisplacementOptions", displacementOptionsOutput)
            program.setFloatsUniform("uRedChannelScale", redChannelScaleOutput)
            program.setFloatsUniform("uGreenChannelScale", greenChannelScaleOutput)
            program.setFloatsUniform("uBlueChannelScale", blueChannelScaleOutput)
        }
    } catch (error: VideoFrameProcessingException) {
        if (failOnRenderError) throw error
        Log.e(TAG, "RGB Split shader initialization failed; using original video frames", error)
        identityRgbEffect.toGlShaderProgram(context, useHdr)
    } catch (error: RuntimeException) {
        if (failOnRenderError) throw error
        Log.e(TAG, "RGB Split setup failed; using original video frames", error)
        identityRgbEffect.toGlShaderProgram(context, useHdr)
    } catch (error: GlUtil.GlException) {
        if (failOnRenderError) throw error
        Log.e(TAG, "RGB Split GL setup failed; using original video frames", error)
        identityRgbEffect.toGlShaderProgram(context, useHdr)
    }

    private fun logMotionFailure(error: Throwable) {
        if (motionFailureLogged.compareAndSet(false, true)) {
            Log.e(TAG, "RGB Split motion calculation failed; bypassing the effect", error)
        }
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokRgbSplit"
        val identityRgbEffect = object : RgbMatrix {
            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
                floatArrayOf(
                    1f, 0f, 0f, 0f,
                    0f, 1f, 0f, 0f,
                    0f, 0f, 1f, 0f,
                    0f, 0f, 0f, 1f,
                )
        }
    }
}

@OptIn(UnstableApi::class)
internal class CineRokLightEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
    private val onRenderWarning: (String) -> Unit = {},
    private val onRenderRecovered: () -> Unit = {},
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_light_es2,
            fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Light",
            effectRevision = { effectData.get().hashCode() },
            onFallbackError = { error ->
                onRenderWarning("Light preview renderer failed: ${lightErrorDetails(error)}")
            },
            onFallbackRecovered = onRenderRecovered,
        ) { program, presentationTimeUs, width, height ->
            val data = effectData.get()
            val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            fun parameter(name: String, default: Float, minimum: Float, maximum: Float): Float {
                val value = (parameters[name] as? Number)?.toFloat() ?: default
                return (if (value.isFinite()) value else default).coerceIn(minimum, maximum)
            }

            val flashAtMs = parameter("flashAtSeconds", 0f, 0f, 30f) * 1000f
            val durationMs = parameter("durationMs", 180f, 40f, 1000f)
            val attackMs = parameter(
                "attackMs", 0f, 0f, (durationMs - 1f).coerceAtLeast(0f),
            )
            val holdMs = parameter(
                "holdMs", 0f, 0f,
                (durationMs - attackMs - 1f).coerceAtLeast(0f),
            )
            val releaseMs = (durationMs - attackMs - holdMs).coerceAtLeast(0f)
            val localMs = timeAt(data, presentationTimeUs).coerceAtLeast(0L) / 1000f
            val elapsedMs = localMs - flashAtMs
            val envelope = when {
                elapsedMs < 0f || elapsedMs >= durationMs -> 0f
                attackMs > 0f && elapsedMs < attackMs -> smoothFlash(elapsedMs / attackMs)
                elapsedMs < attackMs + holdMs -> 1f
                releaseMs > 0f -> 1f - smoothFlash(
                    ((elapsedMs - attackMs - holdMs) / releaseMs).coerceIn(0f, 1f),
                )
                else -> 0f
            }
            val intensity = parameter("intensity", 90f, 0f, 100f) / 100f
            val rawMix = (data["mix"] as? Number)?.toFloat() ?: 1f
            val mix = if (rawMix.isFinite()) rawMix.coerceIn(0f, 1f) else 1f
            val preset = parameter("preset", 0f, 0f, 7f).roundToInt()
            program.setFloatUniform(
                "uPreset", preset.toFloat(),
            )
            program.setFloatUniform(
                "uFlashAmount",
                if (preset == 0) (envelope * intensity * mix).coerceIn(0f, 1f) else 0f,
            )
            program.setFloatUniform(
                "uLeakPosition", parameter("leakPosition", 0f, 0f, 4f).roundToInt().toFloat(),
            )
            program.setFloatUniform(
                "uLeakColor", parameter("leakColor", 0f, 0f, 3f).roundToInt().toFloat(),
            )
            program.setFloatUniform(
                "uLeakIntensity",
                if (preset == 1) {
                    parameter("leakIntensity", 52f, 0f, 100f) / 100f * mix
                } else {
                    0f
                },
            )
            program.setFloatUniform("uLeakSpread", parameter("leakSpread", 65f, 10f, 100f) / 100f)
            program.setFloatUniform("uLeakWidth", parameter("leakWidth", 65f, 10f, 100f) / 100f)
            program.setFloatUniform("uLeakMovement", parameter("leakMovement", 42f, 0f, 100f) / 100f)
            program.setFloatUniform("uLeakSoftness", parameter("leakSoftness", 68f, 10f, 100f) / 100f)
            program.setFloatUniform(
                "uLeakDirection", parameter("leakDirection", 0f, 0f, 3f).roundToInt().toFloat(),
            )
            val leakSpeed = parameter("leakSpeed", 0.18f, 0.05f, 0.5f)
            val localTimeUs = timeAt(data, presentationTimeUs).coerceAtLeast(0L)
            val cycleUs = (1_000_000f / leakSpeed).toLong().coerceAtLeast(1L)
            program.setFloatUniform(
                "uLeakPhaseCycles",
                (localTimeUs % cycleUs).toFloat() / cycleUs.toFloat(),
            )
            val sweepDirection = parameter("sweepDirection", 0f, 0f, 7f).roundToInt()
            val sweepVector = when (sweepDirection) {
                1 -> floatArrayOf(-1f, 0f)
                2 -> floatArrayOf(0f, 1f)
                3 -> floatArrayOf(0f, -1f)
                4 -> floatArrayOf(1f, 1f)
                5 -> floatArrayOf(-1f, -1f)
                6 -> floatArrayOf(-1f, 1f)
                7 -> floatArrayOf(1f, -1f)
                else -> floatArrayOf(1f, 0f)
            }
            val sweepDurationUs =
                (parameter("sweepDurationMs", 600f, 200f, 5000f) * 1000f).toLong()
                    .coerceAtLeast(1L)
            val sweepStartUs = (parameter("sweepStartSeconds", 0f, 0f, 30f) * 1_000_000f).toLong()
            val sweepProgress = (localTimeUs - sweepStartUs).toFloat() / sweepDurationUs.toFloat()
            program.setFloatsUniform(
                "uRaySource",
                if (preset == 3) {
                    floatArrayOf(
                        sweepVector[0],
                        sweepVector[1],
                        parameter("sweepWidth", 20f, 2f, 100f),
                        parameter("sweepEdgeThickness", 0.4f, 0.1f, 1.2f) * 10f,
                    )
                } else {
                    floatArrayOf(
                        parameter("raySourceX", 28f, 0f, 100f),
                        parameter("raySourceY", 18f, 0f, 100f),
                        parameter("rayAngle", 45f, -180f, 180f),
                        parameter("raySpread", 100f, 20f, 160f),
                    )
                },
            )
            val raySpeed = parameter("raySpeed", 0.1f, 0.02f, 0.25f)
            val rayCycleUs = (1_000_000f / raySpeed).toLong().coerceAtLeast(1L)
            program.setFloatsUniform(
                "uRayShape",
                if (preset == 3) {
                    floatArrayOf(
                        sweepProgress,
                        parameter("sweepShape", 1f, 0f, 2f),
                        parameter("sweepIntensity", 28f, 0f, 100f) * mix,
                        parameter("sweepEdgeIntensity", 20f, 0f, 100f) * mix,
                    )
                } else floatArrayOf(
                    parameter("rayCount", 10f, 3f, 20f),
                    parameter("rayLength", 95f, 20f, 100f),
                    parameter("raySoftness", 75f, 10f, 100f),
                    if (preset == 2) parameter("rayIntensity", 68f, 0f, 100f) * mix else 0f,
                ),
            )
            program.setFloatsUniform(
                "uRayAnimation",
                if (preset == 3) floatArrayOf(
                    parameter("sweepColor", 0f, 0f, 3f).roundToInt().toFloat(),
                    parameter("sweepReception", 0f, 0f, 1f),
                    0f,
                    0f,
                ) else floatArrayOf(
                    parameter("rayColor", 1f, 0f, 3f).roundToInt().toFloat(),
                    (localTimeUs % rayCycleUs).toFloat() / rayCycleUs.toFloat(),
                    parameter("rayMotion", 30f, 0f, 100f),
                    0f,
                ),
            )
            program.setFloatsUniform(
                "uRayQuality",
                floatArrayOf(
                    parameter("rayThreshold", 58f, 0f, 100f),
                    parameter("rayBlur", 30f, 0f, 100f),
                    parameter("rayAtmosphere", 18f, 0f, 100f),
                    0f,
                ),
            )
            program.setFloatUniform(
                "uFrameAspect", width.toFloat() / height.coerceAtLeast(1).toFloat(),
            )
            if (preset == 4) {
                val orbitSpeed = parameter("orbitRotationSpeed", 0.16f, 0.05f, 1.5f)
                val orbitTimeSeconds = localTimeUs / 1_000_000f
                val orbitPhase = ((orbitTimeSeconds * orbitSpeed +
                    parameter("orbitPhaseOffset", 0f, 0f, 360f) / 360f) % 1f) *
                    (2f * Math.PI.toFloat())
                val pulseCycles = parameter("orbitPulseSpeed", 2f, 0f, 8f).roundToInt()
                val pulsePhase = (orbitPhase * pulseCycles) % (2f * Math.PI.toFloat())
                program.setFloatUniform("uFlashAmount", mix)
                program.setFloatUniform("uLeakPosition", parameter("orbitGlowRadius", 2.4f, 0.1f, 8f))
                program.setFloatUniform("uLeakColor", parameter("orbitCoreColor", 0f, 0f, 4f).roundToInt().toFloat())
                program.setFloatUniform("uLeakIntensity", parameter("orbitCoreIntensity", 88f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakSpread", parameter("orbitGlowIntensity", 62f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakWidth", parameter("orbitPulseAmount", 18f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakMovement", parameter("orbitTurbulence", 8f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakSoftness", parameter("orbitDepthPerspective", 32f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakPhaseCycles", pulsePhase / (2f * Math.PI.toFloat()))
                program.setFloatUniform("uLeakDirection", parameter("orbitBlendMode", 1f, 0f, 2f).roundToInt().toFloat())
                program.setFloatsUniform("uRaySource", floatArrayOf(
                    parameter("orbitCenterX", 50f, 0f, 100f),
                    parameter("orbitCenterY", 50f, 0f, 100f),
                    parameter("orbitRadiusX", 34f, 4f, 70f),
                    parameter("orbitRadiusY", 17f, 3f, 45f),
                ))
                program.setFloatsUniform("uRayShape", floatArrayOf(
                    parameter("orbitCount", 3f, 1f, 5f).roundToInt().toFloat(),
                    parameter("orbitSpacing", 4f, 0f, 10f),
                    parameter("orbitRotationX", 32f, -75f, 75f),
                    parameter("orbitRotationY", 8f, -75f, 75f),
                ))
                program.setFloatsUniform("uRayAnimation", floatArrayOf(
                    parameter("orbitRotationZ", -12f, -180f, 180f),
                    orbitPhase,
                    if (parameter("orbitDirection", 0f, 0f, 1f) < 0.5f) 1f else -1f,
                    parameter("orbitGlowColor", 0f, 0f, 4f),
                ))
                program.setFloatsUniform("uRayQuality", floatArrayOf(
                    parameter("orbitTrailLength", 32f, 8f, 95f),
                    parameter("orbitTrailThickness", 0.6f, 0.1f, 3f),
                    parameter("orbitTrailDecay", 65f, 0f, 100f),
                    parameter("orbitGlowIntensity", 62f, 0f, 100f),
                ))
            }
            if (preset == 5) {
                val waveSpeed = parameter("waveSpeed", 0.35f, 0.05f, 1.5f)
                val timeSeconds = localTimeUs / 1_000_000f
                val phaseCycles = (timeSeconds * waveSpeed +
                    parameter("wavePhaseOffset", 0f, 0f, 360f) / 360f) % 1f
                val selectedBlend = parameter("waveBlendMode", 2f, 0f, 2f).roundToInt()
                val shaderBlend = selectedBlend.toFloat()
                program.setFloatUniform("uFlashAmount", mix)
                program.setFloatUniform("uLeakPosition", parameter("waveGlowRadius", 2.4f, 0.2f, 8f))
                program.setFloatUniform("uLeakColor", parameter("waveCoreColor", 0f, 0f, 4f).roundToInt().toFloat())
                program.setFloatUniform("uLeakIntensity", parameter("waveIntensity", 90f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakSpread", parameter("waveOpacity", 88f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakWidth", parameter("wavePulse", 18f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakMovement", parameter("waveTurbulence", 8f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakSoftness", parameter("waveSoftness", 70f, 0f, 100f) / 100f)
                program.setFloatUniform("uLeakPhaseCycles", phaseCycles)
                program.setFloatUniform("uLeakDirection", shaderBlend)
                program.setFloatsUniform("uRaySource", floatArrayOf(
                    parameter("wavePositionX", 50f, 0f, 100f),
                    parameter("wavePositionY", 50f, 0f, 100f),
                    parameter("waveAmplitude", 18f, 2f, 40f),
                    parameter("waveFrequency", 2f, 1f, 8f).roundToInt().toFloat(),
                ))
                program.setFloatsUniform("uRayShape", floatArrayOf(
                    parameter("waveLength", 90f, 20f, 120f),
                    parameter("waveCount", 1f, 1f, 5f).roundToInt().toFloat(),
                    parameter("waveSpacing", 5f, 0f, 20f),
                    parameter("waveRotation", 0f, -180f, 180f),
                ))
                program.setFloatsUniform("uRayAnimation", floatArrayOf(
                    parameter("wavePhaseOffset", 0f, 0f, 360f) / 360f,
                    if (parameter("waveDirection", 0f, 0f, 1f) < 0.5f) 1f else -1f,
                    parameter("waveLoopMode", 0f, 0f, 2f).roundToInt().toFloat(),
                    parameter("waveGlowColor", 0f, 0f, 4f).roundToInt().toFloat(),
                ))
                program.setFloatsUniform("uRayQuality", floatArrayOf(
                    parameter("waveTrailLength", 32f, 5f, 90f),
                    parameter("waveTrailDecay", 62f, 0f, 100f),
                    parameter("waveThickness", 0.65f, 0.1f, 3f),
                    parameter("waveColorGradient", 0f, 0f, 2f).roundToInt().toFloat(),
                ))
            }
            if (preset == 6) {
                fun burstParameter(name: String, fallback: Float, min: Float, max: Float): Float {
                    val base = parameter(name, fallback, min, max)
                    val frames = (data["parameterKeyframes"] as? List<*>)
                        .orEmpty()
                        .mapNotNull { it as? Map<*, *> }
                        .filter { it["parameter"] == name && it["timeUs"] is Number && it["value"] is Number }
                        .sortedBy { (it["timeUs"] as Number).toLong() }
                    if (frames.isEmpty()) return base
                    val firstTime = (frames.first()["timeUs"] as Number).toLong()
                    if (localTimeUs <= firstTime) {
                        return ((frames.first()["value"] as Number).toFloat()).coerceIn(min, max)
                    }
                    val lastTime = (frames.last()["timeUs"] as Number).toLong()
                    if (localTimeUs >= lastTime) {
                        return ((frames.last()["value"] as Number).toFloat()).coerceIn(min, max)
                    }
                    for (index in 1 until frames.size) {
                        val after = frames[index]
                        val afterTime = (after["timeUs"] as Number).toLong()
                        if (localTimeUs > afterTime) continue
                        val before = frames[index - 1]
                        val beforeTime = (before["timeUs"] as Number).toLong()
                        val beforeValue = (before["value"] as Number).toFloat()
                        val afterValue = (after["value"] as Number).toFloat()
                        val amount = ((localTimeUs - beforeTime).toFloat() /
                            (afterTime - beforeTime).coerceAtLeast(1L).toFloat()).coerceIn(0f, 1f)
                        return (beforeValue + (afterValue - beforeValue) * amount).coerceIn(min, max)
                    }
                    return base
                }
                val burstFrequency = burstParameter("glitchBurstFrequency", 0.8f, 0.15f, 3f)
                val intervalUs = (1_000_000f / burstFrequency).toLong().coerceAtLeast(1L)
                val eventIndex = localTimeUs / intervalUs
                val eventPhase = (localTimeUs % intervalUs).toFloat() / intervalUs.toFloat()
                var seedBits = eventIndex.toInt() xor -1640531527
                seedBits = (seedBits xor (seedBits ushr 16)) * -2048144789
                seedBits = (seedBits xor (seedBits ushr 13)) * -1028477387
                seedBits = seedBits xor (seedBits ushr 16)
                val eventSeed = ((seedBits ushr 8) and 0x00ffffff) / 16_777_216f
                program.setFloatUniform("uFlashAmount", mix)
                program.setFloatUniform(
                    "uLeakIntensity",
                    burstParameter("glitchBurstIntensity", 68f, 0f, 100f) / 100f,
                )
                program.setFloatUniform("uLeakPhaseCycles", eventPhase)
                program.setFloatsUniform("uRaySource", floatArrayOf(
                    parameter("glitchBurstAnimation", 6f, 0f, 7f).roundToInt().toFloat(),
                    burstParameter("glitchBurstSpeed", 1f, 0.2f, 2f),
                    burstFrequency,
                    burstParameter("glitchBurstIntensity", 68f, 0f, 100f) / 100f,
                ))
                program.setFloatsUniform("uRayShape", floatArrayOf(
                    parameter("glitchBurstColor", 0f, 0f, 5f).roundToInt().toFloat(),
                    0f, 0f, 0f,
                ))
                program.setFloatsUniform("uRayAnimation", floatArrayOf(eventSeed, 0f, 0f, 0f))
            }
            if (preset == 7) {
                val flareSpeed = parameter("flareSpeed", 0.8f, 0.2f, 2f)
                val flareFrequency = parameter("flareFrequency", 0.45f, 0.1f, 1.5f)
                val flarePhase = ((localTimeUs / 1_000_000f * flareSpeed * flareFrequency) % 1f)
                val flareSeed = (localTimeUs.toDouble() / 1_000_000.0 *
                    flareFrequency.toDouble() * flareSpeed.toDouble()).toLong()
                var flareBits = flareSeed.toInt() xor -1640531527
                flareBits = (flareBits xor (flareBits ushr 16)) * -2048144789
                flareBits = (flareBits xor (flareBits ushr 13)) * -1028477387
                flareBits = flareBits xor (flareBits ushr 16)
                val flareRandom = ((flareBits ushr 8) and 0x00ffffff) / 16_777_216f
                program.setFloatUniform("uFlashAmount", mix)
                program.setFloatUniform(
                    "uLeakIntensity",
                    parameter("flareIntensity", 58f, 0f, 100f) / 100f,
                )
                program.setFloatUniform("uLeakPhaseCycles", flarePhase)
                program.setFloatsUniform("uRaySource", floatArrayOf(
                    parameter("flareAnimation", 5f, 0f, 5f).roundToInt().toFloat(),
                    flareSpeed,
                    flareFrequency,
                    parameter("flareIntensity", 58f, 0f, 100f) / 100f,
                ))
                program.setFloatsUniform("uRayShape", floatArrayOf(
                    parameter("flareColor", 0f, 0f, 3f).roundToInt().toFloat(),
                    flareRandom,
                    0f,
                    0f,
                ))
                program.setFloatsUniform("uRayAnimation", floatArrayOf(flareRandom, 0f, 0f, 0f))
                program.setFloatsUniform("uRayQuality", floatArrayOf(
                    0f, 0f, 0f,
                    parameter("cinematicFlareStyle", 0f, 0f, 1f),
                ))
            }
        }
    } catch (error: VideoFrameProcessingException) {
        Log.e(
            "CineRokLight",
            "Light shader initialization failed; using original video frames",
            error,
        )
        runCatching {
            onRenderWarning("Light preview renderer could not initialize: ${lightErrorDetails(error)}")
        }
        identityLight.toGlShaderProgram(context, useHdr)
    } catch (error: RuntimeException) {
        Log.e(
            "CineRokLight",
            "Light setup failed; using original video frames",
            error,
        )
        runCatching {
            onRenderWarning("Light preview renderer could not initialize: ${lightErrorDetails(error)}")
        }
        identityLight.toGlShaderProgram(context, useHdr)
    } catch (error: GlUtil.GlException) {
        Log.e(
            "CineRokLight",
            "Light GL setup failed; using original video frames",
            error,
        )
        runCatching {
            onRenderWarning("Light preview renderer could not initialize: ${lightErrorDetails(error)}")
        }
        identityLight.toGlShaderProgram(context, useHdr)
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        val identityLight = object : RgbMatrix {
            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
                floatArrayOf(
                    1f, 0f, 0f, 0f,
                    0f, 1f, 0f, 0f,
                    0f, 0f, 1f, 0f,
                    0f, 0f, 0f, 1f,
                )
        }
    }
}

private fun lightErrorDetails(error: Throwable): String {
    val details = generateSequence(error as Throwable?) { it.cause }
        .mapNotNull { cause ->
            cause.localizedMessage?.trim()?.takeIf { it.isNotEmpty() && it != "@UNSET" }
        }
        .lastOrNull()
    return (details ?: error.javaClass.simpleName).take(180)
}

private fun smoothFlash(value: Float): Float {
    val x = value.coerceIn(0f, 1f)
    return x * x * (3f - 2f * x)
}

@OptIn(UnstableApi::class)
internal class CineRokGaussianBlurEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val horizontal: Boolean,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_gaussian_blur_es2,
            fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Gaussian Blur",
        ) { program, _, width, height ->
            val data = effectData.get()
            val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            val radius = ((parameters["radius"] as? Number)?.toFloat() ?: 8f)
                .coerceIn(0f, 30f)
            val strength = ((data["mix"] as? Number)?.toFloat() ?: 1f)
                .coerceIn(0f, 1f)

            // A separable blur takes two passes. Applying sqrt(strength) in
            // each pass keeps both passes responsive and reaches full blur at 1.
            val passStrength = sqrt(strength)
            val dimensionScale = minOf(width, height).toFloat() / 1080f
            program.setFloatUniform("uRadius", radius * dimensionScale)
            program.setFloatUniform("uMix", passStrength)
            program.setFloatUniform(
                "uStepX",
                if (horizontal) 1f / max(width, 1) else 0f,
            )
            program.setFloatUniform(
                "uStepY",
                if (horizontal) 0f else 1f / max(height, 1),
            )
        }
    } catch (error: VideoFrameProcessingException) {
        Log.e(TAG, "Gaussian Blur shader initialization failed; using original video frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: RuntimeException) {
        Log.e(TAG, "Gaussian Blur setup failed; using original video frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: GlUtil.GlException) {
        Log.e(TAG, "Gaussian Blur GL setup failed; using original video frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokGaussianBlur"
        val identityEffect = object : RgbMatrix {
            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
                floatArrayOf(
                    1f, 0f, 0f, 0f,
                    0f, 1f, 0f, 0f,
                    0f, 0f, 1f, 0f,
                    0f, 0f, 0f, 1f,
                )
        }
    }
}

@OptIn(UnstableApi::class)
internal class CineRokLensDistortionEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val failOnRenderError: Boolean,
    private val timeAt: (Map<*, *>, Long) -> Long,
    private val onRenderWarning: (String) -> Unit = {},
    private val onRenderRecovered: () -> Unit = {},
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_lens_distortion_es2,
            fallbackFragmentShaderId = if (failOnRenderError) {
                null
            } else {
                R.raw.cinerok_passthrough_es2
            },
            fallbackEffectName = "Lens Distortion",
            effectRevision = { effectData.get().hashCode() },
            onFallbackError = ::reportRenderWarning,
            onFallbackRecovered = onRenderRecovered,
        ) { program, frameTimeUs, width, height ->
            val data = effectData.get()
            val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            fun value(key: String, fallback: Float, minimum: Float, maximum: Float): Float {
                val raw = (parameters[key] as? Number)?.toFloat() ?: fallback
                return (if (raw.isFinite()) raw else fallback).coerceIn(minimum, maximum)
            }

            program.setFloatsUniform("uResolution", floatArrayOf(width.toFloat(), height.toFloat()))
            program.setFloatsUniform(
                "uCenter",
                floatArrayOf(
                    value("centerX", 50f, 0f, 100f) / 100f,
                    value("centerY", 50f, 0f, 100f) / 100f,
                ),
            )
            program.setFloatUniform(
                "uRadius",
                value("radius", 75f, 5f, 200f) / 100f,
            )
            // V3 makes the deformation clearly visible across the slider while
            // keeping V1/V2 projects on their recorded strength curves.
            program.setFloatUniform(
                "uStrength",
                lensStrength(data, value("intensity", 60f, 0f, 100f)),
            )
            program.setFloatUniform("uFalloff", value("falloff", 2f, 0.5f, 5f))
            program.setFloatUniform(
                "uZoom",
                value("zoomCompensation", 1f, 0.5f, 3f),
            )
            val mode = value("mode", 0f, 0f, 3f)
            val localTimeUs = timeAt(data, frameTimeUs).coerceAtLeast(0L)
            val motionValue = CineRokLensMotion.evaluate(
                mode = mode.roundToInt(),
                parameters = parameters,
                timeUs = localTimeUs,
            )
            program.setFloatUniform("uMode", mode)
            program.setFloatUniform("uMotionValue", motionValue)
            val fisheyeTanAngle = if (mode >= 2f && mode < 3f && motionValue > 0f) {
                tan(motionValue.toDouble()).toFloat()
            } else {
                0f
            }
            program.setFloatUniform("uFisheyeTanAngle", fisheyeTanAngle)
            program.setFloatUniform("uEdgeMode", value("edgeMode", 1f, 0f, 3f))
            program.setFloatUniform(
                "uMix",
                ((data["mix"] as? Number)?.toFloat() ?: 1f)
                    .takeIf { it.isFinite() }
                    ?.coerceIn(0f, 1f) ?: 1f,
            )
        }
    } catch (error: Exception) {
        logGlFailure(context, TAG, "shader setup", error)
        if (failOnRenderError) {
            throw VideoFrameProcessingException(error)
        }
        reportRenderWarning(error)
        Log.e(TAG, "Lens Distortion setup failed; showing original frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: LinkageError) {
        logGlFailure(context, TAG, "renderer setup", error)
        if (failOnRenderError) {
            throw VideoFrameProcessingException(error)
        }
        reportRenderWarning(error)
        Log.e(TAG, "Lens Distortion renderer unavailable; showing original frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    }

    private fun reportRenderWarning(error: Throwable) {
        val detail = error.localizedMessage?.takeIf(String::isNotBlank)
            ?: error.javaClass.simpleName
        runCatching {
            onRenderWarning("Lens Distortion preview is using the original frame after a GPU error: $detail")
        }.onFailure { callbackError ->
            Log.w(TAG, "Could not report the Lens Distortion preview warning", callbackError)
        }
    }

    private fun lensStrength(data: Map<*, *>, intensityPercent: Float): Float {
        val intensity = (intensityPercent / 100f).coerceIn(0f, 1f)
        val algorithmVersion = (data["algorithmVersion"] as? Number)?.toInt() ?: 1
        if (algorithmVersion < 2) return intensity * LEGACY_MAX_SAFE_STRENGTH
        if (algorithmVersion < 3) {
            return Math.pow(intensity.toDouble(), V2_INTENSITY_RESPONSE_CURVE).toFloat() *
                V2_MAX_SAFE_STRENGTH
        }

        // V3 uses a stronger nonlinear response so moderate slider values are
        // visibly sculptural, while the minimum radial scale remains positive.
        return Math.pow(intensity.toDouble(), V3_INTENSITY_RESPONSE_CURVE).toFloat() *
            V3_MAX_SAFE_STRENGTH
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokLensDistortion"
        const val LEGACY_MAX_SAFE_STRENGTH = 0.45f
        const val V2_MAX_SAFE_STRENGTH = 0.50f
        const val V2_INTENSITY_RESPONSE_CURVE = 0.75
        const val V3_MAX_SAFE_STRENGTH = 0.85f
        const val V3_INTENSITY_RESPONSE_CURVE = 0.68
        val identityEffect = object : RgbMatrix {
            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
                floatArrayOf(
                    1f, 0f, 0f, 0f,
                    0f, 1f, 0f, 0f,
                    0f, 0f, 1f, 0f,
                    0f, 0f, 0f, 1f,
                )
        }
    }
}

@OptIn(UnstableApi::class)
internal class CineRokCameraShakeEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
    private val motionAt: (Map<*, *>, Long, Int, Int, FloatArray, FloatArray) -> Unit,
    private val strictRendering: Boolean,
) : GlEffect {
    private val failureLogged = AtomicBoolean(false)
    private val controls = FloatArray(31)
    private val motion = FloatArray(21)
    private val resolution = FloatArray(2)
    private val translation = FloatArray(2)

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_camera_shake_es2,
            fallbackFragmentShaderId = if (strictRendering) {
                null
            } else {
                R.raw.cinerok_passthrough_es2
            },
            fallbackEffectName = "Camera Shake",
            effectRevision = { effectData.get().hashCode() },
        ) { program, frameTimeUs, width, height ->
            val data = effectData.get()
            motion.fill(0f)
            motion[3] = 1f
            try {
                motionAt(data, timeAt(data, frameTimeUs), width, height, controls, motion)
                if (motion.any { !it.isFinite() }) {
                    throw IllegalStateException("C++ returned invalid Camera Shake values")
                }
            } catch (error: Exception) {
                if (strictRendering) throw VideoFrameProcessingException(error)
                logMotionFailure(error)
            } catch (error: LinkageError) {
                if (strictRendering) throw VideoFrameProcessingException(error)
                logMotionFailure(error)
            }
            resolution[0] = width.toFloat()
            resolution[1] = height.toFloat()
            translation[0] = motion[0]
            translation[1] = motion[1]
            program.setFloatsUniform("uResolution", resolution)
            program.setFloatsUniform("uTranslation", translation)
            program.setFloatUniform("uRotation", motion[2])
            program.setFloatUniform("uScale", motion[3].coerceIn(0.1f, 8f))
            program.setFloatUniform("uEdgeMode", motion[4].coerceIn(0f, 2f))
        }
    } catch (error: Exception) {
        logGlFailure(context, TAG, "camera shake shader setup", error)
        if (strictRendering) throw VideoFrameProcessingException(error)
        Log.e(TAG, "Camera Shake is falling back to the original frame", error)
        createPassthroughProgram(context, useHdr)
    } catch (error: LinkageError) {
        logGlFailure(context, TAG, "camera shake renderer setup", error)
        if (strictRendering) throw VideoFrameProcessingException(error)
        Log.e(TAG, "Camera Shake is unavailable; preserving the source frame", error)
        createPassthroughProgram(context, useHdr)
    }

    private fun logMotionFailure(error: Throwable) {
        if (failureLogged.compareAndSet(false, true)) {
            Log.e(TAG, "Camera Shake motion evaluation failed; using identity motion", error)
        }
    }

    private fun createPassthroughProgram(context: Context, useHdr: Boolean) =
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Camera Shake passthrough",
        ) { _, _, _, _ -> }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokCameraShake"
    }
}

@OptIn(UnstableApi::class)
internal class CineRokOpticalFlowMotionBlurEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
    private val outputFrameRate: Double,
    private val onRenderWarning: (String) -> Unit,
    private val onRenderRecovered: () -> Unit,
) : GlEffect {
    private val failureLogged = AtomicBoolean(false)

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram {
        val data = effectData.get()
        val identity = data["instanceId"]?.toString()
            ?: (data["position"]?.toString() ?: "FX004")
        val identityHash = identity.hashCode().toLong()
        val provider = try {
            CineRokTemporalFrameProvider(
                context = context,
                sourceId = identityHash,
                clipId = identityHash,
                maximumAnalysisWidth = MAX_ANALYSIS_WIDTH,
                maximumAnalysisHeight = MAX_ANALYSIS_HEIGHT,
            )
        } catch (error: Exception) {
            reportWarning("Optical Flow could not initialize; using the sharp frame", error)
            return createPassthroughProgram(context, useHdr)
        } catch (error: LinkageError) {
            reportWarning("Optical Flow could not initialize; using the sharp frame", error)
            return createPassthroughProgram(context, useHdr)
        }
        val flowField = try {
            CineRokOpticalFlowField(context)
        } catch (error: Exception) {
            provider.release()
            reportWarning("Optical Flow could not initialize; using the sharp frame", error)
            return createPassthroughProgram(context, useHdr)
        } catch (error: LinkageError) {
            provider.release()
            reportWarning("Optical Flow could not initialize; using the sharp frame", error)
            return createPassthroughProgram(context, useHdr)
        }

        var flowTextureId = flowField.textureId
        var timelineDeltaSeconds = 0.0
        var flowWidth = 2
        var flowHeight = 2
        var flowReady = false
        return try {
            CineRokShaderProgram(
                context = context,
                useHdr = useHdr,
                fragmentShaderId = R.raw.cinerok_motion_blur_optical_flow_es2,
                // Motion blur is optional. A shader failure must retain a
                // playable/exportable sharp source frame.
                fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
                fallbackEffectName = "Motion Blur Optical Flow",
                effectRevision = { effectData.get().hashCode() },
                onFallbackError = { error ->
                    reportWarning("Optical Flow failed; using the sharp frame", error)
                },
                onFallbackRecovered = { runCatching { onRenderRecovered() } },
                prepareInputFrame = { inputTextureId, presentationTimeUs, width, height ->
                    flowReady = false
                    timelineDeltaSeconds = 0.0
                    val currentData = effectData.get()
                    val pair = provider.capture(
                        inputTextureId = inputTextureId,
                        sourceTimestampUs = presentationTimeUs,
                        timelineTimestampUs = timeAt(currentData, presentationTimeUs),
                        inputWidth = width,
                        inputHeight = height,
                    )
                    if (pair != null) {
                        flowTextureId = flowField.render(pair)
                        timelineDeltaSeconds = pair.timelineDeltaSeconds
                        flowWidth = pair.current.width
                        flowHeight = pair.current.height
                        flowReady = true
                    }
                },
                releaseEffectResources = {
                    try {
                        provider.release()
                    } finally {
                        flowField.release()
                    }
                },
            ) { program, _, width, height ->
                val currentData = effectData.get()
                val parameters =
                    currentData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
                val requestedQuality =
                    parameter(parameters, "quality", 1f, 0f, 3f).roundToInt()
                val qualitySamples = intArrayOf(5, 9, 13, 17)[requestedQuality]
                val strength = parameter(parameters, "strength", 100f, 0f, 200f) / 100f
                val shutterAngle = parameter(parameters, "shutterAngle", 180f, 0f, 360f)
                val frameRate =
                    outputFrameRate.takeIf { it.isFinite() && it > 0.0 } ?: 30.0
                val frameRatio = if (timelineDeltaSeconds > 0.0) {
                    (1.0 / (frameRate * timelineDeltaSeconds)).coerceIn(0.0, 8.0)
                } else {
                    0.0
                }
                val motionScale = shutterAngle / 360.0 * strength * frameRatio
                val maximumBlur =
                    parameter(parameters, "maximumBlur", 10f, 0f, 20f) / 100f
                val mix = parameter(currentData, "mix", 1f, 0f, 1f)
                val phase = parameter(parameters, "shutterPhase", 1f, 0f, 2f)
                val edgeMode = parameter(parameters, "edgeMode", 0f, 0f, 3f)
                val adaptiveSampling =
                    parameter(parameters, "adaptiveSampling", 1f, 0f, 1f)
                program.setSamplerTexIdUniform("uFlowSampler", flowTextureId, 1)
                program.setFloatsUniform(
                    "uFrameSize",
                    floatArrayOf(width.toFloat(), height.toFloat()),
                )
                program.setFloatsUniform(
                    "uAnalysisSize",
                    floatArrayOf(
                        flowWidth.toFloat(),
                        flowHeight.toFloat(),
                    ),
                )
                program.setFloatUniform(
                    "uMotionScale",
                    motionScale.toFloat().coerceIn(0f, 8f),
                )
                program.setFloatUniform("uMaximumBlur", maximumBlur)
                program.setFloatUniform("uMix", mix)
                program.setFloatUniform("uShutterPhase", phase)
                program.setFloatUniform("uEdgeMode", edgeMode)
                program.setFloatUniform("uFlowValid", if (flowReady) 1f else 0f)
                program.setFloatUniform("uSampleCount", qualitySamples.toFloat())
                program.setFloatUniform("uAdaptiveSampling", adaptiveSampling)
            }
        } catch (error: Exception) {
            runCatching { provider.release() }
            runCatching { flowField.release() }
            reportWarning("Optical Flow setup failed; using the sharp frame", error)
            createPassthroughProgram(context, useHdr)
        } catch (error: LinkageError) {
            runCatching { provider.release() }
            runCatching { flowField.release() }
            reportWarning("Optical Flow setup failed; using the sharp frame", error)
            createPassthroughProgram(context, useHdr)
        }
    }

    private fun parameter(
        values: Map<*, *>,
        key: String,
        default: Float,
        minimum: Float,
        maximum: Float,
    ): Float = ((values[key] as? Number)?.toFloat() ?: default)
        .takeIf(Float::isFinite)?.coerceIn(minimum, maximum) ?: default

    private fun reportWarning(message: String, error: Throwable) {
        if (!failureLogged.compareAndSet(false, true)) return
        Log.e(TAG, message, error)
        runCatching { onRenderWarning(message) }
    }

    private fun createPassthroughProgram(context: Context, useHdr: Boolean) =
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Motion Blur Optical Flow passthrough",
        ) { _, _, _, _ -> }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokOpticalFlow"
        // Use a square analysis budget so portrait footage gets a useful flow
        // field too. A 160x90 cap reduced 9:16 clips to roughly 50x90, which
        // made the motion estimate too coarse for subjects and local motion.
        const val MAX_ANALYSIS_WIDTH = 256
        const val MAX_ANALYSIS_HEIGHT = 256
    }
}

@OptIn(UnstableApi::class)
internal class CineRokEchoMotionTrailsEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
) : GlEffect {
    private var selection = CineRokEchoFrameSelection(
        fallbackTextureId = 0,
        textureIds = IntArray(MAX_ECHOES),
        valid = BooleanArray(MAX_ECHOES),
    )
    private var currentInputTextureId = 0
    private val echoTransformOutputs = Array(MAX_ECHOES) { FloatArray(4) }
    private val echoShapeOutputs = Array(MAX_ECHOES) { FloatArray(4) }

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram {
        val initialParameters = effectData.get()["parameters"] as? Map<*, *>
            ?: emptyMap<Any, Any>()
        val initialPreset = parameter(initialParameters, "preset", 0f, 0f, 7f).roundToInt()
        var history = try {
            if (initialPreset == 7) null else CineRokEchoFrameHistory(context)
        } catch (error: Exception) {
            Log.e(TAG, "Echo history could not initialize; using the sharp frame", error)
            return passthroughProgram(context, useHdr)
        } catch (error: LinkageError) {
            Log.e(TAG, "Echo history could not initialize; using the sharp frame", error)
            return passthroughProgram(context, useHdr)
        }
        var copyOverrideTextureId = 0

        return try {
            CineRokShaderProgram(
                context = context,
                useHdr = useHdr,
                fragmentShaderId = R.raw.cinerok_echo_motion_trails_es2,
                fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
                fallbackEffectName = "Echo & Motion Trails",
                effectRevision = { effectData.get().hashCode() },
                onFallbackError = { error ->
                    Log.e(TAG, "Echo render failed; using the sharp frame", error)
                },
                prepareInputFrame = { inputTextureId, presentationTimeUs, width, height ->
                    currentInputTextureId = inputTextureId
                    val data = effectData.get()
                    val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
                    val echoCount = parameter(parameters, "echoCount", 4f, 1f, MAX_ECHOES.toFloat())
                        .roundToInt()
                    val startingIntensity = parameter(parameters, "startingIntensity", 55f, 0f, 100f)
                    val mix = parameter(data, "mix", 1f, 0f, 1f)
                    val algorithmVersion = (data["algorithmVersion"] as? Number)?.toInt() ?: 1
                    val spacingMs = if (algorithmVersion >= 7) {
                        parameter(parameters, "trailDurationMs", 400f, 100f, 2500f) /
                            echoCount.coerceAtLeast(1)
                    } else {
                        parameter(parameters, "echoSpacingMs", 80f, 20f, 500f)
                    }
                    val activePreset = parameter(parameters, "preset", 0f, 0f, 7f)
                        .roundToInt()
                    if (activePreset == 7) {
                        if (copyOverrideTextureId == 0) {
                            val texture = IntArray(1)
                            GLES20.glGenTextures(1, texture, 0)
                            check(texture[0] != 0) { "Could not allocate copy override texture" }
                            copyOverrideTextureId = texture[0]
                            GLES20.glActiveTexture(GLES20.GL_TEXTURE0 + 6)
                            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, copyOverrideTextureId)
                            GLES20.glTexParameteri(
                                GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER,
                                GLES20.GL_NEAREST,
                            )
                            GLES20.glTexParameteri(
                                GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER,
                                GLES20.GL_NEAREST,
                            )
                            GLES20.glTexParameteri(
                                GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S,
                                GLES20.GL_CLAMP_TO_EDGE,
                            )
                            GLES20.glTexParameteri(
                                GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T,
                                GLES20.GL_CLAMP_TO_EDGE,
                            )
                            GLES20.glTexImage2D(
                                GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA,
                                COPY_OVERRIDE_TEXTURE_WIDTH, COPY_OVERRIDE_TEXTURE_HEIGHT,
                                0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null,
                            )
                        }
                        GLES20.glActiveTexture(GLES20.GL_TEXTURE0 + 6)
                        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, copyOverrideTextureId)
                        val overrides = ByteBuffer.allocateDirect(
                            COPY_OVERRIDE_TEXTURE_WIDTH * COPY_OVERRIDE_TEXTURE_HEIGHT * 4,
                        ).put(copyOverrideTextureBytes(parameters))
                        overrides.position(0)
                        GLES20.glTexSubImage2D(
                            GLES20.GL_TEXTURE_2D, 0, 0, 0,
                            COPY_OVERRIDE_TEXTURE_WIDTH, COPY_OVERRIDE_TEXTURE_HEIGHT,
                            GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, overrides,
                        )
                    } else if (copyOverrideTextureId != 0) {
                        GLES20.glDeleteTextures(1, intArrayOf(copyOverrideTextureId), 0)
                        copyOverrideTextureId = 0
                    }
                    if (activePreset != 7 && history == null) {
                        history = runCatching { CineRokEchoFrameHistory(context) }
                            .onFailure { error ->
                                Log.e(TAG, "Echo history could not initialize", error)
                            }
                            .getOrNull()
                    }
                    selection = if (activePreset == 7 ||
                        startingIntensity <= 0.0001f || mix <= 0.0001f
                    ) {
                        history?.bypass(inputTextureId) ?: CineRokEchoFrameSelection(
                            fallbackTextureId = inputTextureId,
                            textureIds = IntArray(MAX_ECHOES),
                            valid = BooleanArray(MAX_ECHOES),
                        )
                    } else {
                        history?.capture(
                            inputTextureId = inputTextureId,
                            sourceTimestampUs = presentationTimeUs,
                            timelineTimestampUs = timeAt(data, presentationTimeUs),
                            width = width,
                            height = height,
                            echoSpacingUs = (spacingMs * 1_000f).toLong(),
                            echoCount = echoCount,
                        ) ?: CineRokEchoFrameSelection(
                            fallbackTextureId = inputTextureId,
                            textureIds = IntArray(MAX_ECHOES),
                            valid = BooleanArray(MAX_ECHOES),
                        )
                    }
                },
                releaseEffectResources = {
                    history?.release()
                    if (copyOverrideTextureId != 0) {
                        GLES20.glDeleteTextures(1, intArrayOf(copyOverrideTextureId), 0)
                        copyOverrideTextureId = 0
                    }
                },
            ) { program, presentationTimeUs, width, height ->
                val data = effectData.get()
                val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
                val algorithmVersion = ((data["algorithmVersion"] as? Number)?.toFloat() ?: 1f)
                    .takeIf(Float::isFinite)?.coerceAtLeast(1f) ?: 1f
                val bpmSyncEnabled = algorithmVersion >= 8f &&
                    parameter(parameters, "syncToBpm", 0f, 0f, 1f) >= 0.5f
                val beatDivision = if (algorithmVersion >= 9f) {
                    when (parameter(parameters, "beatDivision", 2f, 0f, 4f).roundToInt()) {
                        0 -> 0.25f
                        1 -> 0.5f
                        3 -> 2f
                        4 -> 4f
                        else -> 1f
                    }
                } else {
                    1f
                }
                val animationCycle = if (bpmSyncEnabled) {
                    60f / parameter(parameters, "bpm", 120f, 40f, 240f) * beatDivision
                } else {
                    parameter(parameters, "animationCycle", 2.8f, 0.5f, 8f)
                }
                val timelineUs = timeAt(data, presentationTimeUs).coerceAtLeast(0L)
                val mask = data["mask"] as? Map<*, *>
                val maskType = if (algorithmVersion >= 10f) {
                    when (mask?.get("type") as? String) {
                        "circle" -> 1f
                        "ellipse" -> 2f
                        "rectangle" -> 3f
                        else -> 0f
                    }
                } else {
                    0f
                }
                var maskCenterX = ((mask?.get("centerX") as? Number)?.toFloat() ?: 0.5f)
                    .coerceIn(0f, 1f)
                var maskCenterY = ((mask?.get("centerY") as? Number)?.toFloat() ?: 0.5f)
                    .coerceIn(0f, 1f)
                if (maskType > 0f) {
                    val keyframes = (mask?.get("keyframes") as? List<*>)
                        .orEmpty()
                        .mapNotNull { entry ->
                            val frame = entry as? Map<*, *> ?: return@mapNotNull null
                            val timeUs = (frame["timeUs"] as? Number)?.toLong()
                                ?: return@mapNotNull null
                            val x = (frame["centerX"] as? Number)?.toFloat()
                                ?: return@mapNotNull null
                            val y = (frame["centerY"] as? Number)?.toFloat()
                                ?: return@mapNotNull null
                            Triple(timeUs, x, y)
                        }
                        .sortedBy { it.first }
                    val before = keyframes.lastOrNull { it.first <= timelineUs }
                    val after = keyframes.firstOrNull { it.first > timelineUs }
                    when {
                        before == null && after != null -> {
                            maskCenterX = after.second
                            maskCenterY = after.third
                        }
                        before != null && after == null -> {
                            maskCenterX = before.second
                            maskCenterY = before.third
                        }
                        before != null && after != null -> {
                            val span = (after.first - before.first).coerceAtLeast(1L)
                            val amount = ((timelineUs - before.first).toFloat() / span)
                                .coerceIn(0f, 1f)
                            maskCenterX = before.second + (after.second - before.second) * amount
                            maskCenterY = before.third + (after.third - before.third) * amount
                        }
                    }
                }
                val cycleUs = (animationCycle * 1_000_000f).toLong().coerceAtLeast(1L)
                val beatOffset = if (bpmSyncEnabled && algorithmVersion >= 9f) {
                    parameter(parameters, "beatOffset", 0f, 0f, 100f) / 100f
                } else {
                    0f
                }
                val cycleOffsetUs = (cycleUs.toDouble() * beatOffset.toDouble()).toLong()
                val echoCount = parameter(
                    parameters, "echoCount", 4f, 1f, MAX_ECHOES.toFloat(),
                ).roundToInt()
                val motionPath = parameter(parameters, "motionPath", 2f, 0f, 5f)
                    .roundToInt()
                val motionAmount = parameter(parameters, "motionAmount", 20f, 0f, 100f) / 100f
                val copyScale = parameter(parameters, "copyScale", 100f, 50f, 200f) / 100f
                val offsetX = parameter(parameters, "offsetX", 0f, -100f, 100f) / 100f
                val offsetY = parameter(parameters, "offsetY", 0f, -100f, 100f) / 100f
                val spiralRotation = parameter(parameters, "spiralRotation", 0f, -45f, 45f)
                val echoStyle = parameter(parameters, "preset", 0f, 0f, 7f).roundToInt()
                val cyclePhase = ((timelineUs % cycleUs + cycleOffsetUs) % cycleUs)
                    .toDouble() / cycleUs
                val validTexture = selection.fallbackTextureId
                    .takeIf { it != 0 } ?: currentInputTextureId
                val animatedRenderer = algorithmVersion >= 4f && validTexture != 0
                program.setFloatUniform("uEchoBasePhase", cyclePhase.toFloat())
                program.setFloatUniform("uMaskType", maskType)
                program.setFloatsUniform(
                    "uMaskBounds",
                    floatArrayOf(
                        maskCenterX,
                        maskCenterY,
                        ((mask?.get("radiusX") as? Number)?.toFloat() ?: 0.25f)
                            .coerceIn(0.01f, 1f),
                        ((mask?.get("radiusY") as? Number)?.toFloat() ?: 0.25f)
                            .coerceIn(0.01f, 1f),
                    ),
                )
                program.setFloatUniform(
                    "uMaskFeather",
                    ((mask?.get("feather") as? Number)?.toFloat() ?: 0.04f)
                        .coerceIn(0f, 0.5f),
                )
                program.setFloatUniform(
                    "uMaskAspect",
                    width.toFloat() / height.coerceAtLeast(1).toFloat(),
                )
                program.setFloatUniform(
                    "uMotionIsolation",
                    if (algorithmVersion >= 6f) {
                        parameter(parameters, "motionIsolation", 55f, 0f, 100f) / 100f
                    } else {
                        0f
                    },
                )
                program.setFloatUniform(
                    "uHalftoneSize",
                    parameter(parameters, "halftoneSize", 9f, 3f, 24f),
                )
                program.setFloatUniform(
                    "uPosterizeLevels",
                    parameter(parameters, "posterizeLevels", 4f, 2f, 8f),
                )
                for (index in 0 until MAX_ECHOES) {
                    val textureId = selection.textureIds.getOrNull(index)
                        ?.takeIf { selection.valid.getOrNull(index) == true && it != 0 }
                        ?: validTexture
                    program.setSamplerTexIdUniform("uEchoSampler$index", textureId, index + 1)
                    program.setFloatUniform(
                        "uEchoValid$index",
                        if (selection.valid.getOrNull(index) == true || animatedRenderer) 1f else 0f,
                    )
                    fillAnimatedEchoTransform(
                        index = index,
                        echoCount = echoCount,
                        cyclePhase = cyclePhase,
                        motionPath = motionPath,
                        motionAmount = motionAmount,
                        copyScale = copyScale,
                        offsetX = offsetX,
                        offsetY = offsetY,
                        spiralRotation = spiralRotation,
                        echoStyle = echoStyle,
                        transform = echoTransformOutputs[index],
                        shape = echoShapeOutputs[index],
                    )
                    program.setFloatsUniform(
                        "uEchoTransform$index", echoTransformOutputs[index],
                    )
                    program.setFloatsUniform("uEchoShape$index", echoShapeOutputs[index])
                }
                program.setFloatUniform(
                    "uEchoCount",
                    echoCount.toFloat(),
                )
                program.setFloatUniform(
                    "uStartingIntensity",
                    parameter(parameters, "startingIntensity", 55f, 0f, 100f) / 100f,
                )
                program.setFloatUniform(
                    "uDecay",
                    parameter(parameters, "decay", 65f, 0f, 100f) / 100f,
                )
                program.setFloatUniform(
                    "uBlendMode",
                    parameter(parameters, "blendMode", 0f, 0f, 3f).roundToInt().toFloat(),
                )
                program.setFloatUniform(
                    "uEchoStyle",
                    echoStyle.toFloat(),
                )
                program.setFloatUniform("uAlgorithmVersion", algorithmVersion)
                if (echoStyle == 7 && copyOverrideTextureId != 0) {
                    program.setSamplerTexIdUniform(
                        "uCopyOverrideSampler", copyOverrideTextureId, 6,
                    )
                }
                program.setFloatUniform(
                    "uLeftEnabled", parameter(parameters, "leftEnabled", 1f, 0f, 1f),
                )
                program.setFloatUniform(
                    "uRightEnabled", parameter(parameters, "rightEnabled", 1f, 0f, 1f),
                )
                program.setFloatUniform(
                    "uLeftCopies", parameter(parameters, "leftCopies", 5f, 0f, 10f),
                )
                program.setFloatUniform(
                    "uRightCopies", parameter(parameters, "rightCopies", 5f, 0f, 10f),
                )
                program.setFloatUniform(
                    "uSpacingX", parameter(parameters, "spacingX", 8f, 0f, 30f),
                )
                program.setFloatUniform(
                    "uSpacingY", parameter(parameters, "spacingY", 0f, -30f, 30f),
                )
                program.setFloatUniform(
                    "uStartOpacity", parameter(parameters, "startOpacity", 80f, 0f, 100f) / 100f,
                )
                program.setFloatUniform(
                    "uOpacityDecay", parameter(parameters, "opacityDecay", 75f, 0f, 100f) / 100f,
                )
                program.setFloatUniform(
                    "uScaleDecay", parameter(parameters, "scaleDecay", 0f, 0f, 20f),
                )
                program.setFloatUniform(
                    "uRotationStep", parameter(parameters, "rotationStep", 0f, -45f, 45f),
                )
                val directionRadians = parameter(
                    parameters, "directionAngle", 0f, 0f, 360f,
                ) * (PI.toFloat() / 180f)
                program.setFloatsUniform(
                    "uDirection",
                    floatArrayOf(kotlin.math.cos(directionRadians), kotlin.math.sin(directionRadians)),
                )
                program.setFloatUniform(
                    "uSymmetry", parameter(parameters, "symmetry", 1f, 0f, 1f),
                )
                program.setFloatUniform(
                    "uShowOriginal", parameter(parameters, "showOriginal", 1f, 0f, 1f),
                )
                program.setFloatUniform(
                    "uFrameAspect", width.toFloat() / height.coerceAtLeast(1).toFloat(),
                )
                program.setFloatUniform(
                    "uFadeCurve",
                    if (algorithmVersion >= 7f) {
                        parameter(parameters, "fadeCurve", 1f, 0f, 2f)
                    } else {
                        0f
                    },
                )
                program.setFloatUniform(
                    "uRgbOffset",
                    parameter(parameters, "rgbOffset", 0f, 0f, 5f) / 100f,
                )
                program.setFloatUniform(
                    "uSpiralRotation",
                    parameter(parameters, "spiralRotation", 0f, -45f, 45f),
                )
                program.setFloatUniform(
                    "uSpiralSpread",
                    parameter(parameters, "spiralSpread", 0f, 0f, 8f),
                )
                program.setFloatUniform(
                    "uTrailBlur",
                    parameter(parameters, "trailBlur", 0f, 0f, 100f) / 100f,
                )
                program.setFloatUniform(
                    "uLiquidFlow",
                    parameter(parameters, "liquidFlow", 0f, 0f, 100f) / 100f,
                )
                program.setFloatUniform("uMix", parameter(data, "mix", 1f, 0f, 1f))
            }
        } catch (error: Exception) {
            runCatching { history?.release() }
            Log.e(TAG, "Echo shader could not initialize; using the sharp frame", error)
            passthroughProgram(context, useHdr)
        } catch (error: LinkageError) {
            runCatching { history?.release() }
            Log.e(TAG, "Echo shader could not initialize; using the sharp frame", error)
            passthroughProgram(context, useHdr)
        }
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private fun parameter(
        values: Map<*, *>,
        key: String,
        default: Float,
        minimum: Float,
        maximum: Float,
    ): Float = ((values[key] as? Number)?.toFloat() ?: default)
        .takeIf(Float::isFinite)?.coerceIn(minimum, maximum) ?: default

    private fun copyOverrideTextureBytes(parameters: Map<*, *>): ByteArray {
        val bytes = ByteArray(COPY_OVERRIDE_TEXTURE_WIDTH * COPY_OVERRIDE_TEXTURE_HEIGHT * 4)
        fun channel(value: Float, minimum: Float, maximum: Float): Byte =
            (((value.coerceIn(minimum, maximum) - minimum) / (maximum - minimum)) * 255f)
                .roundToInt().coerceIn(0, 255).toByte()

        for ((row, side) in listOf(0 to "left", 1 to "right")) {
            for (index in 1..10) {
                val prefix = "${side}Copy$index"
                val firstPixel = row * COPY_OVERRIDE_TEXTURE_WIDTH + (index - 1) * 2
                val first = firstPixel * 4
                val second = (firstPixel + 1) * 4
                bytes[first] = if (parameter(parameters, "${prefix}Override", 0f, 0f, 1f) >= 0.5f) {
                    0xff.toByte()
                } else {
                    0
                }
                bytes[first + 1] = if (parameter(parameters, "${prefix}Enabled", 1f, 0f, 1f) >= 0.5f) {
                    0xff.toByte()
                } else {
                    0
                }
                bytes[first + 2] = channel(
                    parameter(parameters, "${prefix}Opacity", 80f, 0f, 100f), 0f, 100f,
                )
                bytes[first + 3] = channel(
                    parameter(parameters, "${prefix}PositionX", 0f, -100f, 100f), -100f, 100f,
                )
                bytes[second] = channel(
                    parameter(parameters, "${prefix}PositionY", 0f, -100f, 100f), -100f, 100f,
                )
                bytes[second + 1] = channel(
                    parameter(parameters, "${prefix}Scale", 100f, 10f, 200f), 10f, 200f,
                )
                bytes[second + 2] = channel(
                    parameter(parameters, "${prefix}Rotation", 0f, -180f, 180f), -180f, 180f,
                )
                bytes[second + 3] = 0
            }
        }
        return bytes
    }

    private fun fillAnimatedEchoTransform(
        index: Int,
        echoCount: Int,
        cyclePhase: Double,
        motionPath: Int,
        motionAmount: Float,
        copyScale: Float,
        offsetX: Float,
        offsetY: Float,
        spiralRotation: Float,
        echoStyle: Int,
        transform: FloatArray,
        shape: FloatArray,
    ) {
        val age = ((index + 1f) / echoCount.coerceAtLeast(1)).coerceIn(0f, 1f)
        val ageValue = age.toDouble()
        val amount = motionAmount.toDouble()
        val phase01 = (cyclePhase + index * 0.173).let { it - floor(it) }
        val phase = phase01 * 2.0 * PI
        val wave = sin(phase)
        val pulse = 0.5 - 0.5 * cos(phase)
        var travelX = 0.0
        var travelY = 0.0
        when (motionPath.coerceIn(0, 5)) {
            0 -> travelX = wave * amount * 0.085 * ageValue
            1 -> travelY = wave * amount * 0.085 * ageValue
            2 -> {
                travelX = wave * amount * 0.052 * ageValue
                travelY = wave * amount * 0.052 * ageValue
            }
            3 -> {
                val radius = amount * 0.083 * pulse * ageValue
                travelX = cos(phase) * radius
                travelY = sin(phase) * radius
            }
            4 -> {
                val radius = amount * 0.082 * pulse * ageValue
                val angle = phase + ageValue * 2.2
                travelX = cos(angle) * radius
                travelY = sin(angle) * radius
            }
            else -> {
                travelX = (sin(phase * 1.13 + index.toDouble()) * 0.06 +
                    cos(phase * 0.47)) * amount * ageValue * pulse
                travelY = (sin(phase * 1.71 + index.toDouble() * 0.63) * 0.055 +
                    cos(phase * 0.59)) * amount * ageValue * pulse
            }
        }
        travelX += offsetX.coerceIn(-1f, 1f).toDouble() * 0.18 * ageValue * pulse
        travelY += offsetY.coerceIn(-1f, 1f).toDouble() * 0.18 * ageValue * pulse

        val targetScale = 1.0 + (copyScale.coerceIn(0.5f, 2f).toDouble() - 1.0) * ageValue
        val animatedScale = 1.0 + (targetScale - 1.0) * pulse + amount * 0.035 * wave
        var rotation = Math.toRadians(spiralRotation.toDouble() * index.toDouble()) * pulse
        if (motionPath == 4) rotation += ageValue * (0.35 + pulse * 0.35) * pulse
        if (echoStyle == 2) rotation += ageValue * (0.2 + pulse * 0.3) * pulse
        if (motionPath != 4 && echoStyle != 2) {
            rotation += amount * 0.10 * wave * ageValue
        }

        transform[0] = travelX.toFloat()
        transform[1] = travelY.toFloat()
        transform[2] = cos(rotation).toFloat()
        transform[3] = sin(rotation).toFloat()
        shape[0] = (1.0 / animatedScale.coerceAtLeast(0.5)).toFloat()
        val attack = smoothStep(0.0, 0.16, phase01)
        val recovery = 1.0 - smoothStep(0.82, 1.0, phase01)
        shape[1] = (attack * recovery).toFloat()
        when (motionPath) {
            0 -> {
                shape[2] = cos(phase).toFloat()
                shape[3] = 0f
            }
            1 -> {
                shape[2] = 0f
                shape[3] = cos(phase).toFloat()
            }
            2 -> {
                val directionSign = if (cos(phase) < 0.0) -1f else 1f
                shape[2] = 0.70710678f * directionSign
                shape[3] = 0.70710678f * directionSign
            }
            3 -> {
                shape[2] = -sin(phase).toFloat()
                shape[3] = cos(phase).toFloat()
            }
            4 -> {
                shape[2] = -sin(phase * 1.35).toFloat()
                shape[3] = cos(phase * 1.35).toFloat()
            }
            else -> {
                shape[2] = (cos(phase * 1.13) * 0.70710678).toFloat()
                shape[3] = (sin(phase * 1.71) * 0.70710678).toFloat()
            }
        }
    }

    private fun smoothStep(edge0: Double, edge1: Double, value: Double): Double {
        val normalized = ((value - edge0) / (edge1 - edge0)).coerceIn(0.0, 1.0)
        return normalized * normalized * (3.0 - 2.0 * normalized)
    }

    private fun passthroughProgram(context: Context, useHdr: Boolean) =
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Echo passthrough",
        ) { _, _, _, _ -> }

    private companion object {
        const val TAG = "CineRokEcho"
        const val MAX_ECHOES = 5
    }
}

@OptIn(UnstableApi::class)
internal class CineRokCameraShakeMotionBlurEffect(
    private val shakeData: AtomicReference<Map<*, *>>,
    private val blurData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
    private val evaluateMotionBlur: (
        Map<*, *>, Map<*, *>, Long, Int, Int, Int, FloatArray, FloatArray,
    ) -> Unit,
    private val strictRendering: Boolean,
    private val onRenderWarning: (String) -> Unit,
    private val onRenderRecovered: () -> Unit,
) : GlEffect {
    private val failureLogged = AtomicBoolean(false)
    private val cameraControls = FloatArray(31)
    private val motionData = FloatArray(242)
    private val sharpA = FloatArray(4)
    private val sharpB = FloatArray(2)
    private val sampleA = FloatArray(4)
    private val sampleB = FloatArray(4)

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram {
        val blur = blurData.get()
        val parameters = blur["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
        val requestedQuality = ((parameters["quality"] as? Number)?.toInt() ?: 1)
            .coerceIn(0, 3)
        val supportedSamples = querySupportedSamples()
        val requestedSamples = QUALITY_SAMPLE_COUNTS[requestedQuality]
        val shaderSamples = minOf(requestedSamples, supportedSamples ?: 0)
        if (shaderSamples < 5) {
            val message = "Motion Blur is unavailable because this GPU exposes too few fragment uniforms."
            runCatching { onRenderWarning(message) }
            if (strictRendering) {
                throw VideoFrameProcessingException(IllegalStateException(message))
            }
            return createPassthroughProgram(context, useHdr)
        }
        if (requestedSamples > shaderSamples) {
            val message = "Motion Blur ${QUALITY_NAMES[requestedQuality]} quality is unavailable on this GPU; using ${qualityFor(shaderSamples)}."
            runCatching { onRenderWarning(message) }
        } else {
            runCatching { onRenderRecovered() }
        }
        val shaderResource = when (shaderSamples) {
            33 -> R.raw.cinerok_motion_blur_33_es2
            17 -> R.raw.cinerok_motion_blur_17_es2
            9 -> R.raw.cinerok_motion_blur_9_es2
            else -> R.raw.cinerok_motion_blur_5_es2
        }
        return try {
            CineRokShaderProgram(
                context = context,
                useHdr = useHdr,
                fragmentShaderId = shaderResource,
                fallbackFragmentShaderId = if (strictRendering) {
                    null
                } else {
                    R.raw.cinerok_passthrough_es2
                },
                fallbackEffectName = "Motion Blur",
                effectRevision = { 31 * shakeData.get().hashCode() + blurData.get().hashCode() },
                onFallbackError = { error -> reportRenderWarning(error) },
                onFallbackRecovered = {
                    runCatching { onRenderRecovered() }
                },
            ) { program, frameTimeUs, width, height ->
                bindMotionBlurUniforms(
                    program,
                    frameTimeUs,
                    width,
                    height,
                    shaderSamples,
                )
            }
        } catch (error: Exception) {
            logGlFailure(context, TAG, "motion blur shader setup", error)
            if (strictRendering) throw VideoFrameProcessingException(error)
            reportRenderWarning(error)
            createPassthroughProgram(context, useHdr)
        } catch (error: LinkageError) {
            logGlFailure(context, TAG, "motion blur renderer setup", error)
            if (strictRendering) throw VideoFrameProcessingException(error)
            reportRenderWarning(error)
            createPassthroughProgram(context, useHdr)
        }
    }

    private fun bindMotionBlurUniforms(
        program: GlProgram,
        frameTimeUs: Long,
        width: Int,
        height: Int,
        shaderSamples: Int,
    ) {
        val shake = shakeData.get()
        val blur = blurData.get()
        motionData.fill(0f)
        motionData[0] = 1f
        motionData[3] = 1f
        evaluateMotionBlur(
            shake,
            blur,
            timeAt(shake, frameTimeUs),
            width,
            height,
            shaderSamples,
            cameraControls,
            motionData,
        )
        if (motionData.any { !it.isFinite() }) {
            throw IllegalStateException("C++ returned invalid Motion Blur transform data")
        }
        val mix = ((blur["mix"] as? Number)?.toFloat() ?: 1f)
            .takeIf(Float::isFinite)?.coerceIn(0f, 1f) ?: 1f
        sharpA[0] = motionData[5]
        sharpA[1] = motionData[6]
        sharpA[2] = motionData[7]
        sharpA[3] = motionData[8]
        sharpB[0] = motionData[9]
        sharpB[1] = motionData[10]
        program.setFloatsUniform("uSharpA", sharpA)
        program.setFloatsUniform("uSharpB", sharpB)
        program.setFloatUniform("uMix", mix)
        program.setFloatUniform("uEdgeMode", motionData[3].coerceIn(0f, 2f))
        for (index in 0 until shaderSamples) {
            val offset = HEADER_SIZE + index * VALUES_PER_SAMPLE
            sampleA[0] = motionData[offset]
            sampleA[1] = motionData[offset + 1]
            sampleA[2] = motionData[offset + 2]
            sampleA[3] = motionData[offset + 3]
            sampleB[0] = motionData[offset + 4]
            sampleB[1] = motionData[offset + 5]
            sampleB[2] = motionData[offset + 6]
            sampleB[3] = 0f
            program.setFloatsUniform("uSampleA$index", sampleA)
            program.setFloatsUniform("uSampleB$index", sampleB)
        }
    }

    private fun querySupportedSamples(): Int? = runCatching {
        val result = IntArray(1)
        GLES20.glGetIntegerv(GLES20.GL_MAX_FRAGMENT_UNIFORM_VECTORS, result, 0)
        val vectors = result[0]
        when {
            vectors >= 71 -> 33
            vectors >= 39 -> 17
            vectors >= 23 -> 9
            vectors >= 15 -> 5
            else -> 0
        }
    }.getOrNull()

    private fun createPassthroughProgram(context: Context, useHdr: Boolean) =
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Motion Blur passthrough",
        ) { _, _, _, _ -> }

    private fun qualityFor(sampleCount: Int): String = when {
        sampleCount >= 33 -> "Ultra"
        sampleCount >= 17 -> "High"
        sampleCount >= 9 -> "Balanced"
        else -> "Performance"
    }

    private fun reportRenderWarning(error: Throwable) {
        if (!failureLogged.compareAndSet(false, true)) return
        val detail = error.localizedMessage?.takeIf(String::isNotBlank)
            ?: error.javaClass.simpleName
        Log.e(TAG, "Motion Blur is using the original transformed frame after a GPU error", error)
        runCatching {
            onRenderWarning("Motion Blur preview is using the sharp frame after a GPU error: $detail")
        }
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokMotionBlur"
        const val HEADER_SIZE = 11
        const val VALUES_PER_SAMPLE = 7
        val QUALITY_SAMPLE_COUNTS = intArrayOf(5, 9, 17, 33)
        val QUALITY_NAMES = arrayOf("Performance", "Balanced", "High", "Ultra")
    }
}

/**
 * Frame-wide FX012 motion evaluation. It consumes effect-local timeline time,
 * so preview, export, seeking and trimmed effect clips resolve the same state.
 */
internal object CineRokLensMotion {
    private const val TAU = 2.0 * PI

    fun evaluate(mode: Int, parameters: Map<*, *>, timeUs: Long): Float {
        if (mode !in 2..3) return 0f

        fun read(key: String, fallback: Double, minimum: Double, maximum: Double): Double {
            val raw = (parameters[key] as? Number)?.toDouble() ?: fallback
            return (if (raw.isFinite()) raw else fallback).coerceIn(minimum, maximum)
        }

        val intensity = read("intensity", if (mode == 2) 80.0 else 70.0, 0.0, 100.0) / 100.0
        if (intensity <= 0.0) return 0f
        val frequency = read("frequency", if (mode == 2) 1.2 else 0.8, 0.1, 6.0)
        val speed = read("speed", 1.0, 0.0, 4.0)
        val timeSeconds = timeUs.coerceAtLeast(0L) / 1_000_000.0
        val cycles = timeSeconds * frequency * speed
        val cycle = cycles - floor(cycles)
        val phase = TAU * cycle

        fun easing(t: Double): Double {
            val x = t.coerceIn(0.0, 1.0)
            return when (read("easing", 4.0, 0.0, 4.0).toInt()) {
                0 -> x
                1 -> x * x
                2 -> 1.0 - (1.0 - x) * (1.0 - x)
                3 -> x * x * (3.0 - 2.0 * x)
                else -> x * x * x * (x * (x * 6.0 - 15.0) + 10.0)
            }
        }

        fun eventEnvelope(): Double {
            val period = 1.0 / (frequency * speed).coerceAtLeast(0.000001)
            var attack = read("attack", 0.15, 0.02, 1.0)
            var hold = read("hold", 0.08, 0.0, 0.5)
            var recovery = read("recovery", 0.65, 0.05, 2.0)
            val total = attack + hold + recovery
            val allowed = period * 0.95
            if (total > allowed) {
                val scale = allowed / total
                attack *= scale
                hold *= scale
                recovery *= scale
            }
            val age = cycle * period
            return when {
                age < attack -> easing(age / attack)
                age < attack + hold -> 1.0
                age < attack + hold + recovery ->
                    1.0 - easing((age - attack - hold) / recovery)
                else -> 0.0
            }
        }

        if (mode == 3) {
            val angleRadians = read("twistAngle", 360.0, 0.0, 1080.0) * PI / 180.0
            val direction = if (read("direction", 0.0, 0.0, 1.0) >= 0.5) -1.0 else 1.0
            val motionMode = read("vortexMode", 0.0, 0.0, 4.0).toInt()
            val envelope = when (motionMode) {
                0 -> {
                    val wave = sin(phase)
                    val easedMagnitude = easing(kotlin.math.abs(wave))
                    kotlin.math.sign(wave) * easedMagnitude
                }
                1 -> easing(0.5 - 0.5 * cos(phase))
                2 -> -easing(0.5 - 0.5 * cos(phase))
                3 -> {
                    val attack = sin(PI * cycle)
                    sin(TAU * cycle) * exp(-read("damping", 3.0, 0.5, 10.0) * cycle) *
                        attack * attack
                }
                else -> eventEnvelope()
            }
            val spinDirection = when (motionMode) {
                1 -> 1.0
                2 -> -1.0
                else -> direction
            }
            return (angleRadians * intensity * envelope * spinDirection)
                .toFloat().takeIf { it.isFinite() } ?: 0f
        }

        val pulseMode = read("pulseMode", 0.0, 0.0, 4.0).toInt()
        val maxAngle = read("maxLensAngle", 1.1, 0.0, 1.35)
        val sharpness = read("pulseSharpness", 2.0, 1.0, 8.0)
        val minimum = read("minimumDistortion", 0.0, 0.0, 100.0) / 100.0
        val envelope = when (pulseMode) {
            0 -> (0.5 - 0.5 * cos(phase)).let { easing(it) }
            1 -> (0.5 - 0.5 * cos(phase)).let { it.pow(sharpness) }
            2 -> {
                val halfCycle = cycle * 2.0
                val local = halfCycle - floor(halfCycle)
                val pulse = (0.5 - 0.5 * cos(TAU * local)).pow(sharpness)
                pulse * if (cycle < 0.5) 1.0 else {
                    read("doublePulseStrength", 60.0, 0.0, 100.0) / 100.0
                }
            }
            3 -> {
                val damp = read("damping", 3.0, 0.5, 10.0)
                val terminal = sin(PI * cycle)
                val signed = sin(phase) * exp(-damp * cycle) * terminal * terminal
                val compression = (0.45 * (maxAngle / 1.35)).coerceIn(0.0, 0.45)
                return (if (signed >= 0.0) {
                    maxAngle * intensity * signed
                } else {
                    -compression * intensity * -signed
                }).toFloat().takeIf { it.isFinite() } ?: 0f
            }
            else -> eventEnvelope()
        }
        val effective = minimum + (1.0 - minimum) * envelope
        return (maxAngle * intensity * effective)
            .toFloat().takeIf { it.isFinite() } ?: 0f
    }

    private fun Double.pow(exponent: Double): Double = Math.pow(this, exponent)
}

@OptIn(UnstableApi::class)
internal class CineRokDigitalGlitchEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_digital_glitch_es2,
            fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Digital Glitch",
        ) { program, timeUs, width, height ->
            val data = effectData.get()
            val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            fun parameter(name: String, default: Float): Float =
                (parameters[name] as? Number)?.toFloat() ?: default
            program.setFloatUniform(
                "uTimeSeconds",
                timeAt(data, timeUs).coerceAtLeast(0L) / 1_000_000f,
            )
            program.setFloatUniform("uIntensity", (parameter("intensity", 35f) / 100f).coerceIn(0f, 1f))
            program.setFloatUniform("uFrequency", parameter("frequency", 8f).coerceIn(1f, 30f))
            program.setFloatUniform("uSliceSize", parameter("sliceSize", 8f).coerceIn(1f, 25f))
            program.setFloatUniform("uRgbOffset", parameter("rgbOffset", 1.5f).coerceIn(0f, 5f))
            program.setFloatUniform("uNoise", parameter("noise", 20f).coerceIn(0f, 100f))
            program.setFloatUniform("uScanlines", parameter("scanlines", 100f).coerceIn(0f, 100f) / 100f)
            program.setFloatUniform("uBurst", parameter("burst", 0f).coerceIn(0f, 100f) / 100f)
            program.setFloatUniform("uSeed", parameter("seed", 1f).toInt().coerceAtLeast(0).toFloat())
            program.setFloatUniform("uMix", ((data["mix"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f))
            program.setFloatUniform("uFrameHeight", height.toFloat())
        }
    } catch (error: VideoFrameProcessingException) {
        Log.e(TAG, "Digital Glitch shader initialization failed; using original video frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: RuntimeException) {
        Log.e(TAG, "Digital Glitch setup failed; using original video frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: GlUtil.GlException) {
        Log.e(TAG, "Digital Glitch GL setup failed; using original video frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokDigitalGlitch"
        val identityEffect = object : RgbMatrix {
            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
                floatArrayOf(
                    1f, 0f, 0f, 0f,
                    0f, 1f, 0f, 0f,
                    0f, 0f, 1f, 0f,
                    0f, 0f, 0f, 1f,
                )
        }
    }
}

@OptIn(UnstableApi::class)
internal class CineRokCompositeGlitchStableV2Effect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
    private val animationAt: (Map<*, *>, Long, FloatArray) -> Unit,
    private val bypassPixelDistortion: Boolean = false,
) : GlEffect {
    private val animation = FloatArray(5)
    private val resolution = FloatArray(2)
    private val zeroScale = FloatArray(2)

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        Log.i(TAG, "Using compatibility renderer V2; procedural V5 renderer is disabled")
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_composite_glitch_stable_v2_es2,
            fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Composite Glitch V2",
            effectRevision = { effectData.get().hashCode() },
        ) { program, frameTimeUs, width, height ->
            val data = effectData.get()
            val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            val modules = (data["modules"] as? List<*>)
                ?.filterIsInstance<String>()
                ?.toSet()
            fun value(key: String, fallback: Float, min: Float = 0f, max: Float = 100f): Float {
                val raw = (parameters[key] as? Number)?.toFloat() ?: fallback
                return (if (raw.isFinite()) raw else fallback).coerceIn(min, max)
            }
            fun moduleValue(
                module: String,
                key: String,
                fallback: Float,
                min: Float = 0f,
                max: Float = 100f,
            ): Float = if (modules == null || module in modules) {
                value(key, fallback, min, max)
            } else {
                0f
            }
            val presetIndex = value("preset", 0f, 0f, 9f).roundToInt()
            val presetId = data["presetId"] as? String
            val receivesStrengthProfile = presetId == "cyber_glitch" || presetId == "glitch_impact" ||
                (presetId == null && (presetIndex == 0 || presetIndex == 4))
            val strengthProfile = if (receivesStrengthProfile) {
                value("strengthProfile", 1f, 0f, 3f).roundToInt()
            } else {
                1
            }
            val directionDegrees = value("direction", 0f, 0f, 360f)
            val normalizedDirection = directionDegrees % 360f
            val directionalSlicesEnabled = receivesStrengthProfile &&
                (strengthProfile != 1 || normalizedDirection > 0.0001f)
            fun strength(module: String): Float {
                val profile = when (strengthProfile) {
                    0 -> 0.5f
                    2 -> 2f
                    3 -> 3f
                    else -> 1f
                }
                return when (module) {
                    "rgb", "blur", "noise" -> when (strengthProfile) {
                        0 -> 0.5f
                        2 -> 1.5f
                        3 -> 2f
                        else -> 1f
                    }
                    "block" -> when (strengthProfile) {
                        0 -> 0.75f
                        2 -> 1.35f
                        3 -> 1.7f
                        else -> 1f
                    }
                    else -> profile
                }
            }
            fun tuned(module: String, key: String, fallback: Float, min: Float = 0f, max: Float = 100f): Float =
                moduleValue(module, key, fallback, min, max) * strength(module)

            animation.fill(0f)
            val localTimeUs = timeAt(data, frameTimeUs).coerceAtLeast(0L)
            val animationSpeed = value("speed", 0.65f, 0f, 1f)
            val animationValid = try {
                animationAt(data, localTimeUs, animation)
                animation.all { it.isFinite() }
            } catch (error: Exception) {
                Log.e(TAG, "V2 glitch animation evaluation failed; bypassing this frame", error)
                false
            } catch (error: LinkageError) {
                Log.e(TAG, "V2 glitch native engine is unavailable; bypassing this frame", error)
                false
            }

            program.setFloatUniform("uCompositeMode", 1f)
            program.setFloatUniform("uTimeSeconds", localTimeUs / 1_000_000f)
            program.setFloatUniform("uEventEnvelope", if (animationValid) animation[0] else 0f)
            program.setFloatUniform("uEventDirectionX", if (animationValid) animation[1] else 0f)
            program.setFloatUniform("uEventDirectionY", if (animationValid) animation[2] else 0f)
            program.setFloatUniform("uEventSeed", if (animationValid) animation[3] else 0f)
            program.setFloatUniform("uEventIndex", if (animationValid) animation[4] else 0f)
            program.setFloatUniform("uGlitchIntensity", value("intensity", 65f) / 100f)
            program.setFloatUniform(
                "uHorizontalSlice",
                tuned("horizontalSlice", "sliceAmount", 55f) / 100f,
            )
            program.setFloatUniform(
                "uSliceDensity",
                moduleValue("horizontalSlice", "sliceDensity", 24f, 1f, 64f),
            )
            program.setFloatUniform(
                "uSliceProbability",
                moduleValue("horizontalSlice", "sliceProbability", 40f) / 100f,
            )
            program.setFloatUniform(
                "uVerticalSlice",
                tuned("verticalSlice", "verticalSliceAmount", 20f) / 100f,
            )
            program.setFloatUniform("uStretchAmount", tuned("stretch", "stretchAmount", 0f) / 100f)
            program.setFloatUniform(
                "uStretchDirection",
                moduleValue("stretch", "stretchDirection", 0f, 0f, 1f),
            )
            program.setFloatUniform(
                "uStretchRegionCount",
                moduleValue("stretch", "stretchRegionCount", 3f, 1f, 6f),
            )
            program.setFloatUniform(
                "uStretchAnchor",
                moduleValue("stretch", "stretchAnchor", 0f, 0f, 2f),
            )
            program.setFloatUniform(
                "uStretchSoftness",
                moduleValue("stretch", "stretchSoftness", 12f, 0f, 50f) / 100f,
            )
            program.setFloatUniform(
                "uBlockSize",
                (
                    moduleValue("block", "blockSize", 32f, 4f, 128f) * strength("block") *
                        dynamicBlockScale(
                            strengthProfile = strengthProfile,
                            enabled = receivesStrengthProfile && animationValid,
                            localTimeUs = localTimeUs,
                            speed = animationSpeed,
                            eventSeed = animation[3],
                            eventIndex = animation[4],
                        )
                    ).coerceIn(4f, 128f),
            )
            program.setFloatUniform("uBlockAspect", moduleValue("block", "blockAspect", 0f, 0f, 2f))
            program.setFloatUniform(
                "uBlockProbability",
                (moduleValue("block", "blockProbability", 25f) * strength("block"))
                    .coerceIn(0f, 100f) / 100f,
            )
            program.setFloatUniform("uBlockBehavior", moduleValue("block", "blockBehavior", 0f, 0f, 2f))
            program.setFloatUniform("uNoiseAmount", tuned("noise", "noiseAmount", 20f) / 100f)
            program.setFloatUniform(
                "uNoiseStreakAmount",
                tuned("noise", "noiseStreakAmount", 0f) / 100f,
            )
            program.setFloatUniform("uNoiseColorMode", moduleValue("noise", "noiseColorMode", 0f, 0f, 1f))
            program.setFloatUniform(
                "uScanlineStrength",
                moduleValue("scanlines", "scanlineStrength", 8f) / 100f,
            )
            program.setFloatUniform(
                "uScanlineDensity",
                moduleValue("scanlines", "scanlineDensity", height * 0.5f, 1f, 1200f),
            )
            program.setFloatUniform(
                "uScanlineThickness",
                moduleValue("scanlines", "scanlineThickness", 18f, 1f, 50f) / 100f,
            )
            program.setFloatUniform("uScanlineSpeed", moduleValue("scanlines", "scanlineSpeed", 0f, 0f, 20f))
            program.setFloatUniform("uBlurAmount", tuned("blur", "blurAmount", 0f) / 100f)
            program.setFloatUniform("uBlurQuality", moduleValue("blur", "blurQuality", 1f, 0f, 2f))
            program.setFloatUniform("uRgbOffset", tuned("rgb", "rgbAmount", 40f) / 100f)
            program.setFloatUniform("uWaveAmount", tuned("wave", "waveAmount", 0f) / 100f)
            program.setFloatUniform("uWaveFrequency", moduleValue("wave", "waveFrequency", 7f, 1f, 40f))
            program.setFloatUniform("uQuantization", moduleValue("quantize", "quantization", 0f) / 100f)
            program.setFloatUniform("uDirection", directionDegrees)
            program.setFloatUniform(
                "uSpatialJitterAmount",
                tuned("spatialJitter", "spatialJitterAmount", 0f) / 100f,
            )
            resolution[0] = width.toFloat()
            resolution[1] = height.toFloat()
            program.setFloatsUniform("uResolution", resolution)
            program.setFloatUniform(
                "uMix",
                if (bypassPixelDistortion) {
                    0f
                } else if (animationValid) {
                    ((data["mix"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f)
                } else {
                    0f
                },
            )
            // This renderer deliberately pins V2 semantics. V5 profile and
            // procedural settings are not passed to the known-good shader.
            program.setFloatUniform("uAlgorithmVersion", 2f)
            program.setFloatUniform("uPresetVersion", 2f)
            program.setFloatUniform("uEdgeMode", value("edgeMode", 1f, 0f, 1f))
            // Reuse the existing motion uniforms as an opt-in marker for V2
            // directional slice axes. Zero preserves the legacy V2 result.
            val directionalSliceMarker = if (directionalSlicesEnabled) 1f else 0f
            program.setFloatUniform("uMotionX", directionalSliceMarker)
            program.setFloatUniform("uMotionY", 0f)
            program.setFloatUniform("uRadial", 0f)
            program.setFloatUniform("uRedOffset", 0f)
            program.setFloatUniform("uBlueOffset", 0f)
            program.setFloatUniform("uMaximumDisplacementRatio", 0.04f)
            program.setFloatsUniform("uRedChannelScale", zeroScale)
            program.setFloatsUniform("uGreenChannelScale", zeroScale)
            program.setFloatsUniform("uBlueChannelScale", zeroScale)
        }
    } catch (error: Exception) {
        logGlFailure(context, TAG, "stable V2 shader setup", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: LinkageError) {
        logGlFailure(context, TAG, "stable V2 renderer setup", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private fun dynamicBlockScale(
        strengthProfile: Int,
        enabled: Boolean,
        localTimeUs: Long,
        speed: Float,
        eventSeed: Float,
        eventIndex: Float,
    ): Float {
        // Normal keeps the exact V2 block dimensions. Selecting another
        // profile opts the two enhanced presets into deterministic variation.
        if (!enabled || strengthProfile == 1 || speed <= 0f) return 1f

        val scaledTime = localTimeUs / 1_000_000.0 * speed.toDouble() * BLOCK_SCALE_FREQUENCY_HZ
        val timeBucket = scaledTime.toLong().toInt()
        val eventSeedBits = if (eventSeed.isFinite()) eventSeed.toInt() else 0
        val eventIndexBits = if (eventIndex.isFinite()) eventIndex.toInt() else 0
        val randomBits = hash32(
            eventSeedBits xor
                (eventIndexBits * EVENT_INDEX_HASH) xor
                (timeBucket * TIME_BUCKET_HASH),
        )
        val unit = (randomBits ushr 8) * HASH_UNIT_SCALE
        val minimum: Float
        val maximum: Float
        when (strengthProfile) {
            0 -> {
                minimum = 0.92f
                maximum = 1.08f
            }
            2 -> {
                minimum = 0.82f
                maximum = 1.25f
            }
            3 -> {
                minimum = 0.68f
                maximum = 1.42f
            }
            else -> {
                minimum = 1f
                maximum = 1f
            }
        }
        return minimum + (maximum - minimum) * unit
    }

    private fun hash32(value: Int): Int {
        var result = value
        result = result xor (result ushr 16)
        result *= HASH_MULTIPLIER_1
        result = result xor (result ushr 15)
        result *= HASH_MULTIPLIER_2
        return result xor (result ushr 16)
    }

    private companion object {
        const val TAG = "CineRokCompositeGlitchV2"
        const val BLOCK_SCALE_FREQUENCY_HZ = 1.3
        const val HASH_MULTIPLIER_1 = 0x7feb352d
        val HASH_MULTIPLIER_2 = 0x846ca68bL.toInt()
        val EVENT_INDEX_HASH = 0x9e3779b9L.toInt()
        val TIME_BUCKET_HASH = 0x85ebca6bL.toInt()
        const val HASH_UNIT_SCALE = 1f / 16777216f
        val identityEffect = object : RgbMatrix {
            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
                floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)
        }
    }
}

@OptIn(UnstableApi::class)
internal class CineRokDigitalStreakEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
    private val animationAt: (Map<*, *>, Long, FloatArray) -> Unit,
    private val strictRendering: Boolean,
) : GlEffect {
    private val animation = FloatArray(13)
    private val resolution = FloatArray(2)
    private val animationFailureLogged = AtomicBoolean(false)

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_digital_streak_es2,
            fallbackFragmentShaderId = if (strictRendering) {
                null
            } else {
                R.raw.cinerok_passthrough_es2
            },
            fallbackEffectName = "Digital Streak",
            effectRevision = { effectData.get().hashCode() },
        ) { program, frameTimeUs, width, height ->
            val data = effectData.get()
            val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            fun value(key: String, fallback: Float, min: Float, max: Float): Float {
                val raw = (parameters[key] as? Number)?.toFloat() ?: fallback
                return (if (raw.isFinite()) raw else fallback).coerceIn(min, max)
            }

            val localTimeUs = timeAt(data, frameTimeUs).coerceAtLeast(0L)
            animation.fill(0f)
            val animationValid = try {
                animationAt(data, localTimeUs, animation)
                animation.all { it.isFinite() }
            } catch (error: Exception) {
                logAnimationFailure(error)
                false
            } catch (error: LinkageError) {
                logAnimationFailure(error)
                false
            }
            if (!animationValid && strictRendering) {
                throw VideoFrameProcessingException(
                    IllegalStateException("Digital Streak could not evaluate its timeline event"),
                )
            }

            resolution[0] = width.toFloat()
            resolution[1] = height.toFloat()
            program.setFloatsUniform("uResolution", resolution)
            program.setFloatUniform("uTimeSeconds", localTimeUs / 1_000_000f)
            program.setFloatUniform("uMix", ((data["mix"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f))
            program.setFloatUniform("uIntensity", value("intensity", 65f, 0f, 100f) / 100f)
            program.setFloatUniform("uStreakAmount", value("digitalStreakAmount", 55f, 0f, 100f) / 100f)
            program.setFloatUniform("uStreakDensity", value("digitalStreakDensity", 2f, 0f, 4f))
            program.setFloatUniform("uStreakLength", value("digitalStreakLength", 34f, 3f, 65f) / 100f)
            program.setFloatUniform("uStreakThickness", value("digitalStreakThickness", 2f, 1f, 8f))
            program.setFloatUniform("uStreakLifetime", value("digitalStreakLifetime", 420f, 80f, 900f) / 1000f)
            program.setFloatUniform("uStreakGlow", value("digitalStreakGlow", 35f, 0f, 100f) / 100f)
            program.setFloatUniform("uDirection", value("direction", 0f, 0f, 360f))
            program.setFloatUniform("uDirectionVariation", value("digitalStreakDirectionVariation", 15f, 0f, 100f) / 100f)
            program.setFloatUniform("uSpeed", value("speed", 0.65f, 0f, 1f))
            program.setFloatUniform("uPalette", value("digitalStreakPalette", 0f, 0f, 3f))
            program.setFloatUniform("uBlendMode", value("overlayBlendMode", 1f, 0f, 2f))
            program.setFloatUniform("uAnimationMode", value("animationMode", 1f, 0f, 2f))
            program.setFloatUniform("uSeed", value("seed", 1f, 0f, 9999f))
            program.setFloatUniform("uEventEnvelope", if (animationValid) animation[7].coerceIn(0f, 1f) else 1f)
            program.setFloatUniform("uEventSeed", if (animationValid) animation[10] else value("seed", 1f, 0f, 9999f))
            program.setFloatUniform("uEventIndex", if (animationValid) animation[4] else 0f)
            program.setFloatUniform("uEventStrength", if (animationValid) animation[5].coerceIn(0f, 2f) else 1f)
        }
    } catch (error: VideoFrameProcessingException) {
        if (strictRendering) throw error
        Log.e(TAG, "Digital Streak shader setup failed; preserving the prior FX003 frame", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: RuntimeException) {
        if (strictRendering) throw error
        Log.e(TAG, "Digital Streak setup failed; preserving the prior FX003 frame", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: GlUtil.GlException) {
        if (strictRendering) throw error
        Log.e(TAG, "Digital Streak GL setup failed; preserving the prior FX003 frame", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    }

    private fun logAnimationFailure(error: Throwable) {
        if (animationFailureLogged.compareAndSet(false, true)) {
            Log.e(TAG, "Digital Streak timeline evaluation failed", error)
        }
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokDigitalStreak"
        val identityEffect = object : RgbMatrix {
            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
                floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)
        }
    }
}

@OptIn(UnstableApi::class)
internal class CineRokCompositeGlitchEffect(
    private val effectData: AtomicReference<Map<*, *>>,
    private val timeAt: (Map<*, *>, Long) -> Long,
    private val animationAt: (Map<*, *>, Long, FloatArray) -> Unit,
    private val strictRendering: Boolean,
) : GlEffect {
    private val animation = FloatArray(13)
    private val packedUniforms = Array(PACKED_UNIFORM_COUNT) { FloatArray(4) }
    private val animationFailureLogged = AtomicBoolean(false)

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_composite_glitch_es2,
            fallbackFragmentShaderId = if (strictRendering) {
                null
            } else {
                R.raw.cinerok_passthrough_es2
            },
            fallbackEffectName = "Composite Glitch",
            effectRevision = { effectData.get().hashCode() },
        ) { program, frameTimeUs, width, height ->
            val data = effectData.get()
            val parameters = data["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            val modules = (data["modules"] as? List<*>)
                ?.filterIsInstance<String>()
                ?.toSet()
            fun value(key: String, fallback: Float, min: Float = 0f, max: Float = 100f): Float {
                val raw = (parameters[key] as? Number)?.toFloat() ?: fallback
                return (if (raw.isFinite()) raw else fallback).coerceIn(min, max)
            }
            fun moduleValue(
                module: String,
                key: String,
                fallback: Float,
                min: Float = 0f,
                max: Float = 100f,
            ): Float = if (modules == null || module in modules) {
                value(key, fallback, min, max)
            } else {
                0f
            }
            animation.fill(0f)
            val localTimeUs = timeAt(data, frameTimeUs).coerceAtLeast(0L)
            val animationValid = try {
                animationAt(data, localTimeUs, animation)
                val finite = animation.all { it.isFinite() }
                if (!finite) {
                    logAnimationFailure(
                        IllegalStateException("Native animation returned non-finite values"),
                    )
                }
                finite
            } catch (error: Exception) {
                logAnimationFailure(error)
                false
            } catch (error: LinkageError) {
                logAnimationFailure(error)
                false
            }
            // A native animation failure must not silently turn the whole
            // effect off. Render a deterministic, visible static event until
            // animation evaluation recovers.
            fun animationValue(index: Int, fallback: Float): Float =
                if (animationValid) animation[index] else fallback
            val algorithmVersion = (data["algorithmVersion"] as? Number)?.toInt() ?: 1
            val renderMode = if (algorithmVersion >= 4) {
                value("renderMode", 0f, 0f, 2f)
            } else {
                0f
            }
            packedUniforms.forEach { it.fill(0f) }
            setPacked("uResolution", width.toFloat(), height.toFloat())
            setPacked("uMix", ((data["mix"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f))
            setPacked("uEdgeMode", value("edgeMode", 1f, 0f, 1f))
            setPacked("uCompositeMode", if (renderMode in 0.5f..1.5f) 0f else 1f)
            setPacked("uTimeSeconds", localTimeUs / 1_000_000f)
            setPacked("uGlitchIntensity", value("intensity", 65f) / 100f)
            setPacked("uEventEnvelope", animationValue(0, 1f))
            setPacked("uEventDirectionX", animationValue(1, 1f))
            setPacked("uEventDirectionY", animationValue(2, 0f))
            setPacked("uEventSeed", animationValue(3, value("seed", 1f, 0f, 9999f)))
            setPacked("uEventIndex", animationValue(4, 0f))
            setPacked("uEventStrength", animationValue(5, 1f))
            setPacked("uSecondaryEnvelope", animationValue(6, 0f))
            setPacked("uTuningVersion", algorithmVersion.toFloat())
            setPacked("uStrengthProfile", value("strengthProfile", 1f, 0f, 3f))
            setPacked("uHorizontalSlice", moduleValue("horizontalSlice", "sliceAmount", 55f) / 100f)
            setPacked("uSliceDensity", moduleValue("horizontalSlice", "sliceDensity", 24f, 1f, 64f))
            setPacked("uSliceProbability", moduleValue("horizontalSlice", "sliceProbability", 40f) / 100f)
            setPacked("uVerticalSlice", moduleValue("verticalSlice", "verticalSliceAmount", 20f) / 100f)
            setPacked("uStretchAmount", moduleValue("stretch", "stretchAmount", 0f) / 100f)
            setPacked("uStretchDirection", moduleValue("stretch", "stretchDirection", 0f, 0f, 1f))
            setPacked("uStretchRegionCount", moduleValue("stretch", "stretchRegionCount", 3f, 1f, 6f))
            setPacked("uStretchAnchor", moduleValue("stretch", "stretchAnchor", 0f, 0f, 2f))
            setPacked("uStretchSoftness", moduleValue("stretch", "stretchSoftness", 12f, 0f, 50f) / 100f)
            setPacked("uBlockSize", moduleValue("block", "blockSize", 32f, 4f, 128f))
            setPacked("uBlockAspect", moduleValue("block", "blockAspect", 0f, 0f, 2f))
            setPacked("uBlockProbability", moduleValue("block", "blockProbability", 25f) / 100f)
            setPacked("uBlockBehavior", moduleValue("block", "blockBehavior", 0f, 0f, 2f))
            setPacked("uNoiseAmount", moduleValue("noise", "noiseAmount", 20f) / 100f)
            setPacked("uNoiseStreakAmount", moduleValue("noise", "noiseStreakAmount", 0f) / 100f)
            setPacked("uNoiseColorMode", moduleValue("noise", "noiseColorMode", 0f, 0f, 1f))
            setPacked("uScanlineStrength", moduleValue("scanlines", "scanlineStrength", 8f) / 100f)
            setPacked("uScanlineDensity", moduleValue("scanlines", "scanlineDensity", height * 0.5f, 1f, 1200f))
            setPacked("uScanlineThickness", moduleValue("scanlines", "scanlineThickness", 18f, 1f, 50f) / 100f)
            setPacked("uScanlineSpeed", moduleValue("scanlines", "scanlineSpeed", 0f, 0f, 20f))
            setPacked("uBlurAmount", moduleValue("blur", "blurAmount", 0f) / 100f)
            setPacked("uBlurQuality", moduleValue("blur", "blurQuality", 1f, 0f, 2f))
            setPacked("uRgbOffset", moduleValue("rgb", "rgbAmount", 40f) / 100f)
            setPacked("uWaveAmount", moduleValue("wave", "waveAmount", 0f) / 100f)
            setPacked("uWaveFrequency", moduleValue("wave", "waveFrequency", 7f, 1f, 40f))
            setPacked("uQuantization", moduleValue("quantize", "quantization", 0f) / 100f)
            setPacked("uDirection", value("direction", 0f, 0f, 360f))
            setPacked("uSpatialJitterAmount", moduleValue("spatialJitter", "spatialJitterAmount", 0f) / 100f)
            setPacked(
                "uProceduralOptions",
                renderMode,
                value("overlayBlendMode", 1f, 0f, 2f),
                if (algorithmVersion >= 4) {
                    moduleValue("proceduralGraphics", "proceduralAmount", 0f) / 100f
                } else {
                    0f
                },
                value("preset", 0f, 0f, 9f),
            )
            setPacked(
                "uProceduralModuleEvents",
                if (algorithmVersion >= 5) 1f else 0f,
                animationValue(7, 1f),
                animationValue(8, 1f),
                animationValue(9, 1f),
            )
            setPacked(
                "uProceduralModuleKeys",
                animationValue(10, 17f),
                animationValue(11, 37f),
                animationValue(12, 59f),
            )
            packedUniforms.forEachIndexed { index, vector ->
                program.setFloatsUniform("uGlitchParams$index", vector)
            }
        }
    } catch (error: Exception) {
        logGlFailure(context, TAG, "shader setup", error)
        if (strictRendering) {
            throw VideoFrameProcessingException(error)
        }
        Log.e(TAG, "Composite Glitch shader setup failed; showing original frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    } catch (error: LinkageError) {
        logGlFailure(context, TAG, "renderer setup", error)
        if (strictRendering) {
            throw VideoFrameProcessingException(error)
        }
        Log.e(TAG, "Composite Glitch renderer is unavailable; showing original frames", error)
        identityEffect.toGlShaderProgram(context, useHdr)
    }

    private fun setPacked(name: String, value: Float) {
        val component = PACKED_UNIFORM_OFFSETS[name]
            ?: error("Unknown Composite Glitch uniform: $name")
        packedUniforms[component / 4][component % 4] = value
    }

    private fun setPacked(name: String, x: Float, y: Float) {
        val component = PACKED_UNIFORM_OFFSETS[name]
            ?: error("Unknown Composite Glitch uniform: $name")
        setPackedComponent(component, x)
        setPackedComponent(component + 1, y)
    }

    private fun setPacked(name: String, x: Float, y: Float, z: Float) {
        val component = PACKED_UNIFORM_OFFSETS[name]
            ?: error("Unknown Composite Glitch uniform: $name")
        setPackedComponent(component, x)
        setPackedComponent(component + 1, y)
        setPackedComponent(component + 2, z)
    }

    private fun setPacked(name: String, x: Float, y: Float, z: Float, w: Float) {
        val component = PACKED_UNIFORM_OFFSETS[name]
            ?: error("Unknown Composite Glitch uniform: $name")
        setPackedComponent(component, x)
        setPackedComponent(component + 1, y)
        setPackedComponent(component + 2, z)
        setPackedComponent(component + 3, w)
    }

    private fun setPackedComponent(component: Int, value: Float) {
        packedUniforms[component / 4][component % 4] = value
    }

    private fun logAnimationFailure(error: Throwable) {
        if (animationFailureLogged.compareAndSet(false, true)) {
            Log.e(TAG, "Native animation failed; using deterministic static FX003 fallback", error)
        }
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false

    private companion object {
        const val TAG = "CineRokCompositeGlitch"
        const val PACKED_UNIFORM_COUNT = 14
        val PACKED_UNIFORM_OFFSETS = mapOf(
            "uResolution" to 0,
            "uMix" to 2,
            "uEdgeMode" to 3,
            "uCompositeMode" to 4,
            "uTimeSeconds" to 5,
            "uGlitchIntensity" to 6,
            "uEventEnvelope" to 7,
            "uEventDirectionX" to 8,
            "uEventDirectionY" to 9,
            "uEventSeed" to 10,
            "uEventIndex" to 11,
            "uEventStrength" to 12,
            "uSecondaryEnvelope" to 13,
            "uTuningVersion" to 14,
            "uStrengthProfile" to 15,
            "uHorizontalSlice" to 16,
            "uSliceDensity" to 17,
            "uSliceProbability" to 18,
            "uVerticalSlice" to 19,
            "uStretchAmount" to 20,
            "uStretchDirection" to 21,
            "uStretchRegionCount" to 22,
            "uStretchAnchor" to 23,
            "uStretchSoftness" to 24,
            "uBlockSize" to 25,
            "uBlockAspect" to 26,
            "uBlockProbability" to 27,
            "uBlockBehavior" to 28,
            "uNoiseAmount" to 29,
            "uNoiseStreakAmount" to 30,
            "uNoiseColorMode" to 31,
            "uScanlineStrength" to 32,
            "uScanlineDensity" to 33,
            "uScanlineThickness" to 34,
            "uScanlineSpeed" to 35,
            "uBlurAmount" to 36,
            "uBlurQuality" to 37,
            "uRgbOffset" to 38,
            "uWaveAmount" to 39,
            "uWaveFrequency" to 40,
            "uQuantization" to 41,
            "uDirection" to 42,
            "uSpatialJitterAmount" to 43,
            "uProceduralOptions" to 44,
            "uProceduralModuleEvents" to 48,
            "uProceduralModuleKeys" to 52,
        )
        val identityEffect = object : RgbMatrix {
            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
                floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)
        }
    }
}

@OptIn(UnstableApi::class)
private class CineRokShaderProgram(
    private val context: Context,
    useHdr: Boolean,
    fragmentShaderId: Int,
    fallbackFragmentShaderId: Int? = null,
    private val fallbackEffectName: String = "Custom effect",
    private val effectRevision: (() -> Int)? = null,
    private val onFallbackError: ((Throwable) -> Unit)? = null,
    private val onFallbackRecovered: (() -> Unit)? = null,
    private val prepareInputFrame: ((Int, Long, Int, Int) -> Unit)? = null,
    private val releaseEffectResources: (() -> Unit)? = null,
    private val bindEffectUniforms: (GlProgram, Long, Int, Int) -> Unit,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program = createProgram(context, fragmentShaderId)
    private val fallbackProgram = fallbackFragmentShaderId?.let { createProgram(context, it) }
    private var frameWidth = 1
    private var frameHeight = 1
    private var useFallbackAfterDrawFailure = false
    private var failedEffectRevision: Int? = null

    init {
        configureProgram(program)
        fallbackProgram?.let(::configureProgram)
    }

    private fun configureProgram(target: GlProgram) {
        target.setBufferAttribute(
            "aFramePosition",
            GlUtil.getNormalizedCoordinateBounds(),
            GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
        )
        val identity = GlUtil.create4x4IdentityMatrix()
        target.setFloatsUniform("uTransformationMatrix", identity)
        target.setFloatsUniform("uTexTransformationMatrix", identity)
    }

    private fun createProgram(context: Context, fragmentShaderId: Int): GlProgram = try {
        GlProgram(context, R.raw.cinerok_vertex_shader_es2, fragmentShaderId)
    } catch (error: IOException) {
        throw VideoFrameProcessingException(error)
    } catch (error: GlUtil.GlException) {
        throw VideoFrameProcessingException(error)
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        frameWidth = inputWidth
        frameHeight = inputHeight
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        val revision = effectRevision?.invoke()
        val retryAfterParameterChange = useFallbackAfterDrawFailure && effectRevision != null &&
            revision != failedEffectRevision
        if (retryAfterParameterChange) {
            useFallbackAfterDrawFailure = false
            failedEffectRevision = null
            Log.i(
                "CineRokGlEffects",
                "$fallbackEffectName parameters changed; retrying its effect shader",
            )
        }
        if (useFallbackAfterDrawFailure) {
            drawFallbackFrame(inputTexId, presentationTimeUs, null, revision)
            return
        }
        try {
            prepareInputFrame?.invoke(inputTexId, presentationTimeUs, frameWidth, frameHeight)
            drawFrameWith(program, inputTexId, presentationTimeUs, applyEffectUniforms = true)
            if (retryAfterParameterChange) {
                runCatching { onFallbackRecovered?.invoke() }.onFailure { callbackError ->
                    Log.w("CineRokGlEffects", "Could not report $fallbackEffectName recovery", callbackError)
                }
            }
        } catch (error: GlUtil.GlException) {
            drawFallbackFrame(inputTexId, presentationTimeUs, error, revision)
        } catch (error: Exception) {
            drawFallbackFrame(inputTexId, presentationTimeUs, error, revision)
        }
    }

    private fun drawFallbackFrame(
        inputTexId: Int,
        presentationTimeUs: Long,
        cause: Throwable?,
        effectRevision: Int?,
    ) {
        val fallback = fallbackProgram
        if (fallback == null) {
            val error = cause ?: IllegalStateException("$fallbackEffectName fallback is unavailable")
            Log.e("CineRokGlEffects", "$fallbackEffectName failed without a fallback shader", error)
            throw VideoFrameProcessingException(error, presentationTimeUs)
        }
        if (!useFallbackAfterDrawFailure) {
            useFallbackAfterDrawFailure = true
            failedEffectRevision = effectRevision
            if (cause != null) {
                logGlFailure(context, "CineRokGlEffects", "$fallbackEffectName draw", cause)
                runCatching { onFallbackError?.invoke(cause) }.onFailure { callbackError ->
                    Log.w("CineRokGlEffects", "Could not report $fallbackEffectName failure", callbackError)
                }
            } else {
                Log.e(
                    "CineRokGlEffects",
                    "$fallbackEffectName is using passthrough after a previous draw failure",
                )
            }
        }
        try {
            drawFrameWith(fallback, inputTexId, presentationTimeUs, applyEffectUniforms = false)
        } catch (fallbackError: Exception) {
            Log.e("CineRokGlEffects", "$fallbackEffectName passthrough draw failed", fallbackError)
            throw VideoFrameProcessingException(fallbackError, presentationTimeUs)
        }
    }

    private fun drawFrameWith(
        target: GlProgram,
        inputTexId: Int,
        presentationTimeUs: Long,
        applyEffectUniforms: Boolean,
    ) {
        target.use()
        target.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        if (applyEffectUniforms) {
            bindEffectUniforms(target, presentationTimeUs, frameWidth, frameHeight)
        }
        target.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
    }

    override fun release() {
        try {
            super.release()
        } finally {
            try {
                program.delete()
            } finally {
                try {
                    fallbackProgram?.delete()
                } finally {
                    releaseEffectResources?.invoke()
                }
            }
        }
    }
}

private fun logGlFailure(context: Context, tag: String, stage: String, error: Throwable) {
    val driver = runCatching {
        listOf(
            GLES20.glGetString(GLES20.GL_VENDOR),
            GLES20.glGetString(GLES20.GL_RENDERER),
            GLES20.glGetString(GLES20.GL_VERSION),
        ).joinToString(" | ") { it ?: "unknown" }
    }.getOrDefault("unavailable")
    val fragmentUniformVectors = runCatching {
        val result = IntArray(1)
        GLES20.glGetIntegerv(GLES20.GL_MAX_FRAGMENT_UNIFORM_VECTORS, result, 0)
        result[0]
    }.getOrDefault(-1)
    val fragmentHighPrecision = runCatching {
        val range = IntArray(2)
        val precision = IntArray(1)
        GLES20.glGetShaderPrecisionFormat(
            GLES20.GL_FRAGMENT_SHADER,
            GLES20.GL_HIGH_FLOAT,
            range,
            0,
            precision,
            0,
        )
        "range=${range.contentToString()}, bits=${precision[0]}"
    }.getOrDefault("unavailable")
    val display = context.resources.displayMetrics.let { "${it.widthPixels}x${it.heightPixels}" }
    Log.e(
        tag,
        "$stage failed on GLES [$driver], display=$display, " +
            "maxFragmentUniformVectors=$fragmentUniformVectors, " +
            "fragmentHighp=$fragmentHighPrecision",
        error,
    )
}
