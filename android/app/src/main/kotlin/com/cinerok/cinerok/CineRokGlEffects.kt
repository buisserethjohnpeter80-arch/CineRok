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
import java.io.IOException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.max
import kotlin.math.sqrt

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

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_rgb_split_es2,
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
            program.setFloatUniform("uMotionX", motion?.get(0) ?: 0f)
            program.setFloatUniform("uMotionY", motion?.get(1) ?: 0f)
            program.setFloatUniform("uRadial", motion?.get(2) ?: 0f)
            program.setFloatUniform("uRedOffset", parameter("redOffset", 1.5f, 0f, 5f))
            program.setFloatUniform("uBlueOffset", parameter("blueOffset", 1.5f, 0f, 5f))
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
            program.setFloatUniform("uAspect", aspect)
            resolutionOutput[0] = width.toFloat()
            resolutionOutput[1] = height.toFloat()
            program.setFloatsUniform("uResolution", resolutionOutput)
            program.setFloatUniform("uAlgorithmVersion", algorithmVersion.toFloat())
            program.setFloatUniform("uPresetVersion", presetVersion.toFloat())
            program.setFloatUniform("uRadialCenterX", centerX)
            program.setFloatUniform("uRadialCenterY", centerY)
            program.setFloatUniform("uRadialReference", radialReference.coerceAtLeast(0.00001f))
            program.setFloatUniform("uFalloff", parameter("falloff", 1.5f, 0.1f, 4f))
            val edgeMode = if (algorithmVersion < 2) 0f else parameter("edgeMode", 1f, 0f, 1f)
            program.setFloatUniform("uEdgeMode", edgeMode)
            program.setFloatUniform(
                "uMaximumDisplacementRatio",
                parameter("maxDisplacementRatio", 0.04f, 0.005f, 0.08f),
            )
            redChannelScaleOutput[0] = parameter("redOffsetX", 100f, -200f, 200f) / 100f
            redChannelScaleOutput[1] = parameter("redOffsetY", 0f, -200f, 200f) / 100f
            greenChannelScaleOutput[0] = parameter("greenOffsetX", 0f, -200f, 200f) / 100f
            greenChannelScaleOutput[1] = parameter("greenOffsetY", 0f, -200f, 200f) / 100f
            blueChannelScaleOutput[0] = parameter("blueOffsetX", -100f, -200f, 200f) / 100f
            blueChannelScaleOutput[1] = parameter("blueOffsetY", 0f, -200f, 200f) / 100f
            program.setFloatsUniform("uRedChannelScale", redChannelScaleOutput)
            program.setFloatsUniform("uGreenChannelScale", greenChannelScaleOutput)
            program.setFloatsUniform("uBlueChannelScale", blueChannelScaleOutput)
            if (presetVersion >= 2) {
                program.setFloatUniform("uRedOffset", 0f)
                program.setFloatUniform("uBlueOffset", 0f)
            }
            // A failed native motion calculation must leave the source frame visible.
            val mix = ((data["mix"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f)
            program.setFloatUniform("uMix", if (motion == null) 0f else mix)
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
private class CineRokShaderProgram(
    context: Context,
    useHdr: Boolean,
    fragmentShaderId: Int,
    fallbackFragmentShaderId: Int? = null,
    private val fallbackEffectName: String = "Custom effect",
    private val bindEffectUniforms: (GlProgram, Long, Int, Int) -> Unit,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program = createProgram(context, fragmentShaderId)
    private val fallbackProgram = fallbackFragmentShaderId?.let { createProgram(context, it) }
    private var frameWidth = 1
    private var frameHeight = 1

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
        try {
            drawFrameWith(program, inputTexId, presentationTimeUs, applyEffectUniforms = true)
        } catch (error: GlUtil.GlException) {
            val fallback = fallbackProgram
            if (fallback == null) {
                Log.e("CineRokGlEffects", "Custom video effect failed while drawing a frame", error)
                throw VideoFrameProcessingException(error, presentationTimeUs)
            }
            Log.e("CineRokGlEffects", "$fallbackEffectName draw failed; showing the unmodified frame", error)
            try {
                drawFrameWith(fallback, inputTexId, presentationTimeUs, applyEffectUniforms = false)
            } catch (fallbackError: GlUtil.GlException) {
                Log.e("CineRokGlEffects", "$fallbackEffectName fallback draw also failed", fallbackError)
                throw VideoFrameProcessingException(fallbackError, presentationTimeUs)
            }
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
                fallbackProgram?.delete()
            }
        }
    }
}
