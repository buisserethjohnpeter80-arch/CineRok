package com.cinerok.cinerok

import android.content.Context
import android.opengl.GLES20
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import java.io.IOException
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
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        CineRokShaderProgram(context, useHdr, R.raw.cinerok_rgb_split_es2) { program, timeUs, width, height ->
            val motion = motionAt(timeUs)
            program.setFloatUniform("uMotionX", motion.getOrElse(0) { 0.0 }.toFloat())
            program.setFloatUniform("uMotionY", motion.getOrElse(1) { 0.0 }.toFloat())
            program.setFloatUniform("uRadial", motion.getOrElse(2) { 0.0 }.toFloat())
            program.setFloatUniform("uRedOffset", redOffsetPercent.coerceIn(0f, 5f))
            program.setFloatUniform("uBlueOffset", blueOffsetPercent.coerceIn(0f, 5f))
            program.setFloatUniform("uAspect", width.toFloat() / max(height, 1))
            program.setFloatUniform("uMix", mix.coerceIn(0f, 1f))
        }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean =
        mix <= 0f || intensity <= 0f ||
            (redOffsetPercent <= 0f && blueOffsetPercent <= 0f)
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
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        CineRokShaderProgram(context, useHdr, R.raw.cinerok_digital_glitch_es2) { program, timeUs, width, height ->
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

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean =
        mix <= 0f || intensity <= 0f
}

@OptIn(UnstableApi::class)
private class CineRokShaderProgram(
    context: Context,
    useHdr: Boolean,
    fragmentShaderId: Int,
    private val bindEffectUniforms: (GlProgram, Long, Int, Int) -> Unit,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program = try {
        GlProgram(context, R.raw.cinerok_vertex_shader_es2, fragmentShaderId)
    } catch (error: IOException) {
        throw VideoFrameProcessingException(error)
    } catch (error: GlUtil.GlException) {
        throw VideoFrameProcessingException(error)
    }
    private var frameWidth = 1
    private var frameHeight = 1

    init {
        program.setBufferAttribute(
            "aFramePosition",
            GlUtil.getNormalizedCoordinateBounds(),
            GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
        )
        val identity = GlUtil.create4x4IdentityMatrix()
        program.setFloatsUniform("uTransformationMatrix", identity)
        program.setFloatsUniform("uTexTransformationMatrix", identity)
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        frameWidth = inputWidth
        frameHeight = inputHeight
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        try {
            program.use()
            program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
            bindEffectUniforms(program, presentationTimeUs, frameWidth, frameHeight)
            program.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        } catch (error: GlUtil.GlException) {
            throw VideoFrameProcessingException(error, presentationTimeUs)
        }
    }
}
