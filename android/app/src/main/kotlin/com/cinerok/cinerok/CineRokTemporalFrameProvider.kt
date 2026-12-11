package com.cinerok.cinerok

import android.content.Context
import android.opengl.GLES20
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.UnstableApi
import java.io.IOException
import kotlin.math.min
import kotlin.math.roundToInt

private const val OPTICAL_FLOW_PYRAMID_LEVELS = 3

internal data class CineRokTemporalFrame(
    val textureId: Int,
    val sourceId: Long,
    val clipId: Long,
    val streamGeneration: Long,
    val sourceTimestampUs: Long,
    val timelineTimestampUs: Long,
    val width: Int,
    val height: Int,
    val pyramidTextureIds: IntArray,
    val pyramidWidths: IntArray,
    val pyramidHeights: IntArray,
) {
    fun toNativeFields(): LongArray = longArrayOf(
        textureId.toLong(),
        sourceId,
        clipId,
        streamGeneration,
        sourceTimestampUs,
        timelineTimestampUs,
        width.toLong(),
        height.toLong(),
    )
}

internal data class CineRokTemporalFramePair(
    val previous: CineRokTemporalFrame,
    val current: CineRokTemporalFrame,
    val sourceDeltaSeconds: Double,
    val timelineDeltaSeconds: Double,
)

/**
 * Keeps two bounded, three-level pyramids of actual Media3 input frames.
 * All methods must run on the GL context thread that owns the input texture.
 * The returned pair is valid for the current GL command stream; callers must
 * consume it before asking this provider to capture another frame.
 */
