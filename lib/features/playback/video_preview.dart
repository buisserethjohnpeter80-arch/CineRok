import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../models/clip.dart';
import '../../models/media_asset.dart';
import '../../models/text_clip_style.dart';
import '../../models/track.dart';
import '../../models/timeline_effect.dart';
import '../../models/video_effect.dart';
import '../../services/thumbnail_service.dart';
import '../../theme/app_theme.dart';
import 'playback_controller.dart';
import 'effect_video_preview.dart';

class VideoPreview extends StatelessWidget {
  const VideoPreview({
    required this.controller,
    required this.projectAspectRatio,
    required this.projectClips,
    required this.media,
    required this.thumbnailService,
    this.effectPreset = 'none',
    super.key,
  });

  final CineRokPlaybackController controller;
  final String projectAspectRatio;
  final List<Clip> projectClips;
  final List<MediaAsset> media;
  final ThumbnailService thumbnailService;
  final String effectPreset;

  @override
  Widget build(BuildContext context) {
    final clip = controller.clipAt(controller.playheadUs);
    final asset = clip == null ? null : controller.assetForClip(clip);
    final active = controller.activeController;
    final effectStack = CineRokEffectStack.decode(effectPreset);
    final activeTextClips = projectClips.where((textClip) {
      if (textClip.type != ClipType.text ||
          textClip.textContent == null ||
          !textClip.containsTimelinePosition(controller.playheadUs)) {
        return false;
      }
      final track = controller.tracks
          .where((item) => item.id == textClip.trackId)
          .firstOrNull;
      return track?.type == TrackType.text && (track?.isVisible ?? false);
    }).toList()..sort((a, b) => a.timelineStartUs.compareTo(b.timelineStartUs));
    final filter = clip?.type == ClipType.video
        ? CineRokEffectDisplay.fromValue(effectPreset).colorFilter
        : null;

    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = _canvasSize(constraints, projectAspectRatio);
          final preview = ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (controller.isBuffering)
                  const Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  )
                else if (((Platform.isAndroid &&
                            (clip?.type == ClipType.video ||
                                clip?.type == ClipType.image)) ||
                        (Platform.isIOS &&
                            (clip?.type == ClipType.video ||
                                clip?.type == ClipType.image))) &&
                    asset != null &&
                    effectStack.isNotEmpty)
                  EffectVideoPreview(
                    key: ValueKey(clip!.id),
                    controller: controller,
                    clip: clip,
                    sourcePath: asset.path,
                    effects: effectStack,
                  )
                else if (clip?.type == ClipType.image && asset != null)
                  _EffectImagePreview(
                    projectId: asset.projectId,
                    asset: asset,
                    effectPreset: effectPreset,
                    thumbnailService: thumbnailService,
                  )
                else if ((clip?.type == ClipType.video ||
                        clip?.type == ClipType.audio) &&
                    active != null &&
                    active.value.isInitialized)
                  FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: active.value.size.width,
                      height: active.value.size.height,
                      child: VideoPlayer(active),
                    ),
                  )
                else
                  const _MissingPreview(),
                if (controller.playbackError != null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        '${controller.playbackError}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.secondaryText,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
          Widget transformed = filter == null
              ? preview
              : ColorFiltered(colorFilter: filter, child: preview);
          transformed = Transform.scale(
            scale: clip?.cropScale ?? 1,
            child: transformed,
          );
          transformed = Transform.rotate(
            angle: (clip?.rotationDegrees ?? 0) * math.pi / 180,
            child: transformed,
          );
          return SizedBox(
            width: size.width,
            height: size.height,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(opacity: clip?.opacity ?? 1, child: transformed),
                  for (final textClip in activeTextClips)
                    _TextClipOverlay(
                      text: textClip.textContent!,
                      style: textClip.textStyle ?? const TextClipStyle(),
                      fontScale: size.width / 360,
                      canvasSize: size,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Size _canvasSize(BoxConstraints constraints, String aspectRatio) {
    final ratios = <String, double>{
      '16:9': 16 / 9,
      '9:16': 9 / 16,
      '1:1': 1,
      '4:5': 4 / 5,
      '4:3': 4 / 3,
      '21:9': 21 / 9,
    };
    final controllerAspect = activeControllerAspect();
    final ratio = ratios[aspectRatio] ?? controllerAspect;
    var width = constraints.maxWidth;
    var height = width / ratio;
    if (height > constraints.maxHeight) {
      height = constraints.maxHeight;
      width = height * ratio;
    }
    return Size(width, height);
  }

  double activeControllerAspect() {
    final active = controller.activeController;
    if (active != null && active.value.isInitialized) {
      return active.value.aspectRatio;
    }
    return 16 / 9;
  }
}

class _TextClipOverlay extends StatelessWidget {
  const _TextClipOverlay({
    required this.text,
    required this.style,
    required this.fontScale,
    required this.canvasSize,
  });

  final String text;
  final TextClipStyle style;
  final double fontScale;
  final Size canvasSize;

  @override
  Widget build(BuildContext context) {
    final alignment = switch (style.verticalPosition) {
      TextVerticalPosition.top => switch (style.alignment) {
        TextAlignment.left => Alignment.topLeft,
        TextAlignment.center => Alignment.topCenter,
        TextAlignment.right => Alignment.topRight,
      },
      TextVerticalPosition.center => switch (style.alignment) {
        TextAlignment.left => Alignment.centerLeft,
        TextAlignment.center => Alignment.center,
        TextAlignment.right => Alignment.centerRight,
      },
      TextVerticalPosition.bottom => switch (style.alignment) {
        TextAlignment.left => Alignment.bottomLeft,
        TextAlignment.center => Alignment.bottomCenter,
        TextAlignment.right => Alignment.bottomRight,
      },
    };
    final textAlign = switch (style.alignment) {
      TextAlignment.left => TextAlign.left,
      TextAlignment.center => TextAlign.center,
      TextAlignment.right => TextAlign.right,
    };
    return Positioned.fill(
      child: Align(
        alignment: alignment,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: canvasSize.width * 0.06,
            vertical: canvasSize.height * 0.08,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: canvasSize.width * 0.88),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Color(style.backgroundColorValue),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                text,
                textAlign: textAlign,
                softWrap: true,
                style: TextStyle(
                  color: Color(style.colorValue),
                  fontSize: style.fontSize * fontScale,
                  fontFamily: switch (style.fontFamily) {
                    TextFontFamily.sansSerif => 'sans-serif',
                    TextFontFamily.serif => 'serif',
                    TextFontFamily.monospace => 'monospace',
                  },
                  fontWeight: style.isBold ? FontWeight.w700 : FontWeight.w400,
                  fontStyle: style.isItalic
                      ? FontStyle.italic
                      : FontStyle.normal,
                  shadows: const [Shadow(color: Colors.black54, blurRadius: 2)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EffectImagePreview extends StatelessWidget {
  const _EffectImagePreview({
    required this.projectId,
    required this.asset,
    required this.effectPreset,
    required this.thumbnailService,
  });

  final String projectId;
  final MediaAsset asset;
  final String effectPreset;
  final ThumbnailService thumbnailService;

  @override
  Widget build(BuildContext context) {
    final filter = CineRokEffectDisplay.fromValue(effectPreset).colorFilter;
    if (filter == null) return _sourceImage();
    return FutureBuilder<String?>(
      future: thumbnailService.cachedImageEffect(
        projectId: projectId,
        mediaId: asset.id,
        sourcePath: asset.path,
        effect: effectPreset,
      ),
      builder: (context, snapshot) {
        final output = snapshot.data;
        if (output != null) {
          return Image.file(
            File(output),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const _MissingPreview(),
          );
        }
        return ColorFiltered(colorFilter: filter, child: _sourceImage());
      },
    );
  }

  Widget _sourceImage() => Image.file(
    File(asset.path),
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) => const _MissingPreview(),
  );
}

class _MissingPreview extends StatelessWidget {
  const _MissingPreview();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Colors.black,
      child: Center(
        child: Icon(
          Icons.movie_creation_outlined,
          color: AppColors.secondaryText,
          size: 38,
        ),
      ),
    );
  }
}
