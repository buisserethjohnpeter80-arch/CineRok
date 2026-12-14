package com.cinerok.cinerok

import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.effect.Presentation
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.concurrent.atomic.AtomicReference

@OptIn(UnstableApi::class)
internal class CineRokEffectPreviewFactory(
    private val activity: MainActivity,
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CineRokEffectPreviewPlatformView(
            context,
            messenger,
            activity,
            viewId,
            args as? Map<*, *> ?: emptyMap<Any, Any>(),
        )
}

@OptIn(UnstableApi::class)
private class CineRokEffectPreviewPlatformView(
    context: Context,
    messenger: BinaryMessenger,
    private val activity: MainActivity,
    viewId: Int,
    creationArgs: Map<*, *>,
) : PlatformView, MethodChannel.MethodCallHandler {
    private val player = ExoPlayer.Builder(context).build()
    private val playerView = PlayerView(context).apply {
        useController = false
        resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        setShutterBackgroundColor(Color.BLACK)
        setBackgroundColor(Color.BLACK)
        this.player = this@CineRokEffectPreviewPlatformView.player
    }
    private val channel = MethodChannel(messenger, "cinerok/effect_preview/$viewId")
    private val effectUpdateHandler = Handler(Looper.getMainLooper())
    private var pendingEffectUpdate: Runnable? = null
    private var clipPath: String? = null
    private var clipType: String? = null
    private val sourceInUs = AtomicReference(0L)
    private val clipSpeed = AtomicReference(1.0)
    private var effectsJson: List<*> = emptyList<Any>()
    private var frameWidth = 1920
    private var frameHeight = 1080
    private var sourceFrameSizeReady = false
    private var previewResolutionDivisor = 1
    private var outputFrameRate = 30.0
    private var motionBoundsEndUs = Long.MAX_VALUE
    private val effectParameterStates = mutableMapOf<String, AtomicReference<Map<*, *>>>()
    private var appliedEffectGraphSignature: String? = null
    private var isActive = true
    private var hasSynced = false
    private var hasRenderedFirstFrame = false
    private var previewError: String? = null
    private var previewWarning: String? = null
    private var lastSyncArgs: Map<*, *> = emptyMap<Any, Any>()
    private val videoSizeListener = object : Player.Listener {
        override fun onRenderedFirstFrame() {
            hasRenderedFirstFrame = true
            previewError = null
            channel.invokeMethod("firstFrameRendered", null)
        }

        override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
            val causes = generateSequence(error as Throwable?) { it.cause }
                .mapNotNull { cause -> cause.message?.takeIf(String::isNotBlank) }
                .toList()
            Log.e(TAG, "Native effect preview playback failed: ${causes.joinToString(" <- ")}", error)
            // The renderer wrapper mostly reports codec/format metadata. Show
            // the deepest cause during preview failures so shader/GL errors
            // are diagnosable instead of being mistaken for unsupported media.
            previewError = causes.lastOrNull()
                ?: error.localizedMessage
                ?: "Could not render this video preview."
            channel.invokeMethod(
                "previewError",
                previewError,
            )
        }

        override fun onVideoSizeChanged(videoSize: androidx.media3.common.VideoSize) {
            // VideoSize can report the output size of the current Presentation
            // effect. Capture the source size once, before lowering preview
            // resolution, so switching between 1/2..1/16 never compounds a
            // previously reduced frame size.
            if (sourceFrameSizeReady || videoSize.width <= 0 || videoSize.height <= 0) return
            frameWidth = videoSize.width
            frameHeight = videoSize.height
            sourceFrameSizeReady = true
            applyEffects()
        }
    }

    init {
        player.addListener(videoSizeListener)
        channel.setMethodCallHandler(this)
        configureClip(creationArgs)
    }

    override fun getView(): View = playerView

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPreviewState" -> result.success(
                mapOf(
                    "ready" to hasRenderedFirstFrame,
                    "error" to previewError,
                    "warning" to previewWarning,
                ),
            )
            "sync" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                result.success(sync(args))
            }
            "updateEffects" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                val previousStructure = CineRokEffectFactory.structureSignature(effectsJson)
                effectsJson = args["effects"] as? List<*> ?: emptyList<Any>()
                if (previousStructure != CineRokEffectFactory.structureSignature(effectsJson)) {
                    previewWarning = null
                    channel.invokeMethod("effectRenderWarning", null)
                }
                if (desiredEffectGraphSignature() == appliedEffectGraphSignature) {
                    CineRokEffectFactory.updateRuntimeParameters(
                        effectsJson,
                        effectParameterStates,
                    )
                } else {
                    scheduleApplyEffects()
                }
                result.success(null)
            }
            "updatePreviewResolution" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                previewResolutionDivisor = (args["divisor"] as? Number)
                    ?.toInt()?.coerceIn(1, 16) ?: 1
                scheduleApplyEffects()
                result.success(null)
            }
            "refreshLayout" -> {
                playerView.post {
                    playerView.requestLayout()
                    playerView.invalidate()
                }
                result.success(null)
            }
            "setActive" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                isActive = args["active"] as? Boolean ?: true
                if (isActive) sync(lastSyncArgs) else player.playWhenReady = false
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun configureClip(args: Map<*, *>) {
        clipPath = args["path"] as? String
        clipType = args["type"] as? String
        sourceInUs.set((args["sourceInUs"] as? Number)?.toLong()?.coerceAtLeast(0L) ?: 0L)
        clipSpeed.set(((args["speed"] as? Number)?.toDouble() ?: 1.0).coerceIn(0.25, 4.0))
        isActive = args["isActive"] as? Boolean ?: true
        effectsJson = args["effects"] as? List<*> ?: emptyList<Any>()
        previewResolutionDivisor = (args["previewResolutionDivisor"] as? Number)
            ?.toInt()?.coerceIn(1, 16) ?: 1
        outputFrameRate = (args["outputFrameRate"] as? Number)?.toDouble()
            ?.takeIf(Double::isFinite)?.coerceIn(1.0, 240.0) ?: 30.0
        motionBoundsEndUs = (args["durationUs"] as? Number)?.toLong()
            ?.takeIf { it > 0L } ?: Long.MAX_VALUE
        val path = clipPath ?: return
        applyEffects()
        val uri = if (path.startsWith("content://")) Uri.parse(path) else Uri.fromFile(File(path))
        val mediaItem = MediaItem.Builder().setUri(uri).apply {
            if (clipType == "image") setImageDurationMs(86_400_000L)
        }.build()
        player.setMediaItem(mediaItem)
        player.prepare()
        sync(args)
    }

    private fun applyEffects() {
        val effects = mutableListOf<androidx.media3.common.Effect>()
        var outputWidth = frameWidth
        var outputHeight = frameHeight
        // Wait for the unscaled source dimensions before building the preview
        // quality passes. Otherwise the first low-quality frame could be
        // mistaken for the source size and every later setting would collapse
        // to that same tiny output.
        val appliedDivisor = if (sourceFrameSizeReady) previewResolutionDivisor else 1
        if (appliedDivisor > 1) {
            val scale = 1f / appliedDivisor
            outputWidth = (frameWidth * scale).toInt().coerceAtLeast(2)
            outputHeight = (frameHeight * scale).toInt().coerceAtLeast(2)
            effects.add(
                Presentation.createForWidthAndHeight(
                    outputWidth,
                    outputHeight,
                    Presentation.LAYOUT_SCALE_TO_FIT,
                ),
            )
        }
        effects.addAll(
            CineRokEffectFactory.create(
                effectStack = effectsJson,
                evaluateMotion = { effectData, timeUs, output ->
                    activity.evaluateRgbMotionForEffect(effectData, timeUs, output)
                },
                evaluateGlitchAnimation = { effectData, timeUs, output ->
                    activity.evaluateGlitchAnimationForEffect(effectData, timeUs, output)
                },
                evaluateCameraShake = { effectData, timeUs, width, height, controls, output ->
                    activity.evaluateCameraShakeForEffect(
                        effectData, timeUs, width, height, controls, output,
                    )
                },
                evaluateCameraShakeMotionBlur =
                    activity::evaluateCameraShakeMotionBlurForEffect,
                runtimeParameters = effectParameterStates,
                effectTimeOffsetUs = { sourceInUs.get() },
                effectTimeScale = { 1.0 / clipSpeed.get() },
                outputFrameRate = outputFrameRate,
                motionBoundsStartUs = 0L,
                motionBoundsEndUs = motionBoundsEndUs,
                strictRgbRendering = true,
                strictStreakRendering = false,
                // A preview shader failure must not kill the Media3 player.
                // FX003 keeps a passthrough fallback so the source video can
                // continue playing while the renderer reports the GL failure.
                strictGlitchRendering = false,
                strictLensRendering = false,
                strictMotionBlurRendering = false,
                onLensRenderWarning = { warning ->
                    playerView.post {
                        previewWarning = warning
                        channel.invokeMethod("effectRenderWarning", warning)
                    }
                },
                onLensRenderRecovered = {
                    playerView.post {
                        previewWarning = null
                        channel.invokeMethod("effectRenderWarning", null)
                    }
                },
                onLightRenderWarning = { warning ->
                    playerView.post {
                        previewWarning = warning
                        channel.invokeMethod("effectRenderWarning", warning)
                    }
                },
                onLightRenderRecovered = {
                    playerView.post {
                        previewWarning = null
                        channel.invokeMethod("effectRenderWarning", null)
                    }
                },
                onMotionBlurRenderWarning = { warning ->
                    playerView.post {
                        previewWarning = warning
                        channel.invokeMethod("effectRenderWarning", warning)
                    }
                },
                onMotionBlurRenderRecovered = {
                    playerView.post {
                        previewWarning = null
                        channel.invokeMethod("effectRenderWarning", null)
                    }
                },
            ),
        )
        // Keep the platform view's output dimensions unchanged. Lower the
        // frame before effects, then scale the processed frame back up so the
        // preview canvas stays the same size at every quality setting.
        if (appliedDivisor > 1) {
            effects.add(
                Presentation.createForWidthAndHeight(
                    frameWidth,
                    frameHeight,
                    Presentation.LAYOUT_SCALE_TO_FIT,
                ),
            )
        }
        val shouldResume = player.playWhenReady && isActive
        player.setVideoEffects(effects)
        appliedEffectGraphSignature = desiredEffectGraphSignature(outputWidth, outputHeight)
        if (shouldResume) player.playWhenReady = true
    }

    private fun desiredEffectGraphSignature(
        outputWidth: Int = if (sourceFrameSizeReady) {
            (frameWidth / previewResolutionDivisor).coerceAtLeast(2)
        } else frameWidth,
        outputHeight: Int = if (sourceFrameSizeReady) {
            (frameHeight / previewResolutionDivisor).coerceAtLeast(2)
        } else frameHeight,
    ): String = "${CineRokEffectFactory.structureSignature(effectsJson)}:$outputWidth:$outputHeight"

    private fun scheduleApplyEffects() {
        pendingEffectUpdate?.let(effectUpdateHandler::removeCallbacks)
        val update = Runnable {
            pendingEffectUpdate = null
            applyEffects()
        }
        pendingEffectUpdate = update
        effectUpdateHandler.postDelayed(update, EFFECT_UPDATE_DEBOUNCE_MS)
    }

    private fun sync(args: Map<*, *>): Long? {
        val forceSeek = args["forceSeek"] as? Boolean ?: false
        val nextSourceIn = (args["sourceInUs"] as? Number)?.toLong()?.coerceAtLeast(0L)
        if (nextSourceIn != null) sourceInUs.set(nextSourceIn)
        lastSyncArgs = args.filterKeys { it != "forceSeek" }
        val targetUs = (args["sourcePositionUs"] as? Number)?.toLong()?.coerceAtLeast(0L)
            ?: return null
        val targetMs = targetUs / 1000L
        val isPlaying = args["isPlaying"] as? Boolean ?: false
        val speed = ((args["speed"] as? Number)?.toFloat() ?: 1f).coerceIn(0.25f, 4f)
        clipSpeed.set(speed.toDouble())
        player.volume = ((args["volume"] as? Number)?.toFloat() ?: 1f)
            .coerceIn(0f, 1f)
        player.playbackParameters = androidx.media3.common.PlaybackParameters(speed)
        // Do not chase the Flutter playhead with repeated seeks during playback.
        // Effect rendering can make the decoder trail briefly; seeking every
        // sync in that case repeatedly resets the frame processor and stalls.
        val shouldSeek = !isPlaying || !hasSynced || forceSeek
        if (shouldSeek) {
            player.seekTo(targetMs)
        }
        hasSynced = true
        player.playWhenReady = isActive && isPlaying
        return if (shouldSeek) targetUs else player.currentPosition * 1000L
    }

    override fun dispose() {
        pendingEffectUpdate?.let(effectUpdateHandler::removeCallbacks)
        pendingEffectUpdate = null
        channel.setMethodCallHandler(null)
        player.removeListener(videoSizeListener)
        playerView.player = null
        player.release()
    }

    private companion object {
        const val TAG = "CineRokEffectPreview"
        const val EFFECT_UPDATE_DEBOUNCE_MS = 50L
    }
}