@OptIn(UnstableApi::class)
internal class CineRokTemporalFrameProvider(
    context: Context,
    private val sourceId: Long,
    private val clipId: Long,
    private val maximumGapUs: Long = DEFAULT_MAXIMUM_GAP_US,
    private val maximumAnalysisWidth: Int = DEFAULT_MAX_ANALYSIS_WIDTH,
    private val maximumAnalysisHeight: Int = DEFAULT_MAX_ANALYSIS_HEIGHT,
) {
    private val copyProgram = createCopyProgram(context)
    private val textures = Array(2) { IntArray(OPTICAL_FLOW_PYRAMID_LEVELS) }
    private val pyramidWidths = IntArray(OPTICAL_FLOW_PYRAMID_LEVELS)
    private val pyramidHeights = IntArray(OPTICAL_FLOW_PYRAMID_LEVELS)
    private val framebuffer = IntArray(1)
    private var inputFrameWidth = 0
    private var inputFrameHeight = 0
    private var analysisWidth = 0
    private var analysisHeight = 0
    private var writeIndex = 0
    private var previous: CineRokTemporalFrame? = null
    private var streamGeneration = 0L
    private var released = false

    init {
        copyProgram.setBufferAttribute(
            "aFramePosition",
            GlUtil.getNormalizedCoordinateBounds(),
            GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
        )
        val identity = GlUtil.create4x4IdentityMatrix()
        copyProgram.setFloatsUniform("uTransformationMatrix", identity)
        copyProgram.setFloatsUniform("uTexTransformationMatrix", identity)
        GLES20.glGenFramebuffers(1, framebuffer, 0)
        check(framebuffer[0] != 0) { "Could not allocate temporal frame framebuffer" }
    }

    /**
     * Captures a frame and returns a timestamp-validated previous/current
     * pair when one is available. A first frame, seek, clip boundary, or
     * invalid interval returns null and starts a fresh history window.
     */
    fun capture(
        inputTextureId: Int,
        sourceTimestampUs: Long,
        timelineTimestampUs: Long,
        inputWidth: Int,
        inputHeight: Int,
    ): CineRokTemporalFramePair? {
        check(!released) { "Temporal frame provider has been released" }
        if (inputTextureId == 0 || sourceTimestampUs < 0L ||
            timelineTimestampUs < 0L || inputWidth < 2 || inputHeight < 2
        ) {
            resetWindow()
            return null
        }
        ensureTextures(inputWidth, inputHeight)

        val targetPyramid = textures[writeIndex]
        copyInputToAnalysisTexture(inputTextureId, targetPyramid[0])
        buildPyramid(targetPyramid)
        val current = CineRokTemporalFrame(
            textureId = targetPyramid[0],
            sourceId = sourceId,
            clipId = clipId,
            streamGeneration = streamGeneration,
            sourceTimestampUs = sourceTimestampUs,
            timelineTimestampUs = timelineTimestampUs,
            width = analysisWidth,
            height = analysisHeight,
            // These backing arrays stay stable until resolution changes. The
            // previous/current pair is consumed before the next frame writes
            // into the same ping-pong texture slot.
            pyramidTextureIds = targetPyramid,
            pyramidWidths = pyramidWidths,
            pyramidHeights = pyramidHeights,
        )
        val prior = previous
        previous = current
        writeIndex = 1 - writeIndex
        if (prior == null) return null

        val status = validateTemporalFramePairNative(
            prior.toNativeFields(),
            current.toNativeFields(),
            maximumGapUs.coerceAtLeast(1L),
        )
        if (status != STATUS_READY) {
            return null
        }
        val sourceDeltaUs = current.sourceTimestampUs - prior.sourceTimestampUs
        val timelineDeltaUs =
            current.timelineTimestampUs - prior.timelineTimestampUs
        if (sourceDeltaUs <= 0L || timelineDeltaUs <= 0L) return null
        return CineRokTemporalFramePair(
            previous = prior,
            current = current,
            sourceDeltaSeconds = sourceDeltaUs / 1_000_000.0,
            timelineDeltaSeconds = timelineDeltaUs / 1_000_000.0,
        )
    }

    /** Clears temporal identity after a seek, source switch, or stream flush. */
    fun reset() {
        check(!released) { "Temporal frame provider has been released" }
        resetWindow()
    }

    /** Releases only resources allocated by this provider. */
    fun release() {
        if (released) return
        deleteTextures()
        if (framebuffer[0] != 0) GLES20.glDeleteFramebuffers(1, framebuffer, 0)
        copyProgram.delete()
        previous = null
        released = true
    }

    private fun resetWindow() {
        previous = null
        writeIndex = 0
        streamGeneration += 1L
    }

    private fun ensureTextures(inputWidth: Int, inputHeight: Int) {
        if (inputFrameWidth == inputWidth && inputFrameHeight == inputHeight) return
        if (textures.any { pyramid -> pyramid.any { it != 0 } }) {
            deleteTextures()
        }
        previous = null
        writeIndex = 0
        streamGeneration += 1L
        val scale = min(
            1.0,
            min(
                maximumAnalysisWidth.coerceAtLeast(2).toDouble() / inputWidth,
                maximumAnalysisHeight.coerceAtLeast(2).toDouble() / inputHeight,
            ),
        )
        analysisWidth = (inputWidth * scale).roundToInt().coerceAtLeast(2)
        analysisHeight = (inputHeight * scale).roundToInt().coerceAtLeast(2)
        pyramidWidths[0] = analysisWidth
        pyramidHeights[0] = analysisHeight
        for (level in 1 until OPTICAL_FLOW_PYRAMID_LEVELS) {
            pyramidWidths[level] = ((pyramidWidths[level - 1] + 1) / 2).coerceAtLeast(2)
            pyramidHeights[level] = ((pyramidHeights[level - 1] + 1) / 2).coerceAtLeast(2)
        }
        val previousActiveTexture = IntArray(1)
        val previousTextureBinding = IntArray(1)
        GLES20.glGetIntegerv(GLES20.GL_ACTIVE_TEXTURE, previousActiveTexture, 0)
        GLES20.glGetIntegerv(GLES20.GL_TEXTURE_BINDING_2D, previousTextureBinding, 0)
        try {
            for (slot in textures.indices) {
                for (level in 0 until OPTICAL_FLOW_PYRAMID_LEVELS) {
                    val generated = IntArray(1)
                    GLES20.glGenTextures(1, generated, 0)
                    val textureId = generated[0]
                    check(textureId != 0) { "Could not allocate temporal pyramid texture" }
                    textures[slot][level] = textureId
                    GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
                    GLES20.glTexImage2D(
                        GLES20.GL_TEXTURE_2D,
                        0,
                        GLES20.GL_RGBA,
                        pyramidWidths[level],
                        pyramidHeights[level],
                        0,
                        GLES20.GL_RGBA,
                        GLES20.GL_UNSIGNED_BYTE,
                        null,
                    )
                }
            }
        } catch (error: Exception) {
            deleteTextures()
            throw error
        } finally {
            GLES20.glActiveTexture(previousActiveTexture[0])
            GLES20.glBindTexture(
                GLES20.GL_TEXTURE_2D,
                previousTextureBinding[0],
            )
        }
        val previousFramebuffer = IntArray(1)
        GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, previousFramebuffer, 0)
        try {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, framebuffer[0])
            for (pyramid in textures) {
                for (textureId in pyramid) {
                    GLES20.glFramebufferTexture2D(
                        GLES20.GL_FRAMEBUFFER,
                        GLES20.GL_COLOR_ATTACHMENT0,
                        GLES20.GL_TEXTURE_2D,
                        textureId,
                        0,
                    )
                    val status = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER)
                    check(status == GLES20.GL_FRAMEBUFFER_COMPLETE) {
                        "Temporal frame framebuffer is incomplete: 0x${status.toString(16)}"
                    }
                }
            }
        } catch (error: Exception) {
            deleteTextures()
            throw error
        } finally {
            GLES20.glBindFramebuffer(
                GLES20.GL_FRAMEBUFFER,
                previousFramebuffer[0],
            )
        }
        inputFrameWidth = inputWidth
        inputFrameHeight = inputHeight
    }

    private fun copyInputToAnalysisTexture(inputTextureId: Int, targetTextureId: Int) {
        renderTextureCopy(inputTextureId, targetTextureId, analysisWidth, analysisHeight)
    }

    private fun buildPyramid(targetPyramid: IntArray) {
        for (level in 1 until OPTICAL_FLOW_PYRAMID_LEVELS) {
            renderTextureCopy(
                targetPyramid[level - 1],
                targetPyramid[level],
                pyramidWidths[level],
                pyramidHeights[level],
            )
        }
    }

    private fun renderTextureCopy(
        inputTextureId: Int,
        targetTextureId: Int,
        targetWidth: Int,
        targetHeight: Int,
    ) {
        val previousFramebuffer = IntArray(1)
        val previousViewport = IntArray(4)
        GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, previousFramebuffer, 0)
        GLES20.glGetIntegerv(GLES20.GL_VIEWPORT, previousViewport, 0)
        try {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, framebuffer[0])
            GLES20.glFramebufferTexture2D(
                GLES20.GL_FRAMEBUFFER,
                GLES20.GL_COLOR_ATTACHMENT0,
                GLES20.GL_TEXTURE_2D,
                targetTextureId,
                0,
            )
            GLES20.glViewport(0, 0, targetWidth, targetHeight)
            copyProgram.use()
            copyProgram.setSamplerTexIdUniform("uTexSampler", inputTextureId, 0)
            copyProgram.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        } finally {
            GLES20.glBindFramebuffer(
                GLES20.GL_FRAMEBUFFER,
                previousFramebuffer[0],
            )
            GLES20.glViewport(
                previousViewport[0],
                previousViewport[1],
                previousViewport[2],
                previousViewport[3],
            )
        }
    }

    private fun deleteTextures() {
        val allocated = textures.flatMap { it.asIterable() }.filter { it != 0 }.toIntArray()
        if (allocated.isNotEmpty()) GLES20.glDeleteTextures(allocated.size, allocated, 0)
        textures.forEach { it.fill(0) }
    }

    private external fun validateTemporalFramePairNative(
        previous: LongArray,
        current: LongArray,
        maximumGapUs: Long,
    ): Int

    private companion object {
        const val STATUS_READY = 0
        const val DEFAULT_MAXIMUM_GAP_US = 500_000L
        const val DEFAULT_MAX_ANALYSIS_WIDTH = 640
        const val DEFAULT_MAX_ANALYSIS_HEIGHT = 360

        fun createCopyProgram(context: Context): GlProgram = try {
            GlProgram(
                context,
                R.raw.cinerok_vertex_shader_es2,
                R.raw.cinerok_passthrough_es2,
            )
        } catch (error: IOException) {
            throw IllegalStateException("Could not create temporal frame copy shader", error)
        } catch (error: GlUtil.GlException) {
            throw IllegalStateException("Could not link temporal frame copy shader", error)
        }
    }
}

