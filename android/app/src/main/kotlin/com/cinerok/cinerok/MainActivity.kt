package com.cinerok.cinerok

import android.media.MediaMetadataRetriever
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.net.Uri
import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodCall
import java.io.File
import java.io.FileOutputStream
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.concurrent.Executors
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream
import androidx.core.content.FileProvider
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.DefaultGainProvider
import androidx.media3.common.audio.GainProcessor
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.effect.AlphaScale
import androidx.media3.effect.CanvasOverlay
import androidx.media3.effect.Crop
import androidx.media3.effect.GlEffect
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.ScaleAndRotateTransformation
import androidx.media3.effect.RgbFilter
import androidx.media3.effect.TimestampWrapper
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.VideoEncoderSettings
import kotlin.math.roundToInt
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin

class MainActivity : FlutterActivity() {
    private val mediaChannel = "cinerok/media"
    private val thumbnailExecutor = Executors.newSingleThreadExecutor()
    private val exportIoExecutor = Executors.newSingleThreadExecutor()
    private val textRgbMotionOutput = object : ThreadLocal<FloatArray>() {
        override fun initialValue() = FloatArray(3)
    }
    private val textGlitchAnimationOutput = object : ThreadLocal<FloatArray>() {
        override fun initialValue() = FloatArray(13)
    }
    private val textCameraShakeControlsOutput = object : ThreadLocal<FloatArray>() {
        override fun initialValue() = FloatArray(31)
    }
    private val textCameraShakeFrameOutput = object : ThreadLocal<FloatArray>() {
        override fun initialValue() = FloatArray(21)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "cinerok/effect_preview",
            CineRokEffectPreviewFactory(this, flutterEngine.dartExecutor.binaryMessenger),
        )
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cinerok/project_transfer",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "shareProjectBundle" -> shareProjectBundle(call, result)
                "importProjectBundle" -> importProjectBundle(call, result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaChannel)
            .setMethodCallHandler { call, result ->
                if (call.method != "videoThumbnail") {
                    if (call.method == "exportTimeline") {
                        exportTimeline(call, result)
                        return@setMethodCallHandler
                    }
                    if (call.method == "saveExportToGallery") {
                        saveExportToGallery(call, result)
                        return@setMethodCallHandler
                    }
                    if (call.method == "shareExport") {
                        shareExport(call, result)
                        return@setMethodCallHandler
                    }
                    if (call.method == "processImageEffect") {
                        processImageEffect(call, result)
                        return@setMethodCallHandler
                    }
                    if (call.method == "evaluateRgbMotion") {
                        evaluateRgbMotion(call, result)
                        return@setMethodCallHandler
                    }
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                generateVideoThumbnail(call, result)
            }
    }

