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
import kotlin.math.max

@OptIn(UnstableApi::class)
internal class CineRokRgbSplitEffect(
    private val mode: Int,
    private val intensity: Float,
    private val speed: Float,
    private val directionDegrees: Float,
    private val seed: Int,
    private val redOffsetPercent: Float,
    private val blueOffsetPercent: Float,
    private val mix: Float,
    private val motionAt: (Long) -> DoubleArray,
) : GlEffect {
    private val motionFailureLogged = AtomicBoolean(false)

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_rgb_split_es2,
            fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "RGB Split",
        ) { program, timeUs, width, height ->
            val motion = try {
                motionAt(timeUs)
            } catch (error: Exception) {
                logMotionFailure(error)
                null
            } catch (error: LinkageError) {
                logMotionFailure(error)
                null
            }
            val safeMotion = motion?.takeIf { values ->
                values.size >= 3 && values.take(3).all { it.isFinite() }
            }
            if (motion != null && safeMotion == null) {
                logMotionFailure(IllegalStateException("C++ returned invalid RGB motion values"))
            }
            program.setFloatUniform("uMotionX", safeMotion?.get(0)?.toFloat() ?: 0f)
            program.setFloatUniform("uMotionY", safeMotion?.get(1)?.toFloat() ?: 0f)
            program.setFloatUniform("uRadial", safeMotion?.get(2)?.toFloat() ?: 0f)
            program.setFloatUniform("uRedOffset", redOffsetPercent.coerceIn(0f, 5f))
            program.setFloatUniform("uBlueOffset", blueOffsetPercent.coerceIn(0f, 5f))
            program.setFloatUniform("uAspect", width.toFloat() / max(height, 1))
            // A failed native motion calculation must leave the source frame visible.
            program.setFloatUniform("uMix", if (safeMotion == null) 0f else mix.coerceIn(0f, 1f))
        }
    } catch (error: VideoFrameProcessingException) {
        Log.e(TAG, "RGB Split shader initialization failed; using original video frames", error)
        identityRgbEffect.toGlShaderProgram(context, useHdr)
    } catch (error: RuntimeException) {
        Log.e(TAG, "RGB Split setup failed; using original video frames", error)
        identityRgbEffect.toGlShaderProgram(context, useHdr)
    } catch (error: GlUtil.GlException) {
        Log.e(TAG, "RGB Split GL setup failed; using original video frames", error)
        identityRgbEffect.toGlShaderProgram(context, useHdr)
    }

    private fun logMotionFailure(error: Throwable) {
        if (motionFailureLogged.compareAndSet(false, true)) {
            Log.e(TAG, "RGB Split motion calculation failed; bypassing the effect", error)
        }
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean =
        mix <= 0f || intensity <= 0f ||
            (redOffsetPercent <= 0f && blueOffsetPercent <= 0f)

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
internal class CineRokDigitalGlitchEffect(
    private val intensity: Float,
    private val frequency: Float,
    private val sliceSizePercent: Float,
    private val rgbOffsetPercent: Float,
    private val noisePercent: Float,
    private val seed: Int,
    private val mix: Float,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = try {
        CineRokShaderProgram(
            context,
            useHdr,
            R.raw.cinerok_digital_glitch_es2,
            fallbackFragmentShaderId = R.raw.cinerok_passthrough_es2,
            fallbackEffectName = "Digital Glitch",
        ) { program, timeUs, width, height ->
            program.setFloatUniform("uTimeSeconds", timeUs.coerceAtLeast(0L) / 1_000_000f)
            program.setFloatUniform("uIntensity", intensity.coerceIn(0f, 1f))
            program.setFloatUniform("uFrequency", frequency.coerceIn(1f, 30f))
            program.setFloatUniform("uSliceSize", sliceSizePercent.coerceIn(1f, 25f))
            program.setFloatUniform("uRgbOffset", rgbOffsetPercent.coerceIn(0f, 5f))
            program.setFloatUniform("uNoise", noisePercent.coerceIn(0f, 100f))
            program.setFloatUniform("uSeed", seed.coerceAtLeast(0).toFloat())
            program.setFloatUniform("uMix", mix.coerceIn(0f, 1f))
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

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean =
        mix <= 0f || intensity <= 0f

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