/**
 * Computes a bounded coarse-to-fine Lucas-Kanade field from a timestamp-
 * validated frame pair. The finest field stores analysis-pixel motion in RG
 * and correspondence confidence in B; callers consume it on the same GL queue.
 */
@OptIn(UnstableApi::class)
internal class CineRokOpticalFlowField(context: Context) {
    private val program = createProgram(context)
    private val framebuffer = IntArray(1)
    private val outputTextures = Array(OPTICAL_FLOW_PYRAMID_LEVELS) { IntArray(1) }
    private val outputWidths = IntArray(OPTICAL_FLOW_PYRAMID_LEVELS)
    private val outputHeights = IntArray(OPTICAL_FLOW_PYRAMID_LEVELS)
    private val texelSize = FloatArray(2)
    private val initialFlowScale = FloatArray(2)
    private var released = false

    init {
        program.setBufferAttribute(
            "aFramePosition",
            GlUtil.getNormalizedCoordinateBounds(),
            GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
        )
        val identity = GlUtil.create4x4IdentityMatrix()
        program.setFloatsUniform("uTransformationMatrix", identity)
        program.setFloatsUniform("uTexTransformationMatrix", identity)
        GLES20.glGenFramebuffers(1, framebuffer, 0)
        check(framebuffer[0] != 0) { "Could not allocate optical flow framebuffer" }
        ensureOutput(0, 2, 2)
    }