    private fun generateVideoThumbnail(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val sourcePath = call.argument<String>("sourcePath")
        val positionMs = call.argument<Int>("positionMs")
        val outputPath = call.argument<String>("outputPath")
        if (sourcePath == null || positionMs == null || outputPath == null) {
            result.error("invalid_arguments", "Missing video thumbnail arguments", null)
            return
        }
        val maxWidth = (call.argument<Int>("maxWidth") ?: 640).coerceIn(64, 2048)
        val maxHeight = (call.argument<Int>("maxHeight") ?: 640).coerceIn(64, 2048)

        thumbnailExecutor.execute {
            val retriever = MediaMetadataRetriever()
            var bitmap: Bitmap? = null
            try {
                retriever.setDataSource(sourcePath)
                bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                    retriever.getScaledFrameAtTime(
                        positionMs.toLong() * 1000,
                        MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                        maxWidth,
                        maxHeight,
                    )
                } else {
                    retriever.getFrameAtTime(
                        positionMs.toLong() * 1000,
                        MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    )
                }
                val frame = bitmap
                    ?: throw IllegalStateException("Could not decode this video frame")
                val file = File(outputPath)
                file.parentFile?.mkdirs()
                val saved = FileOutputStream(file).use { output ->
                    frame.compress(Bitmap.CompressFormat.JPEG, 80, output)
                }
                if (!saved) throw IllegalStateException("Could not save the video frame")
                runOnUiThread { result.success(file.absolutePath) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("thumbnail_failed", error.message, null)
                }
            } finally {
                bitmap?.recycle()
                retriever.release()
            }
        }
    }

    override fun onDestroy() {
        thumbnailExecutor.shutdownNow()
        exportIoExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun shareProjectBundle(call: MethodCall, result: MethodChannel.Result) {
        val manifest = call.argument<String>("manifestJson")
        val fileName = call.argument<String>("fileName") ?: "CineRok.cinerok"
        val mediaFiles = call.argument<List<Map<String, String>>>("mediaFiles").orEmpty()
        if (manifest == null) {
            result.error("invalid_project", "Project data is missing", null)
            return
        }
        try {
            val directory = File(cacheDir, "shared_projects").apply { mkdirs() }
            val output = File(directory, fileName)
            ZipOutputStream(FileOutputStream(output)).use { zip ->
                zip.putNextEntry(ZipEntry("manifest.json"))
                zip.write(manifest.toByteArray(Charsets.UTF_8))
                zip.closeEntry()
                for (media in mediaFiles) {
                    val entryName = media["bundlePath"] ?: continue
                    val sourcePath = media["path"] ?: continue
                    if (!entryName.startsWith("media/") || entryName.contains("..")) {
                        throw IllegalArgumentException("Invalid media entry name")
                    }
                    val source = File(sourcePath)
                    if (!source.isFile) throw IllegalStateException("Missing media: ${source.name}")
                    zip.putNextEntry(ZipEntry(entryName))
                    source.inputStream().use { it.copyTo(zip) }
                    zip.closeEntry()
                }
            }
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                output,
            )
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "application/x-cinerok-project"
                putExtra(Intent.EXTRA_STREAM, contentUri)
                putExtra(Intent.EXTRA_SUBJECT, fileName)
                clipData = android.content.ClipData.newUri(contentResolver, fileName, contentUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(sendIntent, "Share CineRok Project"))
            result.success(null)
        } catch (error: Exception) {
            result.error("share_project_failed", error.message, null)
        }
    }

    private fun importProjectBundle(call: MethodCall, result: MethodChannel.Result) {
        val sourcePath = call.argument<String>("path")
        if (sourcePath == null) {
            result.error("invalid_arguments", "Project file path is missing", null)
            return
        }
        val extractionDirectory = File(cacheDir, "project_imports/${UUID.randomUUID()}")
        try {
            val archive = File(sourcePath)
            if (!archive.isFile || archive.length() > 8L * 1024 * 1024 * 1024) {
                throw IllegalArgumentException("Project file is missing or too large")
            }
            extractionDirectory.mkdirs()
            var manifest: String? = null
            val mediaPaths = mutableMapOf<String, String>()
            var extractedBytes = 0L
            ZipFile(archive).use { zip ->
                val entries = zip.entries()
                while (entries.hasMoreElements()) {
                    val entry = entries.nextElement()
                    if (entry.isDirectory) continue
                    val name = entry.name
                    if (name.startsWith("/") || name.contains('\\') ||
                        name.split('/').any { it == ".." || it.isEmpty() }) {
                        throw IllegalArgumentException("Project contains an unsafe file path")
                    }
                    if (name == "manifest.json") {
                        if ((entry.size.takeIf { it >= 0 } ?: 0) > 10L * 1024 * 1024) {
                            throw IllegalArgumentException("Project manifest is too large")
                        }
                        val bytes = zip.getInputStream(entry).use { input ->
                            val output = ByteArrayOutputStream()
                            val buffer = ByteArray(8192)
                            while (true) {
                                val count = input.read(buffer)
                                if (count < 0) break
                                if (output.size() + count > 10 * 1024 * 1024) {
                                    throw IllegalArgumentException("Project manifest is too large")
                                }
                                output.write(buffer, 0, count)
                            }
                            output.toByteArray()
                        }
                        manifest = bytes.toString(Charsets.UTF_8)
                    } else if (name.startsWith("media/")) {
                        val destination = File(extractionDirectory, name)
                        val root = extractionDirectory.canonicalPath + File.separator
                        if (!destination.canonicalPath.startsWith(root)) {
                            throw IllegalArgumentException("Project media path is unsafe")
                        }
                        destination.parentFile?.mkdirs()
                        zip.getInputStream(entry).use { input ->
                            FileOutputStream(destination).use { output ->
                                val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                                while (true) {
                                    val count = input.read(buffer)
                                    if (count < 0) break
                                    extractedBytes += count
                                    if (extractedBytes > 8L * 1024 * 1024 * 1024) {
                                        throw IllegalArgumentException("Project media is too large")
                                    }
                                    output.write(buffer, 0, count)
                                }
                            }
                        }
                        mediaPaths[name] = destination.absolutePath
                    }
                }
            }
            val projectManifest = manifest
                ?: throw IllegalArgumentException("Project manifest is missing")
            result.success(
                mapOf(
                    "manifestJson" to projectManifest,
                    "mediaFiles" to mediaPaths,
                    "extractionDirectory" to extractionDirectory.absolutePath,
                ),
            )
        } catch (error: Exception) {
            extractionDirectory.deleteRecursively()
            result.error("import_project_failed", error.message, null)
        }
    }

    @OptIn(UnstableApi::class)
    private fun exportTimeline(call: MethodCall, result: MethodChannel.Result) {
        val clips = call.argument<List<Map<String, Any?>>>("clips").orEmpty()
        val timelineEffects = call.argument<List<Map<String, Any?>>>("timelineEffects")
            .orEmpty()
        val trackTypes = call.argument<Map<String, String>>("trackTypes").orEmpty()
        val outputWidth = call.argument<Int>("outputWidth") ?: 1920
        val outputHeight = call.argument<Int>("outputHeight") ?: 1080
        val frameRate = call.argument<Int>("frameRate") ?: 30
        val videoBitrate = call.argument<Int>("videoBitrate") ?: 9_000_000
        if (outputWidth !in 2..4096 || outputHeight !in 2..4096 ||
            outputWidth % 2 != 0 || outputHeight % 2 != 0 ||
            frameRate !in setOf(24, 30, 60) || videoBitrate !in 1_000_000..60_000_000
        ) {
            result.error("invalid_export_profile", "Unsupported export settings", null)
            return
        }
        if (clips.none { it["type"] == "video" || it["type"] == "image" }) {
            result.error("empty_timeline", "Add a video or photo before exporting", null)
            return
        }
        try {
            val sequences = mutableListOf<EditedMediaItemSequence>()
            val textClips = clips.filter { clip ->
                val textTrackId = clip["trackId"] as? String
                clip["type"] == "text" &&
                    textTrackId != null && trackTypes[textTrackId] == "text" &&
                    !((clip["textContent"] as? String).isNullOrBlank())
            }
            if (textClips.any { clip ->
                    (clip["effects"] as? List<*>)
                        .orEmpty()
                        .filterIsInstance<Map<*, *>>()
                        .any { it["effectId"] == "FX004" && it["enabled"] != false }
                }) {
                result.error(
                    "unsupported_effect_layer",
                    "Motion Blur currently supports video and image clips. Text layers are not supported.",
                    null,
                )
                return
            }
            val grouped = clips.groupBy { it["trackId"] as String }
            for ((trackId, trackClips) in grouped) {
                val trackType = trackTypes[trackId]
                val isVisualTrack = trackType == "video"
                val isAudioTrack = trackType == "audio"
                if (!isVisualTrack && !isAudioTrack) continue
                val selected = trackClips.filter { item ->
                    if (isVisualTrack) item["type"] == "video" || item["type"] == "image"
                    else item["type"] == "audio"
                }.sortedBy { (it["timelineStartUs"] as Number).toLong() }
                if (selected.isEmpty()) continue
                val enabledTracks = if (isVisualTrack) {
                    setOf(C.TRACK_TYPE_VIDEO, C.TRACK_TYPE_AUDIO)
                } else {
                    setOf(C.TRACK_TYPE_AUDIO)
                }
                val sequenceBuilder = EditedMediaItemSequence.Builder(enabledTracks)
                var cursorUs = 0L
                for (clip in selected) {
                    val startUs = (clip["timelineStartUs"] as Number).toLong()
                    val sourceInUs = (clip["sourceInUs"] as Number).toLong()
                    val sourceOutUs = (clip["sourceOutUs"] as Number).toLong()
                    val speed = ((clip["speed"] as? Number)?.toFloat() ?: 1f)
                        .coerceIn(0.25f, 4f)
                    val durationUs = ((sourceOutUs - sourceInUs) / speed).toLong()
                    if (startUs > cursorUs) sequenceBuilder.addGap(startUs - cursorUs)
                    val path = clip["path"] as String
                    val type = clip["type"] as String
                    val mediaItem = if (type == "image") {
                        MediaItem.Builder()
                            .setUri(Uri.fromFile(File(path)))
                            .setImageDurationMs((sourceOutUs - sourceInUs) / 1000)
                            .build()
                    } else {
                        MediaItem.Builder()
                            .setUri(Uri.fromFile(File(path)))
                            .setClippingConfiguration(
                                MediaItem.ClippingConfiguration.Builder()
                                    .setStartPositionUs(sourceInUs)
                                    .setEndPositionUs(sourceOutUs)
                                    .build(),
                            )
                            .build()
                    }
                    val preset = clip["effect"] as? String ?: "none"
                    val effects = mutableListOf<androidx.media3.common.Effect>()
                    val cropScale = ((clip["cropScale"] as? Number)?.toFloat() ?: 1f)
                        .coerceIn(1f, 3f)
                    if (cropScale > 1f) {
                        val edge = 1f / cropScale
                        effects.add(Crop(-edge, edge, -edge, edge))
                    }
                    val rotation = (clip["rotationDegrees"] as? Number)?.toFloat() ?: 0f
                    if (rotation % 360f != 0f) {
                        effects.add(
                            ScaleAndRotateTransformation.Builder()
                                .setRotationDegrees(rotation)
                                .build(),
                        )
                    }
                    val opacity = ((clip["opacity"] as? Number)?.toFloat() ?: 1f)
                        .coerceIn(0f, 1f)
                    if (opacity < 1f) effects.add(AlphaScale(opacity))
                    if (clip["animationIn"] is Map<*, *> ||
                        clip["animationOut"] is Map<*, *> ||
                        clip["animationLoop"] is Map<*, *>) {
                        effects.add(
                            CineRokClipAnimationEffect(
                                clipData = clip,
                                clipDurationUs = durationUs,
                            ),
                        )
                    }
                    val effectStack = clip["effects"] as? List<*> ?: emptyList<Any>()
                    effects.addAll(
                        CineRokEffectFactory.create(
                            effectStack = effectStack,
                            evaluateMotion = { effectData, timeUs, output ->
                                evaluateRgbMotionForEffect(effectData, timeUs, output)
                            },
                            evaluateGlitchAnimation = { effectData, timeUs, output ->
                                evaluateGlitchAnimationForEffect(effectData, timeUs, output)
                            },
                            evaluateCameraShake = { effectData, timeUs, width, height, controls, output ->
                                evaluateCameraShakeForEffect(
                                    effectData, timeUs, width, height, controls, output,
                                )
                            },
                            evaluateCameraShakeMotionBlur =
                                this::evaluateCameraShakeMotionBlurForEffect,
                            outputFrameRate = frameRate.toDouble(),
                            motionBoundsStartUs = 0L,
                            motionBoundsEndUs = durationUs,
                            strictRgbRendering = true,
                            strictStreakRendering = true,
                            strictLensRendering = true,
                            strictCameraShakeRendering = true,
                            strictMotionBlurRendering = true,
                        ),
                    )
                    if (isVisualTrack) {
                        val clipEndUs = startUs + durationUs
                        val overlappingEffects = timelineEffects
                            .filter { effectClip ->
                                val fxStartUs = (effectClip["timelineStartUs"] as? Number)
                                    ?.toLong() ?: return@filter false
                                val fxEndUs = (effectClip["timelineEndUs"] as? Number)
                                    ?.toLong() ?: return@filter false
                                fxStartUs < clipEndUs && fxEndUs > startUs
                            }
                            .sortedWith(
                                compareBy<Map<String, Any?>> { it["trackOrder"] as? Int ?: 0 }
                                    .thenBy { (it["timelineStartUs"] as? Number)?.toLong() ?: 0L },
                            )
                        for (effectClip in overlappingEffects) {
                            val effectStartUs = (effectClip["timelineStartUs"] as Number)
                                .toLong()
                            val effectEndUs = (effectClip["timelineEndUs"] as Number)
                                .toLong()
                            val localStartUs = (maxOf(startUs, effectStartUs) - startUs)
                                .coerceIn(0L, durationUs)
                            val localEndUs = (minOf(clipEndUs, effectEndUs) - startUs)
                                .coerceIn(0L, durationUs)
                            val effectLocalStartUs =
                                (maxOf(startUs, effectStartUs) - effectStartUs)
                                    .coerceAtLeast(0L)
                            if (localEndUs <= localStartUs) continue
                            val stack = effectClip["effects"] as? List<*> ?: emptyList<Any>()
                            for (effect in CineRokEffectFactory.create(
                                effectStack = stack,
                                evaluateMotion = { effectData, timeUs, output ->
                                    evaluateRgbMotionForEffect(effectData, timeUs, output)
                                },
                                evaluateGlitchAnimation = { effectData, timeUs, output ->
                                    evaluateGlitchAnimationForEffect(effectData, timeUs, output)
                                },
                                evaluateCameraShake = { effectData, timeUs, width, height, controls, output ->
                                    evaluateCameraShakeForEffect(
                                        effectData, timeUs, width, height, controls, output,
                                    )
                                },
                                evaluateCameraShakeMotionBlur =
                                    this::evaluateCameraShakeMotionBlurForEffect,
                                effectTimeOffsetUs = { localStartUs },
                                effectTimeBaseUs = { effectLocalStartUs },
                                outputFrameRate = frameRate.toDouble(),
                                motionBoundsStartUs = effectLocalStartUs,
                                motionBoundsEndUs = effectLocalStartUs +
                                    (localEndUs - localStartUs),
                                strictRgbRendering = true,
                                strictStreakRendering = true,
                                strictLensRendering = true,
                                strictCameraShakeRendering = true,
                                strictMotionBlurRendering = true,
                            )) {
                                val glEffect = effect as? GlEffect ?: continue
                                effects.add(
                                    TimestampWrapper(glEffect, localStartUs, localEndUs),
                                )
                            }
                        }
                    }
                    when (preset) {
                        "noir" -> effects.add(RgbFilter.createGrayscaleFilter())
                        "negative" -> effects.add(RgbFilter.createInvertedFilter())
                    }
                    if (!isAudioTrack) {
                        effects.add(
                            Presentation.createForWidthAndHeight(
                                outputWidth,
                                outputHeight,
                                Presentation.LAYOUT_SCALE_TO_FIT,
                            ),
                        )
                    }
                    val textDrawings = textClips.mapNotNull { textClip ->
                        val textStartUs = (textClip["timelineStartUs"] as? Number)
                            ?.toLong() ?: return@mapNotNull null
                        val textSourceInUs = (textClip["sourceInUs"] as? Number)
                            ?.toLong() ?: 0L
                        val textSourceOutUs = (textClip["sourceOutUs"] as? Number)
                            ?.toLong() ?: return@mapNotNull null
                        val textSpeed = ((textClip["speed"] as? Number)?.toFloat() ?: 1f)
                            .coerceIn(0.25f, 4f)
                        val textEndUs = textStartUs +
                            ((textSourceOutUs - textSourceInUs) / textSpeed).toLong()
                        val localStartUs = maxOf(0L, textStartUs - startUs)
                        val localEndUs = minOf(durationUs, textEndUs - startUs)
                        if (localEndUs <= localStartUs) return@mapNotNull null
                        val content = textClip["textContent"] as? String
                            ?: return@mapNotNull null
                        mapOf(
                            "text" to content,
                            "startUs" to localStartUs,
                            "endUs" to localEndUs,
                            "animationIn" to (textClip["animationIn"] as? Map<*, *>),
                            "animationOut" to (textClip["animationOut"] as? Map<*, *>),
                            "animationLoop" to (textClip["animationLoop"] as? Map<*, *>),
                            "effects" to (textClip["effects"] as? List<*>)
                                .orEmpty().filterIsInstance<Map<*, *>>(),
                            "style" to (textClip["textStyle"] as? Map<*, *>).orEmpty(),
                        )
                    }
                    if (textDrawings.isNotEmpty()) {
                        effects.add(
                            OverlayEffect(
                                listOf(
                                    TimelineTextOverlay(
                                        textClips = textDrawings,
                                        evaluateMotion = this::evaluateRgbMotionForEffect,
                                        motionOutput = textRgbMotionOutput,
                                        evaluateGlitch = this::evaluateGlitchAnimationForEffect,
                                        glitchOutput = textGlitchAnimationOutput,
                                        evaluateCameraShake = this::evaluateCameraShakeForEffect,
                                        cameraShakeControls = textCameraShakeControlsOutput,
                                        cameraShakeOutput = textCameraShakeFrameOutput,
                                    ),
                                ),
                            ),
                        )
                    }
                    val volume = ((clip["volume"] as? Number)?.toFloat() ?: 1f)
                        .coerceIn(0f, 1f)
                    val audioProcessors = if (volume < 1f) {
                        listOf(GainProcessor(DefaultGainProvider.Builder(volume).build()))
                    } else {
                        emptyList()
                    }
                    val builder = EditedMediaItem.Builder(mediaItem)
                        .setRemoveAudio(false)
                        .setRemoveVideo(isAudioTrack)
                    if (speed != 1f) {
                        builder.setSpeed(object : SpeedProvider {
                            override fun getSpeed(timeUs: Long): Float = speed
                            override fun getNextSpeedChangeTimeUs(timeUs: Long): Long = C.TIME_UNSET
                        })
                    }
                    if (!isAudioTrack) builder.setFrameRate(frameRate)
                    if (effects.isNotEmpty() || audioProcessors.isNotEmpty()) {
                        builder.setEffects(Effects(audioProcessors, effects))
                    }
                    sequenceBuilder.addItem(builder.build())
                    cursorUs = startUs + durationUs
                }
                sequences += sequenceBuilder.build()
            }
            if (sequences.isEmpty()) {
                result.error("empty_timeline", "No exportable clips were found", null)
                return
            }
            val outputDirectory = File(filesDir, "exports").apply { mkdirs() }
            val output = File(outputDirectory, "CineRok-${System.currentTimeMillis()}.mp4")
            val composition = Composition.Builder(sequences).build()
            val encoderFactory = DefaultEncoderFactory.Builder(this)
                .setRequestedVideoEncoderSettings(
                    VideoEncoderSettings.Builder().setBitrate(videoBitrate).build(),
                )
                .build()
            val transformer = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setEncoderFactory(encoderFactory)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(
                        composition: Composition,
                        exportResult: ExportResult,
                    ) {
                        result.success(output.absolutePath)
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException,
                    ) {
                        result.error("export_failed", exportException.message, null)
                    }
                })
                .build()
            transformer.start(composition, output.absolutePath)
        } catch (error: Exception) {
            result.error("export_failed", error.message, null)
        }
    }

    private fun saveExportToGallery(call: MethodCall, result: MethodChannel.Result) {
        val sourcePath = call.argument<String>("path")
        if (sourcePath == null) {
            result.error("invalid_arguments", "Missing exported video", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.error("unsupported_android_version", "Gallery saving requires Android 10 or later", null)
            return
        }
        val source = File(sourcePath)
        if (!source.isFile) {
            result.error("export_missing", "The exported video is no longer available", null)
            return
        }

        exportIoExecutor.execute {
            var destination: Uri? = null
            try {
                val values = ContentValues().apply {
                    put(MediaStore.Video.Media.DISPLAY_NAME, source.name)
                    put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                    put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/CineRok")
                    put(MediaStore.Video.Media.IS_PENDING, 1)
                }
                destination = contentResolver.insert(
                    MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
                    values,
                ) ?: throw IllegalStateException("Could not create a gallery item")
                contentResolver.openOutputStream(destination!!, "w")!!.use { output ->
                    source.inputStream().use { input -> input.copyTo(output) }
                }
                val publishedValues = ContentValues().apply {
                    put(MediaStore.Video.Media.IS_PENDING, 0)
                }
                contentResolver.update(destination!!, publishedValues, null, null)
                runOnUiThread { result.success(destination.toString()) }
            } catch (error: Exception) {
                destination?.let { contentResolver.delete(it, null, null) }
                runOnUiThread {
                    result.error("gallery_save_failed", error.message ?: "Could not save the video", null)
                }
            }
        }
    }

    private fun shareExport(call: MethodCall, result: MethodChannel.Result) {
        val value = call.argument<String>("uriOrPath")
        if (value.isNullOrBlank()) {
            result.error("invalid_arguments", "Missing exported video", null)
            return
        }
        try {
            val uri = if (value.startsWith("content://")) {
                Uri.parse(value)
            } else {
                val file = File(value)
                if (!file.isFile) throw IllegalStateException("The exported video is no longer available")
                FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            }
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "video/mp4"
                putExtra(Intent.EXTRA_STREAM, uri)
                clipData = android.content.ClipData.newUri(contentResolver, "CineRok video", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(sendIntent, "Share video"))
            result.success(null)
        } catch (error: Exception) {
            result.error("share_failed", error.message ?: "Could not open the share menu", null)
        }
    }

    private fun processImageEffect(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val sourcePath = call.argument<String>("sourcePath")
        val outputPath = call.argument<String>("outputPath")
        val effectId = call.argument<Int>("effectId")
        val intensity = call.argument<Double>("intensity")?.toFloat() ?: 1f
        if (sourcePath == null || outputPath == null || effectId == null) {
            result.error("invalid_arguments", "Missing image effect arguments", null)
            return
        }
        try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(sourcePath, bounds)
            val sampleSize = maxOf(
                1,
                Integer.highestOneBit(maxOf(bounds.outWidth, bounds.outHeight) / 1600),
            )
            val bitmap = BitmapFactory.decodeFile(
                sourcePath,
                BitmapFactory.Options().apply { inSampleSize = sampleSize },
            )
                ?: throw IllegalArgumentException("Could not decode image")
            val pixels = IntArray(bitmap.width * bitmap.height)
            bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
            val processed = applyEffectNative(pixels, effectId, intensity)
            bitmap.setPixels(processed, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
            val output = File(outputPath)
            output.parentFile?.mkdirs()
            FileOutputStream(output).use { stream ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 88, stream)
            }
            bitmap.recycle()
            result.success(output.absolutePath)
        } catch (error: Exception) {
            result.error("effect_failed", error.message, null)
        }
    }

    private external fun applyEffectNative(
        pixels: IntArray,
        effectId: Int,
        intensity: Float,
    ): IntArray

    private fun evaluateRgbMotion(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val mode = call.argument<Int>("mode")
        val timeSeconds = call.argument<Double>("timeSeconds")
        val intensity = call.argument<Double>("intensity")
        val speed = call.argument<Double>("speed")
        val direction = call.argument<Double>("direction")
        val seed = call.argument<Int>("seed")
        if (mode == null || timeSeconds == null || intensity == null ||
            speed == null || direction == null || seed == null
        ) {
            result.error("invalid_arguments", "Missing RGB Split motion parameters", null)
            return
        }
        val motion = FloatArray(3)
        evaluateRGBMotionNativeInto(
            mode.coerceIn(0, 7), timeSeconds, intensity.toFloat(),
            speed.toFloat(), direction.toFloat(), seed, motion,
        )
        result.success(
            mapOf("x" to motion[0].toDouble(), "y" to motion[1].toDouble(), "radial" to motion[2].toDouble()),
        )
    }

    internal fun evaluateRgbMotionForEffect(
        effectData: Map<*, *>,
        frameTimeUs: Long,
        output: FloatArray,
    ) {
        val parameters = effectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
        fun parameter(name: String, fallback: Float, minimum: Float, maximum: Float): Float {
            val raw = (parameters[name] as? Number)?.toFloat() ?: fallback
            return (if (raw.isFinite()) raw else fallback).coerceIn(minimum, maximum)
        }
        val mode = parameter("mode", 0f, 0f, 7f).toInt()
        val intensity = parameter("intensity", 65f, 0f, 100f) / 100f
        val speed = parameter("speed", 0.5f, 0f, 1f)
        val direction = parameter("direction", 0f, 0f, 360f)
        val seed = parameter("seed", 1f, 0f, 9999f).toInt()
        val timeSeconds = frameTimeUs.coerceAtLeast(0L) / 1_000_000.0
        val algorithmVersion = (effectData["algorithmVersion"] as? Number)?.toInt() ?: 1
        val presetVersion = (effectData["presetVersion"] as? Number)?.toInt() ?: 1
        output.fill(0f)
        if (algorithmVersion < 2) {
            evaluateRGBMotionNativeInto(
                mode, timeSeconds, intensity, speed, direction, seed, output,
            )
            return
        }
        evaluateRGBMotionV2NativeInto(
            mode = mode,
            timeSeconds = timeSeconds,
            intensity = intensity,
            speed = speed,
            directionDegrees = direction,
            seed = seed,
            randomness = parameter("randomness", 50f, 0f, 100f) / 100f,
            burstProbability = parameter("burstProbability", 30f, 0f, 100f) / 100f,
            burstFrequency = parameter("burstFrequency", 8f, 1f, 30f),
            attackSeconds = parameter("attack", 10f, 0f, 100f) / 1000f,
            holdSeconds = parameter("hold", 30f, 0f, 250f) / 1000f,
            recoverySeconds = parameter("recovery", 80f, 1f, 500f) / 1000f,
            shakeHorizontal = parameter("shakeHorizontal", 70f, 0f, 100f) / 100f,
            shakeVertical = parameter("shakeVertical", 60f, 0f, 100f) / 100f,
            pulseMinimum = parameter("pulseMinimum", 20f, 0f, 100f) / 100f,
            pulseFrequency = parameter("pulseFrequency", 1.2f, 0.1f, 8f),
            phaseDegrees = parameter("phase", 0f, 0f, 360f),
            orbitDirection = parameter("orbitDirection", 0f, 0f, 1f),
            presetVersion = presetVersion,
            output = output,
        )
    }

    internal fun evaluateGlitchAnimationForEffect(
        effectData: Map<*, *>,
        frameTimeUs: Long,
        output: FloatArray,
    ) {
        val parameters = effectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
        fun parameter(name: String, fallback: Float, minimum: Float, maximum: Float): Float {
            val raw = (parameters[name] as? Number)?.toFloat() ?: fallback
            return (if (raw.isFinite()) raw else fallback).coerceIn(minimum, maximum)
        }
        output.fill(0f)
        if (output.size == 5) {
            evaluateGlitchAnimationStableV2NativeInto(
                timeSeconds = frameTimeUs.coerceAtLeast(0L) / 1_000_000.0,
                speed = parameter("speed", 0.65f, 0f, 1f),
                seed = parameter("seed", 1f, 0f, 9999f).toInt(),
                animationMode = parameter("animationMode", 1f, 0f, 2f).toInt(),
                frequencyHz = parameter("burstFrequency", 4f, 0.25f, 30f),
                probability = parameter("burstProbability", 45f, 0f, 100f) / 100f,
                attackSeconds = parameter("attack", 15f, 0f, 500f) / 1000f,
                holdSeconds = parameter("hold", 60f, 0f, 500f) / 1000f,
                recoverySeconds = parameter("recovery", 100f, 1f, 1000f) / 1000f,
                randomness = parameter("randomness", 65f, 0f, 100f) / 100f,
                output = output,
            )
            return
        }
        evaluateGlitchAnimationNativeInto(
            timeSeconds = frameTimeUs.coerceAtLeast(0L) / 1_000_000.0,
            speed = parameter("speed", 0.65f, 0f, 1f),
            seed = parameter("seed", 1f, 0f, 9999f).toInt(),
            animationMode = parameter("animationMode", 1f, 0f, 2f).toInt(),
            frequencyHz = parameter("burstFrequency", 4f, 0.25f, 30f),
            probability = parameter("burstProbability", 45f, 0f, 100f) / 100f,
            attackSeconds = parameter("attack", 15f, 0f, 500f) / 1000f,
            holdSeconds = parameter("hold", 60f, 0f, 500f) / 1000f,
            recoverySeconds = parameter("recovery", 100f, 1f, 1000f) / 1000f,
            randomness = parameter("randomness", 65f, 0f, 100f) / 100f,
            algorithmVersion = (effectData["algorithmVersion"] as? Number)?.toInt() ?: 2,
            output = output,
        )
    }

    internal fun evaluateCameraShakeForEffect(
        effectData: Map<*, *>,
        frameTimeUs: Long,
        width: Int,
        height: Int,
        controls: FloatArray,
        output: FloatArray,
    ) {
        if (controls.size < 31 || output.size < 5) return
        fillCameraShakeControls(effectData, controls)
        output.fill(0f)
        evaluateCameraShakeNativeInto(
            frameTimeUs.coerceAtLeast(0L) / 1_000_000.0,
            width.coerceAtLeast(1),
            height.coerceAtLeast(1),
            controls,
            output,
        )
    }

    internal fun evaluateCameraShakeMotionBlurForEffect(
        shakeEffectData: Map<*, *>,
        blurEffectData: Map<*, *>,
        currentMotionTimeUs: Long,
        width: Int,
        height: Int,
        outputFrameRate: Double,
        boundsStartUs: Long,
        boundsEndUs: Long,
        maximumSamples: Int,
        controls: FloatArray,
        output: FloatArray,
    ) {
        if (controls.size < 31 || output.size < 242) return
        fillCameraShakeControls(shakeEffectData, controls)
        val parameters = blurEffectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
        fun parameter(name: String, fallback: Float, minimum: Float, maximum: Float): Float {
            val raw = (parameters[name] as? Number)?.toFloat() ?: fallback
            return (if (raw.isFinite()) raw else fallback).coerceIn(minimum, maximum)
        }
        val blurStrength = parameter("strength", 100f, 0f, 200f)
        val shutterAngle = parameter("shutterAngle", 180f, 0f, 360f)
        val shutterPhase = parameter("shutterPhase", 1f, 0f, 2f).roundToInt()
        val maximumBlurRatio = parameter("maximumBlur", 10f, 0f, 20f) / 100f
        val adaptiveSampling = parameter("adaptiveSampling", 1f, 0f, 1f) >= 0.5f
        val edgeMode = parameter("edgeMode", 0f, 0f, 3f).roundToInt()
        output.fill(0f)
        evaluateCameraShakeMotionBlurNativeInto(
            currentMotionTimeUs.coerceAtLeast(0L),
            width.coerceAtLeast(1),
            height.coerceAtLeast(1),
            outputFrameRate.takeIf { it.isFinite() }?.coerceIn(1.0, 240.0) ?: 30.0,
            shutterAngle,
            blurStrength,
            shutterPhase,
            maximumBlurRatio,
            maximumSamples.coerceIn(1, 33),
            adaptiveSampling,
            edgeMode,
            boundsStartUs.coerceAtLeast(0L),
            boundsEndUs.coerceAtLeast(boundsStartUs.coerceAtLeast(0L)),
            controls,
            output,
        )
    }

    private fun fillCameraShakeControls(effectData: Map<*, *>, controls: FloatArray) {
        val parameters = effectData["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
        fun parameter(name: String, fallback: Float, minimum: Float, maximum: Float): Float {
            val raw = (parameters[name] as? Number)?.toFloat() ?: fallback
            return (if (raw.isFinite()) raw else fallback).coerceIn(minimum, maximum)
        }
        controls.fill(0f)
        controls[0] = parameter("preset", 0f, 0f, 9f).roundToInt().toFloat()
        controls[1] = parameter("intensity", 65f, 0f, 100f) / 100f
        controls[2] = parameter("speed", 1f, 0f, 2f)
        controls[3] = parameter("horizontalAmount", 0.8f, 0f, 15f) / 100f
        controls[4] = parameter("verticalAmount", 0.6f, 0f, 15f) / 100f
        controls[5] = parameter("rotationAmount", 0.6f, 0f, 20f)
        controls[6] = parameter("zoomAmount", 0f, 0f, 40f) / 100f
        controls[7] = parameter("frequency", 1.5f, 0.1f, 20f)
        controls[8] = parameter("randomness", 50f, 0f, 100f) / 100f
        controls[9] = parameter("smoothness", 50f, 0f, 100f) / 100f
        controls[10] = parameter("attack", 15f, 0f, 500f) / 1000f
        controls[11] = parameter("hold", 60f, 0f, 2000f) / 1000f
        controls[12] = parameter("decay", 220f, 20f, 2000f) / 1000f
        controls[13] = parameter("seed", 17f, 0f, 9999f).roundToInt().toFloat()
        controls[14] = parameter("animationMode", 0f, 0f, 2f).roundToInt().toFloat()
        controls[15] = parameter("burstProbability", 72f, 0f, 100f) / 100f
        controls[16] = parameter("autoZoom", 1f, 0f, 3f).roundToInt().toFloat()
        controls[17] = parameter("edgeMode", 1f, 0f, 2f).roundToInt().toFloat()
        controls[18] = ((effectData["mix"] as? Number)?.toFloat() ?: 1f)
            .takeIf(Float::isFinite)?.coerceIn(0f, 1f) ?: 1f
        controls[19] = ((effectData["algorithmVersion"] as? Number)?.toFloat() ?: 1f)
            .takeIf(Float::isFinite)?.coerceIn(1f, 2f) ?: 1f
        controls[20] = parameter("strengthProfile", 1f, 0f, 3f).roundToInt().toFloat()
        controls[21] = parameter("frequencyVariation", 35f, 0f, 100f) / 100f
        controls[22] = parameter("amplitudeVariation", 25f, 0f, 100f) / 100f
        controls[23] = parameter("directionVariation", 30f, 0f, 100f) / 100f
        controls[24] = parameter("motionPath", 0f, 0f, 6f).roundToInt().toFloat()
        controls[25] = parameter("driftAmount", 30f, 0f, 100f) / 100f
        controls[26] = parameter("vibrationAmount", 25f, 0f, 100f) / 100f
        controls[27] = parameter("channelVariation", 25f, 0f, 100f) / 100f
        controls[28] = parameter("impactRebound", 30f, 0f, 100f) / 100f
        controls[29] = parameter("damping", 7f, 0.5f, 20f)
        controls[30] = parameter("animationCurve", 4f, 0f, 6f).roundToInt().toFloat()
    }

    external fun evaluateRGBMotionNativeInto(
        mode: Int,
        timeSeconds: Double,
        intensity: Float,
        speed: Float,
        directionDegrees: Float,
        seed: Int,
        output: FloatArray,
    )

    private external fun evaluateRGBMotionV2NativeInto(
        mode: Int,
        timeSeconds: Double,
        intensity: Float,
        speed: Float,
        directionDegrees: Float,
        seed: Int,
        randomness: Float,
        burstProbability: Float,
        burstFrequency: Float,
        attackSeconds: Float,
        holdSeconds: Float,
        recoverySeconds: Float,
        shakeHorizontal: Float,
        shakeVertical: Float,
        pulseMinimum: Float,
        pulseFrequency: Float,
        phaseDegrees: Float,
        orbitDirection: Float,
        presetVersion: Int,
        output: FloatArray,
    )

    private external fun evaluateGlitchAnimationNativeInto(
        timeSeconds: Double,
        speed: Float,
        seed: Int,
        animationMode: Int,
        frequencyHz: Float,
        probability: Float,
        attackSeconds: Float,
        holdSeconds: Float,
        recoverySeconds: Float,
        randomness: Float,
        algorithmVersion: Int,
        output: FloatArray,
    )

    private external fun evaluateGlitchAnimationStableV2NativeInto(
        timeSeconds: Double,
        speed: Float,
        seed: Int,
        animationMode: Int,
        frequencyHz: Float,
        probability: Float,
        attackSeconds: Float,
        holdSeconds: Float,
        recoverySeconds: Float,
        randomness: Float,
        output: FloatArray,
    )

    private external fun evaluateCameraShakeNativeInto(
        timeSeconds: Double,
        width: Int,
        height: Int,
        controls: FloatArray,
        output: FloatArray,
    )

    private external fun evaluateCameraShakeMotionBlurNativeInto(
        currentTimeUs: Long,
        width: Int,
        height: Int,
        outputFrameRate: Double,
        shutterAngle: Float,
        blurStrength: Float,
        shutterPhase: Int,
        maximumBlurRatio: Float,
        maximumSamples: Int,
        adaptiveSampling: Boolean,
        edgeMode: Int,
        boundsStartUs: Long,
        boundsEndUs: Long,
        controls: FloatArray,
        output: FloatArray,
    )

    companion object {
        init {
            System.loadLibrary("cinerok_effects")
        }
    }
}

