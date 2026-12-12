package com.cinerok.cinerok

import android.content.Context
import android.opengl.GLES20
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.UnstableApi
import java.io.IOException
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

internal class CineRokEchoFrameSelection(
    var fallbackTextureId: Int,
    val textureIds: IntArray,
    val valid: BooleanArray,
)

/**
 * Keeps a bounded, timestamped set of source-frame snapshots for FX008.
 * Capture and sampling happen on the owning GL thread. Snapshots are taken at
 * the requested echo interval, rather than retaining every decoded frame.
 */
@OptIn(UnstableApi::class)
internal class CineRokEchoFrameHistory(
    context: Context,
    private val maximumEchoes: Int = MAX_ECHOES,
    private val maximumTextureWidth: Int = MAX_TEXTURE_SIZE,
    private val maximumTextureHeight: Int = MAX_TEXTURE_SIZE,
) {
    private data class Slot(var timelineUs: Long = INVALID_TIME, var sourceUs: Long = INVALID_TIME)

    private val echoCapacity = maximumEchoes.coerceIn(1, MAX_ECHOES)
    private val copyProgram = createCopyProgram(context)
    private val framebuffer = IntArray(1)
    private val textures = IntArray(echoCapacity + 1)
    private val slots = Array(textures.size) { Slot() }
    private val selectedTextureIds = IntArray(echoCapacity)
    private val selectedValid = BooleanArray(echoCapacity)
    private val usedSlots = BooleanArray(textures.size)
    private val framebufferState = IntArray(1)
    private val viewportState = IntArray(4)
    private val selection = CineRokEchoFrameSelection(
        fallbackTextureId = 0,
        textureIds = selectedTextureIds,
        valid = selectedValid,
    )
    private var writeIndex = 0
    private var frameCount = 0
    private var inputWidth = 0
    private var inputHeight = 0
    private var historyWidth = 0
    private var historyHeight = 0
    private var lastSourceUs = INVALID_TIME
    private var lastTimelineUs = INVALID_TIME
    private var lastSnapshotUs = INVALID_TIME
    private var lastFrameDeltaUs = DEFAULT_FRAME_DELTA_US
    private var released = false

    init {
        try {
            copyProgram.setBufferAttribute(
                "aFramePosition",
                GlUtil.getNormalizedCoordinateBounds(),
                GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
            )
            val identity = GlUtil.create4x4IdentityMatrix()
            copyProgram.setFloatsUniform("uTransformationMatrix", identity)
            copyProgram.setFloatsUniform("uTexTransformationMatrix", identity)
            GLES20.glGenFramebuffers(1, framebuffer, 0)
            check(framebuffer[0] != 0) { "Could not allocate echo history framebuffer" }
        } catch (error: Exception) {
            releasePartialInitialization()
            throw error
        } catch (error: LinkageError) {
            releasePartialInitialization()
            throw error
        }
    }

    fun capture(
        inputTextureId: Int,
        sourceTimestampUs: Long,
        timelineTimestampUs: Long,
        width: Int,
        height: Int,
        echoSpacingUs: Long,
        echoCount: Int,
    ): CineRokEchoFrameSelection {
        check(!released) { "Echo frame history has been released" }
        val count = echoCount.coerceIn(0, textures.size - 1)
        if (inputTextureId == 0 || sourceTimestampUs < 0L ||
            timelineTimestampUs < 0L || width < 2 || height < 2
        ) {
            clearHistory()
            return resetSelection(inputTextureId)
        }
        resetSelection(inputTextureId)
        ensureTextures(width, height)

        val priorSourceUs = lastSourceUs
        val priorTimelineUs = lastTimelineUs
        if (priorSourceUs >= 0L && priorTimelineUs >= 0L) {
            val sourceDelta = sourceTimestampUs - priorSourceUs
            val timelineDelta = timelineTimestampUs - priorTimelineUs
            if (sourceDelta < 0L || timelineDelta < 0L ||
                sourceDelta > MAXIMUM_FRAME_GAP_US ||
                timelineDelta > MAXIMUM_FRAME_GAP_US
            ) {
                clearHistory()
            } else if (sourceDelta > 0L && timelineDelta > 0L) {
                lastFrameDeltaUs = timelineDelta
                    .coerceIn(MINIMUM_FRAME_DELTA_US, MAXIMUM_FRAME_GAP_US)
            }
        }
        if (sourceTimestampUs > lastSourceUs) lastSourceUs = sourceTimestampUs
        if (timelineTimestampUs > lastTimelineUs) lastTimelineUs = timelineTimestampUs

        val spacingUs = echoSpacingUs.coerceIn(MINIMUM_ECHO_SPACING_US, MAXIMUM_ECHO_SPACING_US)
        val shouldSnapshot = frameCount == 0 || lastSnapshotUs < 0L ||
            timelineTimestampUs - lastSnapshotUs >= spacingUs
        if (shouldSnapshot) {
            copyInputToHistory(inputTextureId, textures[writeIndex])
            slots[writeIndex].timelineUs = timelineTimestampUs
            slots[writeIndex].sourceUs = sourceTimestampUs
            writeIndex = (writeIndex + 1) % textures.size
            frameCount = (frameCount + 1).coerceAtMost(textures.size)
            lastSnapshotUs = timelineTimestampUs
        }

        usedSlots.fill(false)
        val toleranceUs = max(spacingUs / 2L, (lastFrameDeltaUs * 1.5).toLong())
        for (echoIndex in 0 until count) {
            val targetUs = timelineTimestampUs - spacingUs * (echoIndex + 1L)
            if (targetUs < 0L) continue
            var bestIndex = -1
            var bestDistance = Long.MAX_VALUE
            for (slotIndex in textures.indices) {
                val slot = slots[slotIndex]
                if (slot.timelineUs < 0L || slot.timelineUs >= timelineTimestampUs ||
                    slot.sourceUs < 0L || slot.sourceUs >= sourceTimestampUs ||
                    usedSlots[slotIndex]
                ) continue
                val distance = abs(slot.timelineUs - targetUs)
                if (distance < bestDistance) {
                    bestDistance = distance
                    bestIndex = slotIndex
                }
            }
            if (bestIndex >= 0 && bestDistance <= toleranceUs) {
                selectedTextureIds[echoIndex] = textures[bestIndex]
                selectedValid[echoIndex] = true
                usedSlots[bestIndex] = true
            }
        }
        for (slotIndex in slots.indices) {
            if (slots[slotIndex].timelineUs >= 0L) {
                selection.fallbackTextureId = textures[slotIndex]
                return selection
            }
        }
        selection.fallbackTextureId = inputTextureId
        return selection
    }

    /** Clears temporal state without allocating/copying history while bypassed. */
    fun bypass(inputTextureId: Int): CineRokEchoFrameSelection {
        check(!released) { "Echo frame history has been released" }
        clearHistory()
        return resetSelection(inputTextureId)
    }

    fun release() {
        if (released) return
        deleteTextures()
        if (framebuffer[0] != 0) GLES20.glDeleteFramebuffers(1, framebuffer, 0)
        copyProgram.delete()
        clearHistory()
        released = true
    }

    private fun ensureTextures(width: Int, height: Int) {
        if (inputWidth == width && inputHeight == height && textures.all { it != 0 }) return
        deleteTextures()
        clearHistory()
        val scale = min(
            1.0,
            min(
                maximumTextureWidth.coerceAtLeast(2).toDouble() / width,
                maximumTextureHeight.coerceAtLeast(2).toDouble() / height,
            ),
        )
        val nextWidth = (width * scale).roundToInt().coerceAtLeast(2)
        val nextHeight = (height * scale).roundToInt().coerceAtLeast(2)
        val previousActiveTexture = IntArray(1)
        val previousTextureBinding = IntArray(1)
        val previousFramebuffer = IntArray(1)
        GLES20.glGetIntegerv(GLES20.GL_ACTIVE_TEXTURE, previousActiveTexture, 0)
        GLES20.glGetIntegerv(GLES20.GL_TEXTURE_BINDING_2D, previousTextureBinding, 0)
        GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, previousFramebuffer, 0)
        try {
            for (index in textures.indices) {
                val generated = IntArray(1)
                GLES20.glGenTextures(1, generated, 0)
                check(generated[0] != 0) { "Could not allocate echo history texture" }
                textures[index] = generated[0]
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textures[index])
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
                GLES20.glTexImage2D(
                    GLES20.GL_TEXTURE_2D,
                    0,
                    GLES20.GL_RGBA,
                    nextWidth,
                    nextHeight,
                    0,
                    GLES20.GL_RGBA,
                    GLES20.GL_UNSIGNED_BYTE,
                    null,
                )
            }
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, framebuffer[0])
            for (textureId in textures) {
                GLES20.glFramebufferTexture2D(
                    GLES20.GL_FRAMEBUFFER,
                    GLES20.GL_COLOR_ATTACHMENT0,
                    GLES20.GL_TEXTURE_2D,
                    textureId,
                    0,
                )
                val status = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER)
                check(status == GLES20.GL_FRAMEBUFFER_COMPLETE) {
                    "Echo history framebuffer is incomplete: 0x${status.toString(16)}"
                }
            }
        } catch (error: Exception) {
            deleteTextures()
            throw error
        } finally {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, previousFramebuffer[0])
            GLES20.glActiveTexture(previousActiveTexture[0])
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, previousTextureBinding[0])
        }
        inputWidth = width
        inputHeight = height
        historyWidth = nextWidth
        historyHeight = nextHeight
    }

    private fun copyInputToHistory(inputTextureId: Int, targetTextureId: Int) {
        GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, framebufferState, 0)
        GLES20.glGetIntegerv(GLES20.GL_VIEWPORT, viewportState, 0)
        try {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, framebuffer[0])
            GLES20.glFramebufferTexture2D(
                GLES20.GL_FRAMEBUFFER,
                GLES20.GL_COLOR_ATTACHMENT0,
                GLES20.GL_TEXTURE_2D,
                targetTextureId,
                0,
            )
            GLES20.glViewport(0, 0, historyWidth, historyHeight)
            copyProgram.use()
            copyProgram.setSamplerTexIdUniform("uTexSampler", inputTextureId, 0)
            copyProgram.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        } finally {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, framebufferState[0])
            GLES20.glViewport(
                viewportState[0], viewportState[1],
                viewportState[2], viewportState[3],
            )
        }
    }

    private fun resetSelection(inputTextureId: Int): CineRokEchoFrameSelection {
        selectedTextureIds.fill(0)
        selectedValid.fill(false)
        usedSlots.fill(false)
        selection.fallbackTextureId = inputTextureId
        return selection
    }

    private fun releasePartialInitialization() {
        if (framebuffer[0] != 0) {
            GLES20.glDeleteFramebuffers(1, framebuffer, 0)
            framebuffer[0] = 0
        }
        runCatching { copyProgram.delete() }
    }

    private fun clearHistory() {
        slots.forEach { it.timelineUs = INVALID_TIME; it.sourceUs = INVALID_TIME }
        writeIndex = 0
        frameCount = 0
        lastSourceUs = INVALID_TIME
        lastTimelineUs = INVALID_TIME
        lastSnapshotUs = INVALID_TIME
        lastFrameDeltaUs = DEFAULT_FRAME_DELTA_US
    }

    private fun deleteTextures() {
        val allocated = textures.filter { it != 0 }.toIntArray()
        if (allocated.isNotEmpty()) GLES20.glDeleteTextures(allocated.size, allocated, 0)
        textures.fill(0)
        inputWidth = 0
        inputHeight = 0
        historyWidth = 0
        historyHeight = 0
    }

    private companion object {
        const val MAX_ECHOES = 5
        const val MAX_TEXTURE_SIZE = 960
        const val INVALID_TIME = -1L
        const val MINIMUM_FRAME_DELTA_US = 1_000L
        const val DEFAULT_FRAME_DELTA_US = 33_333L
        const val MINIMUM_ECHO_SPACING_US = 20_000L
        const val MAXIMUM_ECHO_SPACING_US = 2_500_000L
        const val MAXIMUM_FRAME_GAP_US = 1_000_000L

        fun createCopyProgram(context: Context): GlProgram = try {
            GlProgram(
                context,
                R.raw.cinerok_vertex_shader_es2,
                R.raw.cinerok_passthrough_es2,
            )
        } catch (error: IOException) {
            throw IllegalStateException("Could not create echo history copy shader", error)
        } catch (error: GlUtil.GlException) {
            throw IllegalStateException("Could not link echo history copy shader", error)
        }
    }
}
