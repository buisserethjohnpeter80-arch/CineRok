package com.cinerok.cinerok

import android.content.Context
import android.graphics.Color
import android.net.Uri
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
    private var clipPath: String? = null
    private var clipType: String? = null
    private var effectsJson: List<*> = emptyList<Any>()
    private var frameWidth = 1920
    private var frameHeight = 1080
    private var sourceFrameSizeReady = false
    private var previewResolutionDivisor = 1
    private var isActive = true
    private var lastSyncArgs: Map<*, *> = emptyMap<Any, Any>()
    private val videoSizeListener = object : Player.Listener {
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
            "sync" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                result.success(sync(args))
            }
            "updateEffects" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                effectsJson = args["effects"] as? List<*> ?: emptyList<Any>()
                applyEffects()
                result.success(null)
            }
            "updatePreviewResolution" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                previewResolutionDivisor = (args["divisor"] as? Number)
                    ?.toInt()?.coerceIn(1, 16) ?: 1
                applyEffects()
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
        isActive = args["isActive"] as? Boolean ?: true
        effectsJson = args["effects"] as? List<*> ?: emptyList<Any>()
        previewResolutionDivisor = (args["previewResolutionDivisor"] as? Number)
            ?.toInt()?.coerceIn(1, 16) ?: 1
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
                effectsJson,
                outputWidth,
                outputHeight,
            ) { mode, time, intensity, speed, direction, seed ->
                activity.evaluateRGBMotionNative(
                    mode,
                    time,
                    intensity,
                    speed,
                    direction,
                    seed,
                )
            },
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
        player.setVideoEffects(effects)
    }

    private fun sync(args: Map<*, *>): Long? {
        lastSyncArgs = args
        val targetUs = (args["sourcePositionUs"] as? Number)?.toLong()?.coerceAtLeast(0L)
            ?: return null
        val targetMs = targetUs / 1000L
        val isPlaying = args["isPlaying"] as? Boolean ?: false
        val speed = ((args["speed"] as? Number)?.toFloat() ?: 1f).coerceIn(0.25f, 4f)
        player.volume = ((args["volume"] as? Number)?.toFloat() ?: 1f)
            .coerceIn(0f, 1f)
        player.playbackParameters = androidx.media3.common.PlaybackParameters(speed)
        val shouldSeek =
            !isPlaying || kotlin.math.abs(player.currentPosition - targetMs) > 120L
        if (shouldSeek) {
            player.seekTo(targetMs)
        }
        player.playWhenReady = isActive && isPlaying
        return if (shouldSeek) targetUs else player.currentPosition * 1000L
    }

    override fun dispose() {
        channel.setMethodCallHandler(null)
        player.removeListener(videoSizeListener)
        playerView.player = null
        player.release()
    }
}