@OptIn(UnstableApi::class)
private class TimelineTextOverlay(
    private val textClips: List<Map<String, Any?>>,
    private val evaluateMotion: (Map<*, *>, Long, FloatArray) -> Unit,
    private val motionOutput: ThreadLocal<FloatArray>,
    private val evaluateGlitch: (Map<*, *>, Long, FloatArray) -> Unit,
    private val glitchOutput: ThreadLocal<FloatArray>,
    private val evaluateCameraShake: (Map<*, *>, Long, Int, Int, FloatArray, FloatArray) -> Unit,
    private val cameraShakeControls: ThreadLocal<FloatArray>,
    private val cameraShakeOutput: ThreadLocal<FloatArray>,
) : CanvasOverlay(true) {
    override fun onDraw(canvas: Canvas, presentationTimeUs: Long) {
        for (clip in textClips) {
            val startUs = clip["startUs"] as? Long ?: continue
            val endUs = clip["endUs"] as? Long ?: continue
            if (presentationTimeUs < startUs || presentationTimeUs >= endUs) continue
            val text = clip["text"] as? String ?: continue
            val style = clip["style"] as? Map<*, *> ?: emptyMap<Any, Any>()
            val stack = clip["effects"] as? List<*> ?: emptyList<Any>()
            val durationUs = (endUs - startUs).coerceAtLeast(1L)
            val localUs = (presentationTimeUs - startUs).coerceIn(0L, durationUs)
            val visual = evaluateTextAnimation(clip, localUs, durationUs)
            val saveCount = canvas.save()
            canvas.translate(
                visual[0] * canvas.width,
                visual[1] * canvas.height,
            )
            canvas.rotate((visual[3] * 180f / PI).toFloat(), canvas.width / 2f, canvas.height / 2f)
            canvas.scale(visual[2], visual[2], canvas.width / 2f, canvas.height / 2f)
            canvas.saveLayerAlpha(
                null,
                (visual[4] * 255f).roundToInt().coerceIn(0, 255),
            )
            drawTextWithEffects(canvas, text, style, stack, localUs)
            canvas.restoreToCount(saveCount)
        }
    }

    private fun evaluateTextAnimation(
        clip: Map<*, *>,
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
            val duration = (map["durationUs"] as? Number)?.toLong() ?: 600000L
            return if (id !in cineRokClipAnimationPresetIds || duration <= 0L) {
                0L
            } else {
                duration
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

        fun entranceExit(animation: Any?, isIn: Boolean, configuredUs: Long) {
            val map = animation as? Map<*, *> ?: return
            val id = map["presetId"] as? String ?: return
            if (id.isBlank() || configuredUs <= 0L) return
            val elapsedUs = if (isIn) localUs else localUs - (durationUs - configuredUs)
            if (elapsedUs < 0L || elapsedUs > configuredUs) return
            val p = (elapsedUs.toDouble() / configuredUs).coerceIn(0.0, 1.0)
            val eased = p * p * (3.0 - 2.0 * p)
            var nextDx = 0.0
            var nextDy = 0.0
            var nextScale = 1.0
            var nextRotation = 0.0
            when (id) {
                "elastic_impact" -> {
                    val bounce = exp(-7.0 * p) * sin(p * PI * 5.0)
                    nextScale = if (isIn) 0.88 + 0.12 * eased + 0.045 * bounce
                        else 1.0 - 0.12 * eased + 0.025 * bounce
                }
                "cinematic_drift" -> {
                    nextDx = if (isIn) (1.0 - eased) * 0.075 else -eased * 0.075
                    nextScale = if (isIn) 1.04 - 0.04 * eased else 1.0 + 0.025 * eased
                    nextRotation = if (isIn) (1.0 - eased) * 0.025 else -eased * 0.025
                }
                "gravity_drop" -> {
                    nextDy = if (isIn) -(1.0 - eased) * 0.12 else eased * 0.12
                    nextScale = if (isIn) 1.0 - 0.025 * sin(p * PI)
                        else 1.0 + 0.015 * sin(p * PI)
                }
                "magnetic_snap" -> {
                    val overshoot = exp(-8.0 * p) * sin(p * PI * 3.0)
                    nextDx = if (isIn) (1.0 - eased) * 0.09 + overshoot * 0.018
                        else -eased * 0.09 - overshoot * 0.018
                    nextScale = if (isIn) 0.94 + 0.06 * eased + overshoot * 0.025
                        else 1.0 - 0.06 * eased + overshoot * 0.02
                }
                "liquid_motion" -> {
                    val wave = sin(p * PI * 2.0) * sin(p * PI)
                    nextScale = 1.0 + wave * 0.035
                    nextDx = wave * 0.018
                    nextDy = -wave * 0.014
                }
                "perspective_3d" -> {
                    nextRotation = if (isIn) -(1.0 - eased) * 0.12 else eased * 0.12
                    nextScale = if (isIn) 0.92 + 0.08 * eased else 1.0 - 0.08 * eased
                }
                "rhythmic_pulse" -> {
                    nextScale = 1.0 + 0.025 * sin(p * PI * 2.0) * sin(p * PI)
                }
                "spiral_motion" -> {
                    nextRotation = if (isIn) -(1.0 - eased) * PI * 0.5
                        else eased * PI * 0.5
                    nextScale = if (isIn) 0.88 + 0.12 * eased else 1.0 - 0.12 * eased
                    nextDx = if (isIn) (1.0 - eased) * 0.065 * cos(p * PI * 2.0)
                        else -eased * 0.065 * cos(p * PI * 2.0)
                    nextDy = if (isIn) (1.0 - eased) * 0.065 * sin(p * PI * 2.0)
                        else eased * 0.065 * sin(p * PI * 2.0)
                }
            }
            dx += nextDx.toFloat()
            dy += nextDy.toFloat()
            scale *= nextScale.toFloat()
            rotation += nextRotation.toFloat()
            val nextOpacity = if (isIn) eased else 1.0 - eased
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
                "rhythmic_pulse" ->
                    run {
                        val pulse = kotlin.math.max(0.0, wave)
                        scale *= (1.0 + pulse * pulse * pulse * 0.09).toFloat()
                    }
                "spiral_motion" -> {
                    dx += (wave * 0.04).toFloat()
                    dy += (cos(p * PI * 2.0) * 0.04).toFloat()
                    rotation += (p * PI * 2.0).toFloat()
                }
            }
        }
        return floatArrayOf(dx, dy, scale, rotation, opacity.coerceIn(0f, 1f))
    }

    private fun drawTextWithEffects(
        canvas: Canvas,
        text: String,
        style: Map<*, *>,
        stack: List<*>,
        localTimeUs: Long,
    ) {
        val effects = stack.filterIsInstance<Map<*, *>>()
            .filter { it["enabled"] != false }
            .sortedBy { (it["position"] as? Number)?.toInt() ?: 0 }
        val cameraSaveCount = canvas.save()
        // Apply every enabled shake in stack order. The video renderer runs
        // every FX007 instance; using firstOrNull here made exported text
        // diverge from the video preview whenever a text clip had a shake
        // stack with more than one instance.
        for (cameraShake in effects.filter { it["effectId"] == "FX007" }) {
            val runtimeOffsetUs =
                (cameraShake["runtimeTimeOffsetUs"] as? Number)?.toLong() ?: 0L
            val cameraMotion = cameraShakeOutput.get()
            cameraMotion.fill(0f)
            evaluateCameraShake(
                cameraShake,
                (localTimeUs - runtimeOffsetUs).coerceAtLeast(0L),
                canvas.width,
                canvas.height,
                cameraShakeControls.get(),
                cameraMotion,
            )
            val centerX = canvas.width * 0.5f
            val centerY = canvas.height * 0.5f
            // GLSL's frame coordinates use a bottom-left origin; Android
            // Canvas uses top-left coordinates, so invert Y and rotation.
            canvas.translate(
                centerX + cameraMotion[0] * canvas.width,
                centerY - cameraMotion[1] * canvas.height,
            )
            canvas.rotate(-cameraMotion[2] * (180f / Math.PI.toFloat()))
            canvas.scale(cameraMotion[3], cameraMotion[3])
            canvas.translate(-centerX, -centerY)
        }
        val parameters = effects.associate { effect ->
            effect["effectId"] as? String to (effect["parameters"] as? Map<*, *>).orEmpty()
        }
        val blur = effects.filter { it["effectId"] == "FX002" }.fold(0f) { total, effect ->
            val params = effect["parameters"] as? Map<*, *> ?: emptyMap<Any, Any>()
            val radius = ((params["radius"] as? Number)?.toFloat() ?: 8f).coerceIn(0f, 30f)
            val mix = ((effect["mix"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f)
            total + radius * mix
        }
        val glitch = effects.firstOrNull { it["effectId"] == "FX003" }
        val glitchParams = glitch?.get("parameters") as? Map<*, *> ?: emptyMap<Any, Any>()
        val glitchModules = (glitch?.get("modules") as? List<*>)
            ?.filterIsInstance<String>()?.toSet()
        fun glitchModuleEnabled(name: String): Boolean =
            glitchModules == null || name in glitchModules
        val glitchPresetVersion = (glitch?.get("presetVersion") as? Number)?.toInt() ?: 1
        val glitchMix = ((glitch?.get("mix") as? Number)?.toFloat() ?: 1f)
            .coerceIn(0f, 1f)
        val glitchRuntimeOffsetUs =
            (glitch?.get("runtimeTimeOffsetUs") as? Number)?.toLong() ?: 0L
        val glitchLocalTimeUs = (localTimeUs - glitchRuntimeOffsetUs).coerceAtLeast(0L)
        val glitchMotion = glitchOutput.get()
        glitchMotion.fill(0f)
        if (glitch != null && glitchMix > 0f && glitchPresetVersion >= 2) {
            evaluateGlitch(
                glitch,
                glitchLocalTimeUs,
                glitchMotion,
            )
        }
        val glitchEnvelope = if (glitch != null && glitchMix > 0f) {
            val intensity = (((glitchParams["intensity"] as? Number)?.toFloat() ?: 65f)
                .coerceIn(0f, 100f) / 100f)
            if (glitchPresetVersion >= 2) {
                glitchMotion[0].coerceIn(0f, 1f) * glitchMix * intensity
            } else {
                intensity * glitchMix
            }
        } else {
            0f
        }
        val glitchShift = if (glitch != null && glitchPresetVersion < 2) {
            val intensity = (((glitchParams["intensity"] as? Number)?.toFloat() ?: 35f)
                .coerceIn(0f, 100f) / 100f)
            val frequency = ((glitchParams["frequency"] as? Number)?.toFloat() ?: 8f)
                .coerceIn(1f, 30f)
            val seed = (glitchParams["seed"] as? Number)?.toInt() ?: 1
            val step = (glitchLocalTimeUs / 1_000_000.0 * frequency).toInt()
            (textRandom(seed xor step xor 9187) - 0.5f) *
                canvas.width * 0.08f * intensity * glitchMix
        } else if (glitchModuleEnabled("horizontalSlice")) {
            val amount = ((glitchParams["sliceAmount"] as? Number)?.toFloat() ?: 0f)
                .coerceIn(0f, 100f) / 100f
            (glitchMotion[1] * canvas.width * 0.08f * amount * glitchEnvelope)
                .coerceIn(-canvas.width * 0.08f, canvas.width * 0.08f)
        } else {
            0f
        }
        val glitchVerticalShift = if (glitch != null && glitchPresetVersion >= 2 &&
            glitchModuleEnabled("verticalSlice")
        ) {
            val amount = ((glitchParams["verticalSliceAmount"] as? Number)?.toFloat() ?: 0f)
                .coerceIn(0f, 100f) / 100f
            (glitchMotion[2] * canvas.height * 0.08f * amount * glitchEnvelope)
                .coerceIn(-canvas.height * 0.08f, canvas.height * 0.08f)
        } else {
            0f
        }
        val spatialJitter = if (glitch != null && glitchModuleEnabled("spatialJitter")) {
            ((glitchParams["spatialJitterAmount"] as? Number)?.toFloat() ?: 0f)
                .coerceIn(0f, 100f) / 100f * glitchEnvelope
        } else {
            0f
        }
        val jitterX = glitchMotion[1] * canvas.width * 0.02f * spatialJitter
        val jitterY = glitchMotion[2] * canvas.height * 0.02f * spatialJitter
        val waveOffset = if (glitch != null && glitchModuleEnabled("wave")) {
            val amount = ((glitchParams["waveAmount"] as? Number)?.toFloat() ?: 0f)
                .coerceIn(0f, 100f) / 100f
            val frequency = ((glitchParams["waveFrequency"] as? Number)?.toFloat() ?: 7f)
                .coerceIn(1f, 40f)
            kotlin.math.sin(glitchLocalTimeUs / 1_000_000.0 * frequency * 2.0 * Math.PI)
                .toFloat() * canvas.width * 0.015f * amount * glitchEnvelope
        } else {
            0f
        }
        val stretchAmount = if (glitch != null && glitchModuleEnabled("stretch")) {
            ((glitchParams["stretchAmount"] as? Number)?.toFloat() ?: 0f)
                .coerceIn(0f, 100f) / 100f * glitchEnvelope * 0.35f
        } else {
            0f
        }
        val stretchDirection = ((glitchParams["stretchDirection"] as? Number)?.toFloat() ?: 0f)
            .coerceIn(0f, 1f)
        val glitchBlur = if (glitch != null && glitchModuleEnabled("blur")) {
            ((glitchParams["blurAmount"] as? Number)?.toFloat() ?: 0f)
                .coerceIn(0f, 100f) / 100f * glitchEnvelope * 8f
        } else {
            0f
        }
        val rgb = effects.firstOrNull { it["effectId"] == "FX001" }
        if (rgb != null) {
            val rgbParams = parameters["FX001"].orEmpty()
            val motion = motionOutput.get()
            val rgbRuntimeOffsetUs =
                (rgb["runtimeTimeOffsetUs"] as? Number)?.toLong() ?: 0L
            evaluateMotion(rgb, (localTimeUs - rgbRuntimeOffsetUs).coerceAtLeast(0L), motion)
            val mix = ((rgb["mix"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f)
            val presetVersion = (rgb["presetVersion"] as? Number)?.toInt() ?: 1
            val hasMotion = kotlin.math.abs(motion[0]) + kotlin.math.abs(motion[1]) > 0.0001f
            if (mix > 0f && hasMotion && presetVersion >= 2) {
                val ratio = ((rgbParams["maxDisplacementRatio"] as? Number)?.toFloat() ?: 0.04f)
                    .coerceIn(0.005f, 0.08f)
                val distance = minOf(canvas.width, canvas.height) * ratio
                fun boundedScale(x: Float, y: Float): Pair<Float, Float> {
                    val magnitude = kotlin.math.hypot(x, y)
                    val scale = if (magnitude > 1f) 1f / magnitude else 1f
                    return x * scale to y * scale
                }
                val red = boundedScale(
                    ((rgbParams["redOffsetX"] as? Number)?.toFloat() ?: 100f).coerceIn(-200f, 200f) / 100f,
                    ((rgbParams["redOffsetY"] as? Number)?.toFloat() ?: 0f).coerceIn(-200f, 200f) / 100f,
                )
                val green = boundedScale(
                    ((rgbParams["greenOffsetX"] as? Number)?.toFloat() ?: 0f).coerceIn(-200f, 200f) / 100f,
                    ((rgbParams["greenOffsetY"] as? Number)?.toFloat() ?: 0f).coerceIn(-200f, 200f) / 100f,
                )
                val blue = boundedScale(
                    ((rgbParams["blueOffsetX"] as? Number)?.toFloat() ?: -100f).coerceIn(-200f, 200f) / 100f,
                    ((rgbParams["blueOffsetY"] as? Number)?.toFloat() ?: 0f).coerceIn(-200f, 200f) / 100f,
                )
                val ghostAlpha = (mix * 0xBFL).toInt().coerceIn(0, 255) shl 24
                val cleanStyle = style.toMutableMap().apply { this["backgroundColorValue"] = 0 }
                if (kotlin.math.abs(red.first) + kotlin.math.abs(red.second) > 0.0001f) {
                    canvas.save()
                    canvas.translate(motion[0] * distance * red.first, motion[1] * distance * red.second)
                    drawText(canvas, text, cleanStyle, colorOverride = ghostAlpha or 0x00FF3030)
                    canvas.restore()
                }
                if (kotlin.math.abs(green.first) + kotlin.math.abs(green.second) > 0.0001f) {
                    canvas.save()
                    canvas.translate(motion[0] * distance * green.first, motion[1] * distance * green.second)
                    drawText(canvas, text, cleanStyle, colorOverride = ghostAlpha or 0x0000FF00)
                    canvas.restore()
                }
                if (kotlin.math.abs(blue.first) + kotlin.math.abs(blue.second) > 0.0001f) {
                    canvas.save()
                    canvas.translate(motion[0] * distance * blue.first, motion[1] * distance * blue.second)
                    drawText(canvas, text, cleanStyle, colorOverride = ghostAlpha or 0x003080FF)
                    canvas.restore()
                }
            } else if (mix > 0f && hasMotion) {
                val redOffset = ((rgbParams["redOffset"] as? Number)?.toFloat() ?: 1.5f).coerceIn(0f, 5f)
                val blueOffset = ((rgbParams["blueOffset"] as? Number)?.toFloat() ?: 1.5f).coerceIn(0f, 5f)
                if (redOffset > 0f || blueOffset > 0f) {
                    val redDistance = canvas.width * redOffset * 0.01f * (1f + motion[2])
                    val blueDistance = canvas.width * blueOffset * 0.01f * (1f + motion[2])
                    val ghostAlpha = (mix * 0xBFL).toInt().coerceIn(0, 255) shl 24
                    val cleanStyle = style.toMutableMap().apply { this["backgroundColorValue"] = 0 }
                    canvas.save()
                    canvas.translate(motion[0] * redDistance, motion[1] * redDistance)
                    drawText(canvas, text, cleanStyle, colorOverride = ghostAlpha or 0x00FF3030)
                    canvas.restore()
                    canvas.save()
                    canvas.translate(-motion[0] * blueDistance, -motion[1] * blueDistance)
                    drawText(canvas, text, cleanStyle, colorOverride = ghostAlpha or 0x003080FF)
                    canvas.restore()
                }
            }
        }
        if (glitchModuleEnabled("rgb") && glitchEnvelope > 0f) {
            val rgbAmount = ((glitchParams["rgbAmount"] as? Number)?.toFloat() ?: 0f)
                .coerceIn(0f, 100f) / 100f
            val rgbDistance = canvas.width * 0.05f * rgbAmount * glitchEnvelope
            if (rgbDistance > 0.1f) {
                val ghostAlpha = (glitchEnvelope * 0xA0).toInt().coerceIn(0, 255) shl 24
                val cleanStyle = style.toMutableMap().apply { this["backgroundColorValue"] = 0 }
                canvas.save()
                canvas.translate(-glitchMotion[1] * rgbDistance, -glitchMotion[2] * rgbDistance)
                drawText(canvas, text, cleanStyle, colorOverride = ghostAlpha or 0x00FF3030)
                canvas.restore()
                canvas.save()
                canvas.translate(glitchMotion[1] * rgbDistance, glitchMotion[2] * rgbDistance)
                drawText(canvas, text, cleanStyle, colorOverride = ghostAlpha or 0x003080FF)
                canvas.restore()
            }
        }
        canvas.save()
        canvas.translate(glitchShift + waveOffset + jitterX, glitchVerticalShift + jitterY)
        if (stretchDirection < 0.5f) {
            canvas.scale(1f + stretchAmount, 1f, canvas.width / 2f, canvas.height / 2f)
        } else {
            canvas.scale(1f, 1f + stretchAmount, canvas.width / 2f, canvas.height / 2f)
        }
        drawText(canvas, text, style, blurRadius = blur + glitchBlur)
        canvas.restore()
        canvas.restoreToCount(cameraSaveCount)
    }

    private fun drawText(
        canvas: Canvas,
        text: String,
        style: Map<*, *>,
        colorOverride: Int? = null,
        blurRadius: Float = 0f,
    ) {
        val fontSize = ((style["fontSize"] as? Number)?.toFloat() ?: 32f)
            .coerceIn(12f, 88f) * canvas.width / 360f
        val color = colorOverride ?: ((style["colorValue"] as? Number)?.toLong() ?: 0xFFFFFFFFL).toInt()
        val backgroundColor = ((style["backgroundColorValue"] as? Number)?.toLong()
            ?: 0xB0000000L).toInt()
        val bold = style["isBold"] as? Boolean ?: true
        val italic = style["isItalic"] as? Boolean ?: false
        val fontFamily = when (style["fontFamily"] as? String) {
            "serif" -> Typeface.SERIF
            "monospace" -> Typeface.MONOSPACE
            else -> Typeface.SANS_SERIF
        }
        val typefaceStyle = when {
            bold && italic -> Typeface.BOLD_ITALIC
            bold -> Typeface.BOLD
            italic -> Typeface.ITALIC
            else -> Typeface.NORMAL
        }
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            textSize = fontSize
            typeface = Typeface.create(fontFamily, typefaceStyle)
            setShadowLayer(fontSize * 0.08f, 0f, fontSize * 0.04f, Color.BLACK)
            if (blurRadius > 0.01f) {
                maskFilter = android.graphics.BlurMaskFilter(
                    (blurRadius * minOf(canvas.width, canvas.height) / 1080f).coerceAtLeast(0.1f),
                    android.graphics.BlurMaskFilter.Blur.NORMAL,
                )
            }
        }
        val horizontalMargin = (canvas.width * 0.06f).toInt()
        val contentWidth = (canvas.width * 0.88f).toInt().coerceAtLeast(1)
        val alignment = when (style["alignment"] as? String) {
            "left" -> Layout.Alignment.ALIGN_NORMAL
            "right" -> Layout.Alignment.ALIGN_OPPOSITE
            else -> Layout.Alignment.ALIGN_CENTER
        }
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, paint, contentWidth)
            .setAlignment(alignment)
            .setIncludePad(false)
            .build()
        val paddingX = fontSize * 0.32f
        val paddingY = fontSize * 0.18f
        val left = when (alignment) {
            Layout.Alignment.ALIGN_NORMAL -> horizontalMargin.toFloat()
            Layout.Alignment.ALIGN_OPPOSITE ->
                (canvas.width - horizontalMargin - layout.width).toFloat()
            else -> (canvas.width - layout.width) / 2f
        }
        val topMargin = (canvas.height * 0.08f).toInt()
        val top = when (style["verticalPosition"] as? String) {
            "top" -> topMargin.toFloat()
            "center" -> (canvas.height - layout.height) / 2f
            else -> (canvas.height - topMargin - layout.height).toFloat()
        }
        canvas.save()
        canvas.translate(left, top)
        if (Color.alpha(backgroundColor) > 0) {
            val background = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = backgroundColor
            }
            canvas.drawRoundRect(
                RectF(-paddingX, -paddingY, layout.width + paddingX, layout.height + paddingY),
                fontSize * 0.18f,
                fontSize * 0.18f,
                background,
            )
        }
        layout.draw(canvas)
        canvas.restore()
    }

    private fun textRandom(value: Int): Float {
        var x = value.toUInt()
        x = x xor (x shr 16)
        x *= 0x7feb352dU
        x = x xor (x shr 15)
        x *= 0x846ca68bU
        x = x xor (x shr 16)
        return (x shr 8).toFloat() / 16777216f
    }
}