    val textureId: Int
        get() = outputTextures[0][0]

    fun render(pair: CineRokTemporalFramePair): Int {
        check(!released) { "Optical flow field has been released" }
        val previousFramebuffer = IntArray(1)
        val previousViewport = IntArray(4)
        GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, previousFramebuffer, 0)
        GLES20.glGetIntegerv(GLES20.GL_VIEWPORT, previousViewport, 0)
        try {
            for (level in OPTICAL_FLOW_PYRAMID_LEVELS - 1 downTo 0) {
                val width = pair.current.pyramidWidths[level]
                val height = pair.current.pyramidHeights[level]
                ensureOutput(level, width, height)
                GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, framebuffer[0])
                GLES20.glFramebufferTexture2D(
                    GLES20.GL_FRAMEBUFFER,
                    GLES20.GL_COLOR_ATTACHMENT0,
                    GLES20.GL_TEXTURE_2D,
                    outputTextures[level][0],
                    0,
                )
                GLES20.glViewport(0, 0, width, height)
                program.use()
                texelSize[0] = 1f / width
                texelSize[1] = 1f / height
                program.setSamplerTexIdUniform(
                    "uPreviousFrame",
                    pair.previous.pyramidTextureIds[level],
                    0,
                )
                program.setSamplerTexIdUniform(
                    "uCurrentFrame",
                    pair.current.pyramidTextureIds[level],
                    1,
                )
                val hasInitialFlow = level < OPTICAL_FLOW_PYRAMID_LEVELS - 1
                val initialFlowTexture = if (hasInitialFlow) {
                    outputTextures[level + 1][0]
                } else {
                    // Keep the sampler on a valid, non-render-target texture
                    // even though the coarse pass does not read it.
                    pair.current.pyramidTextureIds[level]
                }
                program.setSamplerTexIdUniform("uInitialFlow", initialFlowTexture, 2)
                if (hasInitialFlow) {
                    initialFlowScale[0] =
                        width.toFloat() / pair.current.pyramidWidths[level + 1]
                    initialFlowScale[1] =
                        height.toFloat() / pair.current.pyramidHeights[level + 1]
                } else {
                    initialFlowScale[0] = 1f
                    initialFlowScale[1] = 1f
                }
                program.setFloatsUniform("uTexelSize", texelSize)
                program.setFloatsUniform("uInitialFlowScale", initialFlowScale)
                program.setFloatUniform("uHasInitialFlow", if (hasInitialFlow) 1f else 0f)
                program.setFloatUniform(
                    "uIterations",
                    when (level) {
                        OPTICAL_FLOW_PYRAMID_LEVELS - 1 -> 4f
                        1 -> 3f
                        else -> 2f
                    },
                )
                program.bindAttributesAndUniforms()
                GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            }
        } finally {
            GLES20.glBindFramebuffer(
                GLES20.GL_FRAMEBUFFER,
                previousFramebuffer[0],
            )
            GLES20.glViewport(
                previousViewport[0],
                previousViewport[1],
                previousViewport[2],
                previousViewport[3],
            )
        }
        return textureId
    }

    fun release() {
        if (released) return
        outputTextures.forEach { texture ->
            if (texture[0] != 0) GLES20.glDeleteTextures(1, texture, 0)
        }
        if (framebuffer[0] != 0) GLES20.glDeleteFramebuffers(1, framebuffer, 0)
        program.delete()
        released = true
    }

    private fun ensureOutput(level: Int, width: Int, height: Int) {
        val outputTexture = outputTextures[level]
        val safeWidth = width.coerceAtLeast(2)
        val safeHeight = height.coerceAtLeast(2)
        if (outputWidths[level] == safeWidth && outputHeights[level] == safeHeight &&
            outputTexture[0] != 0
        ) return
        if (outputTexture[0] != 0) GLES20.glDeleteTextures(1, outputTexture, 0)
        outputTexture[0] = 0

        val previousActiveTexture = IntArray(1)
        val previousTextureBinding = IntArray(1)
        GLES20.glGetIntegerv(GLES20.GL_ACTIVE_TEXTURE, previousActiveTexture, 0)
        GLES20.glGetIntegerv(GLES20.GL_TEXTURE_BINDING_2D, previousTextureBinding, 0)
        try {
            try {
                GLES20.glGenTextures(1, outputTexture, 0)
                check(outputTexture[0] != 0) { "Could not allocate optical flow texture" }
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, outputTexture[0])
                GLES20.glTexParameteri(
                    GLES20.GL_TEXTURE_2D,
                    GLES20.GL_TEXTURE_MIN_FILTER,
                    GLES20.GL_LINEAR,
                )
                GLES20.glTexParameteri(
                    GLES20.GL_TEXTURE_2D,
                    GLES20.GL_TEXTURE_MAG_FILTER,
                    GLES20.GL_LINEAR,
                )
                GLES20.glTexParameteri(
                    GLES20.GL_TEXTURE_2D,
                    GLES20.GL_TEXTURE_WRAP_S,
                    GLES20.GL_CLAMP_TO_EDGE,
                )
                GLES20.glTexParameteri(
                    GLES20.GL_TEXTURE_2D,
                    GLES20.GL_TEXTURE_WRAP_T,
                    GLES20.GL_CLAMP_TO_EDGE,
                )
                GLES20.glTexImage2D(
                    GLES20.GL_TEXTURE_2D,
                    0,
                    GLES20.GL_RGBA,
                    safeWidth,
                    safeHeight,
                    0,
                    GLES20.GL_RGBA,
                    GLES20.GL_UNSIGNED_BYTE,
                    null,
                )
            } finally {
                GLES20.glActiveTexture(previousActiveTexture[0])
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, previousTextureBinding[0])
            }
            val previousFramebuffer = IntArray(1)
            GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, previousFramebuffer, 0)
            try {
                GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, framebuffer[0])
                GLES20.glFramebufferTexture2D(
                    GLES20.GL_FRAMEBUFFER,
                    GLES20.GL_COLOR_ATTACHMENT0,
                    GLES20.GL_TEXTURE_2D,
                    outputTexture[0],
                    0,
                )
                val status = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER)
                check(status == GLES20.GL_FRAMEBUFFER_COMPLETE) {
                    "Optical flow framebuffer is incomplete: 0x${status.toString(16)}"
                }
            } finally {
                GLES20.glBindFramebuffer(
                    GLES20.GL_FRAMEBUFFER,
                    previousFramebuffer[0],
                )
            }
        } catch (error: Exception) {
            if (outputTexture[0] != 0) GLES20.glDeleteTextures(1, outputTexture, 0)
            outputTexture[0] = 0
            outputWidths[level] = 0
            outputHeights[level] = 0
            throw error
        }
        outputWidths[level] = safeWidth
        outputHeights[level] = safeHeight
    }

    private companion object {
        fun createProgram(context: Context): GlProgram = try {
            GlProgram(
                context,
                R.raw.cinerok_vertex_shader_es2,
                R.raw.cinerok_optical_flow_lk_es2,
            )
        } catch (error: IOException) {
            throw IllegalStateException("Could not create optical flow shader", error)
        } catch (error: GlUtil.GlException) {
            throw IllegalStateException("Could not link optical flow shader", error)
        }
    }
}
