import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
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
import 'camera_shake_motion.dart';
import 'playback_controller.dart';
import 'effect_video_preview.dart';
import 'clip_animation.dart';

class VideoPreview extends StatelessWidget {
  const VideoPreview({
    required this.controller,
    required this.projectAspectRatio,
    required this.projectClips,
    required this.media,
    required this.thumbnailService,
    required this.effectPresetForClip,
    this.previewResolutionDivisor = 1,
    this.outputFrameRate = 30,
    this.effectPreset = 'none',
    this.isSelectingRegion = false,
    this.selectionStrokes = const [],
    this.selectionBrushSize = 0.05,
    this.maskOverlay,
    this.onSelectionPointAdded,
    this.onSelectionStrokeEnded,
    this.onMaskDragStarted,
    this.onMaskPositionChanged,
    this.onMaskScaleChanged,
    this.onMaskDragEnded,
    super.key,
  });

  final CineRokPlaybackController controller;
  final String projectAspectRatio;
  final List<Clip> projectClips;
  final List<MediaAsset> media;
  final ThumbnailService thumbnailService;
  final String Function(String?) effectPresetForClip;
  final String effectPreset;
  final bool isSelectingRegion;
  final List<List<Offset>> selectionStrokes;
  final double selectionBrushSize;
  final Map<String, Object?>? maskOverlay;
  final ValueChanged<Offset>? onSelectionPointAdded;
  final VoidCallback? onSelectionStrokeEnded;
  final ValueChanged<Offset>? onMaskDragStarted;
  final ValueChanged<Offset>? onMaskPositionChanged;
  final ValueChanged<double>? onMaskScaleChanged;
  final VoidCallback? onMaskDragEnded;
  final int previewResolutionDivisor;
  final double outputFrameRate;

  @override
  Widget build(BuildContext context) {
    final clip = controller.clipAt(controller.playheadUs);
    final asset = clip == null ? null : controller.assetForClip(clip);
    final imageOverlays = controller.imageOverlayClipsAt(
      controller.playheadUs,
      clip,
    );
    final active = controller.activeController;
    final effectStack = CineRokEffectStack.decode(effectPreset);
    final hasActiveGlitch = effectStack.any(
      (effect) => effect.effectId == 'FX003' && effect.enabled,
    );
    final effectivePreviewResolutionDivisor = previewResolutionDivisor == 0
        ? (hasActiveGlitch ? 2 : 1)
        : previewResolutionDivisor.clamp(1, 16).toInt();
    final useNativePreview =
        (Platform.isAndroid || Platform.isIOS) &&
        asset != null &&
        (clip?.type == ClipType.video ||
            (clip?.type == ClipType.image &&
                (effectStack.isNotEmpty ||
                    effectivePreviewResolutionDivisor > 1)));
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
                if (useNativePreview)
                  EffectVideoPreview(
                    controller: controller,
                    clip: clip!,
                    sourcePath: asset.path,
                    effects: effectStack,
                    projectAspectRatio: projectAspectRatio,
                    previewResolutionDivisor: effectivePreviewResolutionDivisor,
                    outputFrameRate: outputFrameRate,
                  )
                else if (controller.isBuffering)
                  const Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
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
                for (final overlay in imageOverlays)
                  if (controller.assetForClip(overlay) case final overlayAsset?)
                    Positioned.fill(
                      child: Opacity(
                        opacity: overlay.opacity.clamp(0.0, 1.0),
                        child: Transform.rotate(
                          angle: overlay.rotationDegrees * math.pi / 180,
                          child: Transform.scale(
                            scale: overlay.cropScale,
                            child: Image.file(
                              File(overlayAsset.path),
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) =>
                                  const _MissingPreview(),
                            ),
                          ),
                        ),
                      ),
                    ),
                if (isSelectingRegion)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          child: Text(
                            'Brush over the object; draw more strokes if needed',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!isSelectingRegion && maskOverlay != null)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          child: Text(
                            'Drag to move  ·  Pinch to resize',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    ),
                  ),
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
          final motion = evaluateClipAnimation(clip, controller.playheadUs);
          final animatedPreview = Transform.translate(
            offset: Offset(motion.dx * size.width, motion.dy * size.height),
            child: Transform.rotate(
              angle: motion.rotation,
              child: Transform.scale(
                scale: motion.scale,
                child: Opacity(opacity: motion.opacity, child: preview),
              ),
            ),
          );
          Widget transformed = filter == null
              ? animatedPreview
              : ColorFiltered(colorFilter: filter, child: animatedPreview);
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
                      effects: CineRokEffectStack.decode(
                        effectPresetForClip(textClip.id),
                      ),
                      clipTimeSeconds:
                          (controller.playheadUs - textClip.timelineStartUs) /
                          1000000,
                    ),
                  if (maskOverlay != null || selectionStrokes.isNotEmpty)
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _EffectMaskOverlayPainter(
                          mask: maskOverlay,
                          selectionStrokes: selectionStrokes,
                          brushSize: selectionBrushSize,
                          isSelectingRegion: isSelectingRegion,
                        ),
                      ),
                    ),
                  if (isSelectingRegion)
                    Positioned.fill(
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (event) =>
                            _addSelectionPoint(event.localPosition, size),
                        onPointerMove: (event) =>
                            _addSelectionPoint(event.localPosition, size),
                        onPointerUp: (_) => onSelectionStrokeEnded?.call(),
                        onPointerCancel: (_) => onSelectionStrokeEnded?.call(),
                        child: const MouseRegion(
                          cursor: SystemMouseCursors.precise,
                          child: SizedBox.expand(),
                        ),
                      ),
                    ),
                  if (!isSelectingRegion &&
                      maskOverlay != null &&
                      onMaskPositionChanged != null)
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onScaleStart: (details) {
                          final point = _normalizedPreviewPoint(
                            details.localFocalPoint,
                            size,
                          );
                          onMaskDragStarted?.call(point);
                          onMaskPositionChanged?.call(point);
                        },
                        onScaleUpdate: (details) {
                          onMaskPositionChanged?.call(
                            _normalizedPreviewPoint(
                              details.localFocalPoint,
                              size,
                            ),
                          );
                          onMaskScaleChanged?.call(details.scale);
                        },
                        onScaleEnd: (_) => onMaskDragEnded?.call(),
                        child: const MouseRegion(
                          cursor: SystemMouseCursors.move,
                          child: SizedBox.expand(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _addSelectionPoint(Offset localPosition, Size size) {
    if (size.isEmpty) return;
    onSelectionPointAdded?.call(
      Offset(
        (localPosition.dx / size.width).clamp(0.0, 1.0),
        (localPosition.dy / size.height).clamp(0.0, 1.0),
      ),
    );
  }

  Offset _normalizedPreviewPoint(Offset localPosition, Size size) {
    if (size.isEmpty) return Offset.zero;
    return Offset(
      (localPosition.dx / size.width).clamp(0.0, 1.0),
      (localPosition.dy / size.height).clamp(0.0, 1.0),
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

class _EffectMaskOverlayPainter extends CustomPainter {
  const _EffectMaskOverlayPainter({
    required this.mask,
    required this.selectionStrokes,
    required this.brushSize,
    required this.isSelectingRegion,
  });

  final Map<String, Object?>? mask;
  final List<List<Offset>> selectionStrokes;
  final double brushSize;
  final bool isSelectingRegion;

  @override
  void paint(Canvas canvas, Size size) {
    final data = mask;
    if (data != null) {
      final x = ((data['centerX'] as num?)?.toDouble() ?? 0.5) * size.width;
      final y = ((data['centerY'] as num?)?.toDouble() ?? 0.5) * size.height;
      final rx = ((data['radiusX'] as num?)?.toDouble() ?? 0.25) * size.width;
      final ry = ((data['radiusY'] as num?)?.toDouble() ?? 0.25) * size.height;
      final rect = Rect.fromCenter(
        center: Offset(x, y),
        width: rx * 2,
        height: ry * 2,
      );
      final type = data['type'] as String? ?? 'ellipse';
      final handleRect = type == 'circle'
          ? Rect.fromCircle(center: Offset(x, y), radius: rx)
          : rect;
      final path = switch (type) {
        'rectangle' => Path()..addRect(rect),
        'circle' =>
          Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: rx)),
        _ => Path()..addOval(rect),
      };
      final outsidePath = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addPath(path, Offset.zero);
      canvas.drawPath(outsidePath, Paint()..color = const Color(0x26000000));
      canvas.drawPath(path, Paint()..color = const Color(0x1838D6C0));
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..isAntiAlias = true,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF38D6C0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..isAntiAlias = true,
      );
      final feather =
          ((data['feather'] as num?)?.toDouble() ?? 0.08) * size.shortestSide;
      if (feather > 0) {
        canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0x5538D6C0)
            ..style = PaintingStyle.stroke
            ..strokeWidth = feather.clamp(1.0, 14.0).toDouble()
            ..isAntiAlias = true,
        );
      }
      final handles = type == 'rectangle'
          ? <Offset>[
              handleRect.topLeft,
              handleRect.topCenter,
              handleRect.topRight,
              handleRect.centerRight,
              handleRect.bottomRight,
              handleRect.bottomCenter,
              handleRect.bottomLeft,
              handleRect.centerLeft,
            ]
          : <Offset>[
              Offset(x, handleRect.top),
              Offset(handleRect.right, y),
              Offset(x, handleRect.bottom),
              Offset(handleRect.left, y),
            ];
      for (final handle in handles) {
        canvas.drawCircle(handle, 6, Paint()..color = const Color(0xFF111318));
        canvas.drawCircle(handle, 4.5, Paint()..color = Colors.white);
        canvas.drawCircle(
          handle,
          4.5,
          Paint()
            ..color = const Color(0xFF38D6C0)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
      canvas.drawCircle(Offset(x, y), 2.5, Paint()..color = Colors.white);
    }
    if (selectionStrokes.isNotEmpty) {
      final strokeWidth = (size.width * brushSize).clamp(6.0, 80.0).toDouble();
      final selectionPaint = Paint()
        ..color = isSelectingRegion
            ? const Color(0x8878CFFF)
            : const Color(0x8838D6C0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      final edgePaint = Paint()
        ..color = isSelectingRegion
            ? const Color(0xCC78CFFF)
            : const Color(0xCC38D6C0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      for (final stroke in selectionStrokes) {
        if (stroke.isEmpty) continue;
        final points = stroke
            .map(
              (point) => Offset(point.dx * size.width, point.dy * size.height),
            )
            .toList(growable: false);
        if (points.length == 1) {
          canvas.drawCircle(points.single, strokeWidth / 2, selectionPaint);
          canvas.drawCircle(points.single, strokeWidth / 2, edgePaint);
          continue;
        }
        final path = Path()..moveTo(points.first.dx, points.first.dy);
        for (final point in points.skip(1)) {
          path.lineTo(point.dx, point.dy);
        }
        canvas.drawPath(path, selectionPaint);
        canvas.drawPath(path, edgePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EffectMaskOverlayPainter oldDelegate) =>
      oldDelegate.mask != mask ||
      oldDelegate.brushSize != brushSize ||
      oldDelegate.isSelectingRegion != isSelectingRegion ||
      oldDelegate.selectionStrokes.length != selectionStrokes.length ||
      !_strokesEqual(oldDelegate.selectionStrokes, selectionStrokes);

  bool _strokesEqual(List<List<Offset>> first, List<List<Offset>> second) {
    if (identical(first, second)) return true;
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (!listEquals(first[index], second[index])) return false;
    }
    return true;
  }
}

class _TextClipOverlay extends StatelessWidget {
  const _TextClipOverlay({
    required this.text,
    required this.style,
    required this.fontScale,
    required this.canvasSize,
    required this.effects,
    required this.clipTimeSeconds,
  });

  final String text;
  final TextClipStyle style;
  final double fontScale;
  final Size canvasSize;
  final List<CineRokEffectInstance> effects;
  final double clipTimeSeconds;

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
    Widget textLayer(TextClipStyle textStyle) => Align(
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
              color: Color(textStyle.backgroundColorValue),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              text,
              textAlign: textAlign,
              softWrap: true,
              style: TextStyle(
                color: Color(textStyle.colorValue),
                fontSize: textStyle.fontSize * fontScale,
                fontFamily: switch (textStyle.fontFamily) {
                  TextFontFamily.sansSerif => 'sans-serif',
                  TextFontFamily.serif => 'serif',
                  TextFontFamily.monospace => 'monospace',
                },
                fontWeight: textStyle.isBold
                    ? FontWeight.w700
                    : FontWeight.w400,
                fontStyle: textStyle.isItalic
                    ? FontStyle.italic
                    : FontStyle.normal,
                shadows: const [Shadow(color: Colors.black54, blurRadius: 2)],
              ),
            ),
          ),
        ),
      ),
    );

    Widget result = textLayer(style);
    for (final effect in effects.reversed) {
      if (!effect.enabled || effect.mix <= 0) continue;
      final parameters = effect.parameters;
      double value(String key, double fallback) => parameters[key] ?? fallback;
      switch (effect.effectId) {
        case 'FX013':
          final effectTimeSeconds = math
              .max(
                0.0,
                clipTimeSeconds - (effect.runtimeTimeOffsetUs ?? 0) / 1000000,
              )
              .toDouble();
          final lightPreset = value('preset', 0).round();
          if (lightPreset == 6) {
            final burstParameters = <String, double>{...parameters};
            for (final key in const [
              'glitchBurstIntensity',
              'glitchBurstSpeed',
              'glitchBurstFrequency',
            ]) {
              burstParameters[key] = effect.parameterValueAt(
                key,
                (effectTimeSeconds * 1000000).round(),
              );
            }
            result = CustomPaint(
              foregroundPainter: _LightGlitchBurstPainter(
                parameters: burstParameters,
                timeSeconds: effectTimeSeconds,
                mix: effect.mix,
              ),
              child: result,
            );
          } else if (lightPreset == 7) {
            result = CustomPaint(
              foregroundPainter: _CinematicFlarePainter(
                parameters: parameters,
                timeSeconds: effectTimeSeconds,
                mix: effect.mix,
              ),
              child: result,
            );
          } else if (lightPreset == 5) {
            result = CustomPaint(
              foregroundPainter: _WaveLoopPainter(
                parameters: parameters,
                timeSeconds: effectTimeSeconds,
                mix: effect.mix,
              ),
              child: result,
            );
          } else if (lightPreset == 4) {
            result = CustomPaint(
              foregroundPainter: _OrbitLoopPainter(
                parameters: parameters,
                timeSeconds: effectTimeSeconds,
                mix: effect.mix,
              ),
              child: result,
            );
          } else if (lightPreset == 3) {
            final direction = value(
              'sweepDirection',
              0,
            ).round().clamp(0, 7).toInt();
            final directions = const <(double, double)>[
              (1, 0),
              (-1, 0),
              (0, 1),
              (0, -1),
              (1, 1),
              (-1, -1),
              (-1, 1),
              (1, -1),
            ];
            final duration = (value('sweepDurationMs', 600) / 1000)
                .clamp(0.2, 5.0)
                .toDouble();
            final progress =
                (effectTimeSeconds - value('sweepStartSeconds', 0)) / duration;
            final color = switch (value('sweepColor', 0).round()) {
              1 => const Color(0xFFFFC48C),
              2 => const Color(0xFFA6D1FF),
              3 => const Color(0xFFFFB94A),
              _ => const Color(0xFFFFFFFF),
            };
            result = CustomPaint(
              foregroundPainter: _LightSweepPainter(
                direction: directions[direction],
                progress: progress,
                width: value('sweepWidth', 20) / 100,
                intensity: value('sweepIntensity', 28) / 100 * effect.mix,
                edgeIntensity:
                    value('sweepEdgeIntensity', 20) / 100 * effect.mix,
                color: color,
                shape: value('sweepShape', 1).round(),
                additive: value('sweepReception', 0) >= 0.5,
              ),
              child: result,
            );
          } else if (lightPreset == 2) {
            final phaseCycles =
                (effectTimeSeconds * value('raySpeed', 0.1)) % 1;
            final color = switch (value('rayColor', 1).round()) {
              0 => const Color(0xFFFF8A20),
              2 => const Color(0xFFFFF0C7),
              3 => const Color(0xFF336BFF),
              _ => const Color(0xFFFFB83F),
            };
            result = CustomPaint(
              foregroundPainter: _LightRaysPainter(
                sourceX: value('raySourceX', 28) / 100,
                sourceY: value('raySourceY', 18) / 100,
                angleDegrees: value('rayAngle', 45),
                spreadDegrees: value('raySpread', 100),
                rayCount: value('rayCount', 10).round(),
                rayLength: value('rayLength', 95) / 100,
                softness: value('raySoftness', 75) / 100,
                blur: value('rayBlur', 30) / 100,
                intensity: value('rayIntensity', 68) / 100 * effect.mix,
                motion: value('rayMotion', 30) / 100,
                atmosphere: value('rayAtmosphere', 18) / 100,
                color: color,
                phaseCycles: phaseCycles.toDouble(),
              ),
              child: result,
            );
          } else if (lightPreset == 1) {
            final phaseCycles =
                (effectTimeSeconds * value('leakSpeed', 0.18)) % 1;
            final color = switch (value('leakColor', 0).round()) {
              1 => const Color(0xFFFF941F),
              2 => const Color(0xFFFF1408),
              3 => const Color(0xFF2626FF),
              _ => const Color(0xFFFF4712),
            };
            result = CustomPaint(
              foregroundPainter: _LightLeakPainter(
                position: value('leakPosition', 0).round().clamp(0, 4).toInt(),
                direction: value(
                  'leakDirection',
                  0,
                ).round().clamp(0, 3).toInt(),
                color: color,
                intensity: value('leakIntensity', 52) / 100 * effect.mix,
                spread: value('leakSpread', 65) / 100,
                travelWidth: value('leakWidth', 65) / 100,
                movement: value('leakMovement', 42) / 100,
                softness: value('leakSoftness', 68) / 100,
                phaseCycles: phaseCycles.toDouble(),
              ),
              child: result,
            );
          } else {
            final elapsedSeconds =
                effectTimeSeconds - value('flashAtSeconds', 0);
            final duration = (value('durationMs', 180) / 1000)
                .clamp(0.04, 1.0)
                .toDouble();
            final attack = (value('attackMs', 0) / 1000)
                .clamp(0.0, math.max(0.0, duration - 0.001))
                .toDouble();
            final hold = (value('holdMs', 0) / 1000)
                .clamp(0.0, math.max(0.0, duration - attack - 0.001))
                .toDouble();
            final release = math.max(0.0, duration - attack - hold).toDouble();
            double smooth(double t) {
              final x = t.clamp(0.0, 1.0).toDouble();
              return x * x * (3 - 2 * x);
            }

            final envelope = elapsedSeconds < 0 || elapsedSeconds >= duration
                ? 0.0
                : attack > 0 && elapsedSeconds < attack
                ? smooth(elapsedSeconds / attack)
                : elapsedSeconds < attack + hold
                ? 1.0
                : release > 0
                ? 1 - smooth((elapsedSeconds - attack - hold) / release)
                : 0.0;
            final amount =
                (envelope * value('intensity', 90) / 100 * effect.mix)
                    .clamp(0.0, 1.0)
                    .toDouble();
            if (amount > 0) {
              result = Stack(
                fit: StackFit.expand,
                children: [
                  result,
                  IgnorePointer(
                    child: ColoredBox(
                      color: Colors.white.withValues(alpha: amount),
                    ),
                  ),
                ],
              );
            }
          }
        case 'FX007':
          final effectTimeSeconds = math
              .max(
                0.0,
                clipTimeSeconds - (effect.runtimeTimeOffsetUs ?? 0) / 1000000,
              )
              .toDouble();
          final motion = CameraShakeTransform.evaluate(
            parameters: parameters,
            algorithmVersion: effect.algorithmVersion,
            timeSeconds: effectTimeSeconds,
            width: canvasSize.width.round().clamp(1, 1 << 20),
            height: canvasSize.height.round().clamp(1, 1 << 20),
            mix: effect.mix,
          );
          result = Transform.translate(
            offset: Offset(
              motion.x * canvasSize.width,
              -motion.y * canvasSize.height,
            ),
            child: Transform.rotate(
              angle: -motion.rotationRadians,
              child: Transform.scale(
                scale: motion.scale,
                alignment: Alignment.center,
                child: result,
              ),
            ),
          );
        case 'FX001':
          final effectTimeSeconds = math
              .max(
                0.0,
                clipTimeSeconds - (effect.runtimeTimeOffsetUs ?? 0) / 1000000,
              )
              .toDouble();
          final motion = _textRgbMotion(
            mode: value('mode', 0).round().clamp(0, 7),
            time: effectTimeSeconds,
            intensity: value('intensity', 65) / 100,
            speed: value('speed', 0.5),
            direction: value('direction', 0),
            seed: value('seed', 1).round(),
            algorithmVersion: effect.algorithmVersion,
            presetVersion: effect.presetVersion,
            parameters: parameters,
          );
          final ratio = value(
            'maxDisplacementRatio',
            0.04,
          ).clamp(0.005, 0.08).toDouble();
          final distance = canvasSize.shortestSide * ratio;
          Offset channelScale(String prefix, double defaultX, double defaultY) {
            var x = (value('${prefix}OffsetX', defaultX) / 100)
                .clamp(-2, 2)
                .toDouble();
            var y = (value('${prefix}OffsetY', defaultY) / 100)
                .clamp(-2, 2)
                .toDouble();
            final length = math.sqrt(x * x + y * y);
            if (length > 1) {
              x /= length;
              y /= length;
            }
            return Offset(x, y);
          }

          final redScale = channelScale('red', 100, 0);
          final greenScale = channelScale('green', 0, 0);
          final blueScale = channelScale('blue', -100, 0);
          final noBackground = style.copyWith(backgroundColorValue: 0);
          Widget channelLayer(Offset scale, int color) => Transform.translate(
            offset: Offset(
              motion.$1 * distance * scale.dx,
              motion.$2 * distance * scale.dy,
            ),
            child: Opacity(
              opacity: effect.mix * 0.72,
              child: textLayer(noBackground.copyWith(colorValue: color)),
            ),
          );
          result = Stack(
            fit: StackFit.expand,
            clipBehavior: ui.Clip.none,
            children: [
              if (redScale.distance > 0.0001)
                channelLayer(redScale, 0xFFFF3030),
              if (greenScale.distance > 0.0001)
                channelLayer(greenScale, 0xFF00FF00),
              if (blueScale.distance > 0.0001)
                channelLayer(blueScale, 0xFF3080FF),
              result,
            ],
          );
        case 'FX002':
          final sigma =
              value('radius', 8).clamp(0, 30).toDouble() *
              canvasSize.shortestSide /
              1080 *
              effect.mix;
          if (sigma > 0.01) {
            result = ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: result,
            );
          }
        case 'FX003':
          if (effect.presetVersion < 2) {
            final intensity =
                value('intensity', 35).clamp(0, 100).toDouble() / 100;
            final frequency = value('frequency', 8).clamp(1, 30).toDouble();
            final seed = value('seed', 1).round();
            final effectTimeSeconds = math
                .max(
                  0.0,
                  clipTimeSeconds - (effect.runtimeTimeOffsetUs ?? 0) / 1000000,
                )
                .toDouble();
            final step = (effectTimeSeconds * frequency).floor();
            final shift =
                (_textHash(seed ^ step ^ 9187) - 0.5) *
                canvasSize.width *
                0.08 *
                intensity *
                effect.mix;
            result = Stack(
              fit: StackFit.expand,
              clipBehavior: ui.Clip.hardEdge,
              children: [
                Transform.translate(
                  offset: Offset(shift, 0),
                  child: Opacity(
                    opacity: intensity * effect.mix * 0.35,
                    child: textLayer(style.copyWith(colorValue: 0xFF50D9FF)),
                  ),
                ),
                result,
              ],
            );
          } else {
            final effectTimeSeconds = math
                .max(
                  0.0,
                  clipTimeSeconds - (effect.runtimeTimeOffsetUs ?? 0) / 1000000,
                )
                .toDouble();
            final preset = DigitalGlitchPreset.fromId(effect.presetId);
            final modules = preset.modules;
            final motion = _textGlitchMotion(
              time: effectTimeSeconds,
              speed: value('speed', 0.65),
              seed: value('seed', 1).round(),
              mode: value(
                'animationMode',
                preset.animationMode.toDouble(),
              ).round(),
              frequency: value('burstFrequency', 4),
              probability: value('burstProbability', 45),
              attack: value('attack', 15),
              hold: value('hold', 60),
              recovery: value('recovery', 100),
              randomness: value('randomness', 65),
            );
            final intensity =
                value('intensity', 65).clamp(0, 100).toDouble() / 100;
            final envelope = motion.$1 * intensity * effect.mix;
            final horizontalAmount = modules.contains('horizontalSlice')
                ? value('sliceAmount', 0).clamp(0, 100).toDouble() / 100
                : 0.0;
            final shift =
                motion.$2 *
                canvasSize.width *
                0.08 *
                horizontalAmount *
                envelope;
            final verticalAmount = modules.contains('verticalSlice')
                ? value('verticalSliceAmount', 0).clamp(0, 100).toDouble() / 100
                : 0.0;
            final verticalShift =
                motion.$3 *
                canvasSize.height *
                0.08 *
                verticalAmount *
                envelope;
            final jitterAmount = modules.contains('spatialJitter')
                ? value('spatialJitterAmount', 0).clamp(0, 100).toDouble() / 100
                : 0.0;
            final jitterX =
                motion.$2 * canvasSize.width * 0.02 * jitterAmount * envelope;
            final jitterY =
                motion.$3 * canvasSize.height * 0.02 * jitterAmount * envelope;
            final waveOffset = modules.contains('wave')
                ? math.sin(
                        effectTimeSeconds *
                            value('waveFrequency', 7).clamp(1, 40) *
                            2 *
                            math.pi,
                      ) *
                      canvasSize.width *
                      0.015 *
                      value('waveAmount', 0).clamp(0, 100).toDouble() /
                      100 *
                      envelope
                : 0.0;
            final stretchAmount = modules.contains('stretch')
                ? value('stretchAmount', 0).clamp(0, 100).toDouble() /
                      100 *
                      envelope *
                      0.35
                : 0.0;
            final stretchIsVertical = value('stretchDirection', 0) >= 0.5;
            final blurAmount = modules.contains('blur')
                ? value('blurAmount', 0).clamp(0, 100).toDouble() /
                      100 *
                      envelope *
                      8
                : 0.0;
            final layers = <Widget>[];
            if (modules.contains('rgb')) {
              final rgbDistance =
                  canvasSize.width *
                  0.05 *
                  value('rgbAmount', 0).clamp(0, 100).toDouble() /
                  100 *
                  envelope;
              if (rgbDistance > 0.1) {
                final noBackground = style.copyWith(backgroundColorValue: 0);
                layers.add(
                  Transform.translate(
                    offset: Offset(
                      -motion.$2 * rgbDistance,
                      -motion.$3 * rgbDistance,
                    ),
                    child: Opacity(
                      opacity: (envelope * 0.62).clamp(0, 1).toDouble(),
                      child: textLayer(
                        noBackground.copyWith(colorValue: 0xFFFF3030),
                      ),
                    ),
                  ),
                );
                layers.add(
                  Transform.translate(
                    offset: Offset(
                      motion.$2 * rgbDistance,
                      motion.$3 * rgbDistance,
                    ),
                    child: Opacity(
                      opacity: (envelope * 0.62).clamp(0, 1).toDouble(),
                      child: textLayer(
                        noBackground.copyWith(colorValue: 0xFF3080FF),
                      ),
                    ),
                  ),
                );
              }
            }
            if (blurAmount > 0.01) {
              result = ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: blurAmount,
                  sigmaY: blurAmount,
                ),
                child: result,
              );
            }
            layers.add(
              Transform.translate(
                offset: Offset(
                  shift + waveOffset + jitterX,
                  verticalShift + jitterY,
                ),
                child: Transform.scale(
                  scaleX: stretchIsVertical ? 1 : 1 + stretchAmount,
                  scaleY: stretchIsVertical ? 1 + stretchAmount : 1,
                  alignment: Alignment.center,
                  child: result,
                ),
              ),
            );
            result = Stack(
              fit: StackFit.expand,
              clipBehavior: ui.Clip.hardEdge,
              children: layers,
            );
          }
      }
    }
    return Positioned.fill(child: result);
  }
}

double _textHash(int value) {
  var x = value & 0xFFFFFFFF;
  x = ((x ^ (x >> 16)) * 0x7feb352d) & 0xFFFFFFFF;
  x = ((x ^ (x >> 15)) * 0x846ca68b) & 0xFFFFFFFF;
  x = (x ^ (x >> 16)) & 0xFFFFFFFF;
  return (x >> 8) / 16777216;
}

(double, double, double, double, double) _textGlitchMotion({
  required double time,
  required double speed,
  required int seed,
  required int mode,
  required double frequency,
  required double probability,
  required double attack,
  required double hold,
  required double recovery,
  required double randomness,
}) {
  const mask = 0xFFFFFFFF;
  const pi = math.pi;
  double safe(double value, double fallback) =>
      value.isFinite ? value : fallback;
  double smooth(double value) {
    final x = value.clamp(0, 1).toDouble();
    return x * x * (3 - 2 * x);
  }

  double envelope(
    double age,
    double attackSeconds,
    double holdSeconds,
    double recoverySeconds,
  ) {
    if (!age.isFinite || age < 0) return 0;
    if (attackSeconds > 0 && age < attackSeconds) {
      return smooth(age / attackSeconds);
    }
    age -= attackSeconds;
    if (age < holdSeconds) return 1;
    age -= holdSeconds;
    if (recoverySeconds > 0 && age < recoverySeconds) {
      return 1 - smooth(age / recoverySeconds);
    }
    return 0;
  }

  final safeTime = math.max(0.0, safe(time, 0)).toDouble();
  final safeSpeed = safe(speed, 0).clamp(0, 1).toDouble();
  final safeFrequency = safe(frequency, 4).clamp(0.25, 30).toDouble();
  final rate = safeFrequency * (safeSpeed <= 0.0001 ? 1 : safeSpeed);
  final period = 1 / rate;
  final position = safeSpeed <= 0.0001 ? 0.0 : safeTime / period;
  final eventIndex = position.floor() & mask;
  final phase = safeSpeed <= 0.0001 ? 0.0 : position % 1;
  final eventKey = (seed ^ ((eventIndex * 0x9e3779b9) & mask)) & mask;
  final probabilitySample = _textHash(eventKey ^ 0x68bc21eb);
  final directionSample = _textHash(eventKey ^ 0x02e5be93);
  final seedSample = _textHash(eventKey ^ 0x967a889b);
  final safeProbability = safe(probability, 45).clamp(0, 100) / 100;
  final safeAttack = safe(attack, 15).clamp(0, 500) / 1000;
  final safeHold = safe(hold, 60).clamp(0, 500) / 1000;
  final safeRecovery = safe(recovery, 100).clamp(1, 1000) / 1000;
  final safeRandomness = safe(randomness, 65).clamp(0, 100) / 100;
  var amount = 1.0;
  final animationMode = mode.clamp(0, 2);
  if (animationMode != 0) {
    if (probabilitySample >= safeProbability) {
      amount = 0;
    } else if (safeSpeed <= 0.0001) {
      amount = envelope(
        safeAttack + safeHold * 0.5,
        safeAttack,
        safeHold,
        safeRecovery,
      );
    } else {
      var a = safeAttack;
      var h = safeHold;
      var r = safeRecovery;
      final total = a + h + r;
      if (total > period && total > 0) {
        final scale = period / total;
        a *= scale;
        h *= scale;
        r *= scale;
      }
      amount = envelope(phase * period, a, h, r);
    }
    if (animationMode == 2) amount = smooth(amount);
  } else {
    final from = _textHash(eventKey ^ 0x1b873593);
    final to = _textHash((eventKey + 0x9e3779b9) & mask ^ 0x1b873593);
    amount = 0.25 + 0.75 * (from + (to - from) * smooth(phase));
  }
  final jitter = (directionSample * 2 - 1) * safeRandomness * 0.75;
  final angle = jitter * pi;
  return (
    amount.clamp(0, 1).toDouble(),
    math.cos(angle),
    math.sin(angle),
    seedSample * 65535,
    (eventIndex & 0x00ffffff).toDouble(),
  );
}

(double, double, double) _textRgbMotion({
  required int mode,
  required double time,
  required double intensity,
  required double speed,
  required double direction,
  required int seed,
  required int algorithmVersion,
  required int presetVersion,
  required Map<String, double> parameters,
}) {
  final safeTime = time.isFinite ? math.max(0, time) : 0.0;
  final safeIntensity = intensity.isFinite
      ? intensity.clamp(0, 1).toDouble()
      : 0.0;
  final safeSpeed = speed.isFinite ? speed.clamp(0, 1).toDouble() : 0.0;
  if (algorithmVersion < 2) {
    final phase = safeTime * safeSpeed * 12 * math.pi * 2;
    var angle = (direction.isFinite ? direction : 0) * math.pi / 180;
    var amplitude = safeIntensity;
    var radial = 0.0;
    if (mode == 2 || mode == 6) {
      radial = mode == 2 ? amplitude : amplitude * 0.15;
      amplitude = 0;
    } else if (mode == 1) {
      final step = (safeTime * safeSpeed * 12).floor();
      if (_textHash(seed ^ step) > 0.65) {
        amplitude *= 0.4 + _textHash(seed ^ step ^ 9187) * 0.6;
        angle += _textHash(seed ^ step ^ 127) * math.pi;
      } else {
        amplitude *= 0.05;
      }
    } else if (mode == 3) {
      angle = math.pi / 2;
    } else if (mode == 4) {
      return (
        safeIntensity * (0.7 * math.sin(phase) + 0.3 * math.sin(phase * 2.13)),
        safeIntensity * 0.6 * math.sin(phase * 1.37),
        0,
      );
    } else if (mode == 5) {
      amplitude *= 0.5 - 0.5 * math.cos(phase);
    } else if (mode == 7) {
      angle += phase;
    }
    return (
      amplitude * math.cos(angle),
      amplitude * math.sin(angle),
      1 + radial,
    );
  }

  double parameter(
    String name,
    double fallback,
    double minimum,
    double maximum,
  ) {
    final raw = parameters[name] ?? fallback;
    return (raw.isFinite ? raw : fallback).clamp(minimum, maximum).toDouble();
  }

  final phaseOffset = parameter('phase', 0, 0, 360) * math.pi / 180;
  var angle = (direction.isFinite ? direction : 0) * math.pi / 180;
  var amplitude = safeIntensity;
  var radial = 0.0;
  if (mode == 0) {
    angle += phaseOffset;
  } else if (mode == 1) {
    final frequency = parameter('burstFrequency', 8, 1, 30) * safeSpeed;
    final period = frequency > 0.0001 ? 1 / frequency : 1.0;
    final position = safeTime * frequency;
    final step = safeSpeed > 0.0001 ? position.floor() : 0;
    final probability = parameter('burstProbability', 30, 0, 100) / 100;
    if ((safeSpeed > 0.0001 || presetVersion < 2) &&
        _textHash(seed ^ step) >= probability) {
      return (0, 0, 0);
    }
    var attack = parameter('attack', 10, 0, 100) / 1000;
    var hold = parameter('hold', 30, 0, 250) / 1000;
    var recovery = parameter('recovery', 80, 1, 500) / 1000;
    final total = attack + hold + recovery;
    if (total > period && total > 0) {
      final scale = period / total;
      attack *= scale;
      hold *= scale;
      recovery *= scale;
    }
    final age = safeSpeed > 0.0001
        ? (position % 1) / frequency
        : attack + hold * 0.5;
    var envelope = 0.0;
    if (age < attack && attack > 0.000001) {
      final t = age / attack;
      envelope = t * t * (3 - 2 * t);
    } else if (age < attack + hold) {
      envelope = 1;
    } else if (age < attack + hold + recovery) {
      final t = (age - attack - hold) / recovery;
      envelope = 1 - t * t * (3 - 2 * t);
    }
    final randomness = parameter('randomness', 50, 0, 100) / 100;
    amplitude *=
        envelope * (1 - _textHash(seed ^ step ^ 9187) * randomness * 0.35);
    angle +=
        phaseOffset +
        (_textHash(seed ^ step ^ 127) * 2 - 1) * randomness * math.pi;
  } else if (mode == 2) {
    radial = safeIntensity;
    amplitude = 0;
  } else if (mode == 3) {
    angle = (presetVersion >= 2 ? angle : math.pi / 2) + phaseOffset;
  } else if (mode == 4) {
    final horizontal = parameter('shakeHorizontal', 70, 0, 100) / 100;
    final vertical = parameter('shakeVertical', 60, 0, 100) / 100;
    if (presetVersion < 2) {
      final legacyPhase = phaseOffset + safeTime * safeSpeed * 5 * 2 * math.pi;
      return (
        safeIntensity *
            horizontal *
            (0.7 * math.sin(legacyPhase) + 0.3 * math.sin(legacyPhase * 2.13)),
        safeIntensity * vertical * 0.6 * math.sin(legacyPhase * 1.37 + 0.37),
        0,
      );
    }
    final phase =
        phaseOffset +
        (safeSpeed <= 0.0001
            ? math.pi / 2
            : safeTime * safeSpeed * 5 * 2 * math.pi);
    var x =
        safeIntensity *
        horizontal *
        (0.7 * math.sin(phase) + 0.3 * math.sin(phase * 2.13));
    var y =
        safeIntensity *
        vertical *
        (0.6 * math.sin(phase * 1.37) + 0.4 * math.sin(phase * 0.73));
    final magnitude = math.sqrt(x * x + y * y);
    if (magnitude > safeIntensity && magnitude > 0.000001) {
      final bound = safeIntensity / magnitude;
      x *= bound;
      y *= bound;
    }
    final rotation = (direction.isFinite ? direction : 0) * math.pi / 180;
    final cosine = math.cos(rotation);
    final sine = math.sin(rotation);
    return (x * cosine - y * sine, x * sine + y * cosine, 0);
  } else if (mode == 5) {
    final frequency = parameter('pulseFrequency', 1.2, 0.1, 8);
    final minimum = parameter('pulseMinimum', 20, 0, 100) / 100;
    final phase = phaseOffset + safeTime * frequency * safeSpeed * 2 * math.pi;
    amplitude *= minimum + (1 - minimum) * (0.5 - 0.5 * math.cos(phase));
  } else if (mode == 6) {
    radial = safeIntensity * (presetVersion >= 2 ? 1 : 0.15);
    amplitude = 0;
  } else if (mode == 7) {
    final reverse = parameter('orbitDirection', 0, 0, 1) >= 0.5;
    angle +=
        phaseOffset + (reverse ? -1 : 1) * safeTime * safeSpeed * 2 * math.pi;
  }
  return (amplitude * math.cos(angle), amplitude * math.sin(angle), 1 + radial);
}

class _LightGlitchBurstPainter extends CustomPainter {
  const _LightGlitchBurstPainter({
    required this.parameters,
    required this.timeSeconds,
    required this.mix,
  });

  final Map<String, double> parameters;
  final double timeSeconds;
  final double mix;

  double _v(String key, double fallback, double min, double max) =>
      (parameters[key] ?? fallback).clamp(min, max).toDouble();

  static int _seedFor(int index) {
    var value = (index ^ 0x9e3779b9) & 0xffffffff;
    value = ((value ^ (value >> 16)) * 0x85ebca6b) & 0xffffffff;
    value = ((value ^ (value >> 13)) * 0xc2b2ae35) & 0xffffffff;
    value = (value ^ (value >> 16)) & 0xffffffff;
    return (value >> 8) & 0xffffff;
  }

  double _random(double seed, double salt) {
    final mixed = seed + salt * 0.61803398875;
    final value = mixed - mixed.floorToDouble();
    final hashed = (value + 0.1031) * (value * 17.0 + 0.11369);
    return hashed - hashed.floorToDouble();
  }

  double _smooth(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  Color _color(int mode, double seed, double along, double alpha) {
    switch (mode) {
      case 1:
        return HSVColor.fromAHSV(
          alpha,
          18 + _random(seed, 6) * 42 + along * 10,
          0.78,
          1,
        ).toColor();
      case 2:
        return HSVColor.fromAHSV(
          alpha,
          178 + _random(seed, 6) * 72,
          0.72,
          1,
        ).toColor();
      case 3:
        return HSVColor.fromAHSV(
          alpha,
          (_random(seed, 6) * 360 + along * 42) % 360,
          0.96,
          1,
        ).toColor();
      case 4:
        return Color.fromRGBO(238, 248, 255, alpha);
      case 5:
        return HSVColor.fromAHSV(
          alpha,
          (seed * 360 + along * 190) % 360,
          0.9,
          1,
        ).toColor();
      default:
        return HSVColor.fromAHSV(
          alpha,
          (_random(seed, 6) * 360 + along * 18) % 360,
          0.72,
          1,
        ).toColor();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || mix <= 0) return;
    final frequency = _v('glitchBurstFrequency', 0.8, 0.15, 3);
    final eventPosition = math.max(0, timeSeconds) * frequency;
    final eventIndex = eventPosition.floor();
    final phase = eventPosition - eventIndex;
    final seed = _seedFor(eventIndex) / 16777216.0;
    final mode = _v('glitchBurstAnimation', 6, 0, 7).round();
    final intensity = _v('glitchBurstIntensity', 68, 0, 100) / 100;
    final speed = _v('glitchBurstSpeed', 1, 0.2, 2);
    final colorMode = _v('glitchBurstColor', 0, 0, 5).round();
    final shortSide = size.shortestSide;
    final frame = Rect.fromLTWH(0, 0, size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final diag = math.sqrt(size.width * size.width + size.height * size.height);

    canvas.save();
    canvas.clipRect(frame);
    final count = mode == 7 ? 8 : (3 + (intensity * 4).round());
    for (var i = 0; i < count; i++) {
      final a = _random(seed, i * 11.1 + 1);
      final b = _random(seed, i * 17.7 + 2);
      final c = _random(seed, i * 23.3 + 3);
      final d = _random(seed, i * 29.9 + 4);
      final start = 0.03 + a * (mode == 7 ? 0.36 : 0.25) + i / count * 0.08;
      final lifeDuration = 0.28 + b * (mode == 7 ? 0.38 : 0.48);
      final life = (phase - start) / lifeDuration;
      if (life < 0 || life > 1) continue;
      final envelope = _smooth(0, 0.16, life) * (1 - _smooth(0.64, 1, life));
      if (envelope <= 0.001) continue;
      final travel = _smooth(0, 1, (life * speed).clamp(0.0, 1.0));
      var angle = (b - 0.5) * math.pi * 0.34;
      var origin = Offset(
        size.width * (0.12 + a * 0.76),
        size.height * (0.12 + c * 0.76),
      );
      var curve = 0.0;
      switch (mode) {
        case 0:
          angle = a < 0.5 ? 0 : math.pi;
          origin = Offset(
            a < 0.5 ? -shortSide * 0.15 : size.width + shortSide * 0.15,
            size.height * (0.08 + b * 0.84),
          );
          break;
        case 1:
          angle = a < 0.5 ? math.pi / 2 : -math.pi / 2;
          origin = Offset(
            size.width * (0.08 + b * 0.84),
            a < 0.5 ? -shortSide * 0.15 : size.height + shortSide * 0.15,
          );
          break;
        case 2:
          angle = (a < 0.5 ? 1 : -1) * (math.pi / 4 + b * 0.35);
          origin = Offset(
            a < 0.5 ? -shortSide * 0.15 : size.width + shortSide * 0.15,
            size.height * (0.08 + c * 0.84),
          );
          break;
        case 3:
          angle = a < 0.5 ? 0 : math.pi;
          origin = Offset(
            a < 0.5 ? -shortSide * 0.15 : size.width + shortSide * 0.15,
            size.height * (0.12 + c * 0.76),
          );
          curve = (b < 0.5 ? -1 : 1) * shortSide * (0.14 + c * 0.28);
          break;
        case 4:
          final edge = (a * 4).floor();
          origin = switch (edge) {
            0 => Offset(size.width * b, -shortSide * 0.08),
            1 => Offset(size.width + shortSide * 0.08, size.height * b),
            2 => Offset(size.width * b, size.height + shortSide * 0.08),
            _ => Offset(-shortSide * 0.08, size.height * b),
          };
          angle =
              math.atan2(center.dy - origin.dy, center.dx - origin.dx) +
              (c - 0.5) * 0.48;
          break;
        case 5:
          angle = (i % 4) * math.pi / 4 + math.pi / 8;
          origin = center;
          break;
        case 6:
          angle = a * math.pi * 2;
          break;
        case 7:
          angle = a * math.pi * 2;
          curve = (b - 0.5) * shortSide * 0.48;
          break;
      }
      final direction = Offset(math.cos(angle), math.sin(angle));
      final normal = Offset(-direction.dy, direction.dx);
      final travelSpan = diag * (mode == 5 ? 0.9 : 1.2) * travel;
      final head = origin + direction * travelSpan;
      final trailLength =
          shortSide * (0.12 + d * 0.36) * (mode == 7 ? 0.75 : 1.0);
      final width =
          shortSide *
          (0.002 + _random(seed, i * 31.3 + 5) * 0.007) *
          (0.55 + intensity * 0.9) *
          (mode == 7 ? 0.8 : 1.0);
      final points = <Offset>[];
      const segments = 20;
      for (var segment = 0; segment <= segments; segment++) {
        final t = segment / segments;
        final bend = normal * (curve * math.sin(t * math.pi));
        points.add(head - direction * (t * trailLength) + bend);
      }
      for (var segment = 0; segment < segments; segment++) {
        final t = (segment + 0.5) / segments;
        final fade =
            math.pow(1 - t, 1.65).toDouble() * envelope * intensity * mix;
        if (fade <= 0.002) continue;
        final path = Path()
          ..moveTo(points[segment].dx, points[segment].dy)
          ..lineTo(points[segment + 1].dx, points[segment + 1].dy);
        final tint = _color(colorMode, seed + i * 0.071, t, fade);
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width * (1.2 - t * 0.45) * 4.2
            ..color = tint.withValues(alpha: fade * 0.42)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 2.8),
        );
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width * (1.3 - t * 0.55)
            ..color = tint,
        );
      }
      canvas.drawCircle(
        head,
        width * 1.7,
        Paint()
          ..color = _color(
            colorMode,
            seed + i * 0.071,
            0,
            envelope * intensity * mix,
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 2.5),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LightGlitchBurstPainter oldDelegate) =>
      oldDelegate.parameters != parameters ||
      oldDelegate.timeSeconds != timeSeconds ||
      oldDelegate.mix != mix;
}

class _CinematicFlarePainter extends CustomPainter {
  const _CinematicFlarePainter({
    required this.parameters,
    required this.timeSeconds,
    required this.mix,
  });

  final Map<String, double> parameters;
  final double timeSeconds;
  final double mix;

  double _v(String key, double fallback, double min, double max) =>
      (parameters[key] ?? fallback).clamp(min, max).toDouble();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || mix <= 0) return;
    final animation = _v('flareAnimation', 5, 0, 5).round();
    final speed = _v('flareSpeed', 0.8, 0.2, 2);
    final frequency = _v('flareFrequency', 0.45, 0.1, 1.5);
    final intensity = _v('flareIntensity', 58, 0, 100) / 100;
    final colorMode = _v('flareColor', 0, 0, 3).round();
    final phase = (math.max(0, timeSeconds) * speed * frequency) % 1;
    final eased = phase * phase * (3 - 2 * phase);
    final center = Offset(size.width / 2, size.height / 2);
    final shortSide = size.shortestSide;
    final diagonal = math.sqrt(
      size.width * size.width + size.height * size.height,
    );
    final colors = switch (colorMode) {
      1 => (const Color(0xFF71CFFF), const Color(0xFF287EFF)),
      2 => (const Color(0xFFFFFFFF), const Color(0xFFDCEBFF)),
      3 => (
        HSVColor.fromAHSV(1, phase * 360, 0.88, 1).toColor(),
        HSVColor.fromAHSV(1, (phase * 360 + 48) % 360, 0.92, 1).toColor(),
      ),
      _ => (const Color(0xFFFFE0A0), const Color(0xFFFF8B35)),
    };
    final opticalStyle = _v('cinematicFlareStyle', 0, 0, 1) >= 0.5;
    final flareColors = opticalStyle
        ? (const Color(0xFF26B7FF), const Color(0xFF766CFF))
        : colors;
    var source = center;
    var angle = 0.0;
    var envelope = math.pow(math.sin(math.pi * phase).abs(), 0.65).toDouble();
    switch (animation) {
      case 0:
        source = Offset(
          size.width * (-0.12 + eased * 1.24),
          size.height * 0.42,
        );
      case 1:
        source = Offset(size.width * 0.55, size.height * (1.12 - eased * 1.24));
      case 2:
        source = Offset(
          size.width * (-0.1 + eased * 1.2),
          size.height * (1.08 - eased * 1.16),
        );
        angle = -math.pi / 4;
      case 3:
        final edge = (timeSeconds * speed * frequency).floor() % 4;
        final edgePhase = phase * phase * (3 - 2 * phase);
        source = switch (edge) {
          0 => Offset(
            size.width * (-0.08 + edgePhase * 0.58),
            size.height * 0.24,
          ),
          1 => Offset(
            size.width * (1.08 - edgePhase * 0.58),
            size.height * 0.76,
          ),
          2 => Offset(
            size.width * 0.76,
            size.height * (-0.08 + edgePhase * 0.58),
          ),
          _ => Offset(
            size.width * 0.24,
            size.height * (1.08 - edgePhase * 0.58),
          ),
        };
      case 4:
        source = Offset(size.width * 0.52, size.height * 0.45);
        envelope = 0.55 + 0.45 * (0.5 + 0.5 * math.sin(phase * math.pi * 2));
        if (opticalStyle) {
          source = Offset(size.width * 0.27, size.height * 0.57);
        }
      case 5:
        source = Offset(
          size.width * (0.5 + 0.36 * math.sin(phase * math.pi * 2)),
          size.height * (0.5 + 0.28 * math.sin(phase * math.pi * 4 + 0.6)),
        );
        angle = 0.08 * math.sin(phase * math.pi * 2);
    }
    final alpha = (intensity * mix * envelope).clamp(0.0, 1.0);
    if (alpha < 0.005) return;
    final flareAxis = Offset(math.cos(angle), math.sin(angle));
    final coreRadius = shortSide * (0.018 + 0.014 * intensity);
    final glowRadius = shortSide * (0.12 + 0.08 * intensity);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // Atmospheric bloom around the source.
    canvas.drawCircle(
      source,
      glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            flareColors.$1.withValues(alpha: alpha * 0.5),
            flareColors.$2.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: source, radius: glowRadius))
        ..blendMode = BlendMode.screen,
    );

    // Soft anamorphic streak aligned to the optical axis.
    final streakHalf = diagonal * 0.72;
    final streakStart = source - flareAxis * streakHalf;
    final streakEnd = source + flareAxis * streakHalf;
    final streakPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          flareColors.$2.withValues(alpha: 0),
          flareColors.$1.withValues(alpha: alpha * 0.68),
          Colors.white.withValues(alpha: alpha * 0.9),
          flareColors.$1.withValues(alpha: alpha * 0.68),
          flareColors.$2.withValues(alpha: 0),
        ],
        stops: const [0, 0.42, 0.5, 0.58, 1],
      ).createShader(Offset.zero & size)
      ..blendMode = BlendMode.screen
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      streakStart,
      streakEnd,
      streakPaint
        ..strokeWidth = shortSide * 0.018
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, shortSide * 0.025),
    );
    canvas.drawLine(
      streakStart,
      streakEnd,
      streakPaint
        ..strokeWidth = shortSide * 0.0025
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, shortSide * 0.003),
    );
    if (opticalStyle) {
      final lineFade = alpha;
      final cyanOffset =
          Offset(-flareAxis.dy, flareAxis.dx) * shortSide * 0.005;
      final violetOffset =
          Offset(flareAxis.dy, -flareAxis.dx) * shortSide * 0.006;
      canvas.drawLine(
        streakStart + cyanOffset,
        streakEnd + cyanOffset,
        Paint()
          ..color = const Color(0xFF1B9DFF).withValues(alpha: lineFade * 0.75)
          ..strokeWidth = shortSide * 0.002
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, shortSide * 0.002)
          ..blendMode = BlendMode.screen,
      );
      canvas.drawLine(
        streakStart + violetOffset,
        streakEnd + violetOffset,
        Paint()
          ..color = const Color(0xFF9C58FF).withValues(alpha: lineFade * 0.45)
          ..strokeWidth = shortSide * 0.0018
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, shortSide * 0.002)
          ..blendMode = BlendMode.screen,
      );
      final secondary = source + Offset(0, -size.height * 0.30);
      final secondaryGlowRadius = shortSide * 0.055;
      canvas.drawCircle(
        secondary,
        secondaryGlowRadius,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  const Color(0xFFFFB548).withValues(alpha: lineFade * 0.62),
                  const Color(0xFFFF8A28).withValues(alpha: lineFade * 0.16),
                  Colors.transparent,
                ],
              ).createShader(
                Rect.fromCircle(center: secondary, radius: secondaryGlowRadius),
              )
          ..blendMode = BlendMode.screen,
      );
      final starRadius = shortSide * 0.006;
      canvas.drawCircle(
        secondary,
        starRadius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: lineFade),
              const Color(0xFFFFD27A).withValues(alpha: lineFade * 0.7),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: secondary, radius: starRadius))
          ..blendMode = BlendMode.screen,
      );
      for (final rayAngle in const [
        0.0,
        math.pi / 2,
        math.pi / 4,
        -math.pi / 4,
      ]) {
        final ray = Offset(math.cos(rayAngle), math.sin(rayAngle));
        final halfLength = rayAngle.abs() == math.pi / 2
            ? shortSide * 0.11
            : shortSide * 0.075;
        canvas.drawLine(
          secondary - ray * halfLength,
          secondary + ray * halfLength,
          Paint()
            ..color = const Color(0xFFFFCB72).withValues(alpha: lineFade * 0.65)
            ..strokeWidth = shortSide * 0.0018
            ..strokeCap = StrokeCap.round
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, shortSide * 0.002)
            ..blendMode = BlendMode.screen,
        );
      }
      final haloRect = Rect.fromCenter(
        center: center,
        width: size.width * 0.94,
        height: size.height * 0.76,
      );
      canvas.drawOval(
        haloRect,
        Paint()
          ..color = const Color(0xFF8291B5).withValues(alpha: lineFade * 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = shortSide * 0.003
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, shortSide * 0.009)
          ..blendMode = BlendMode.screen,
      );
    }

    // Lens ghosts sit on the line between the source and optical center.
    final ghostVector = center - source;
    final ghostDirection = ghostVector.distance > 0.001
        ? ghostVector / ghostVector.distance
        : const Offset(1, 0);
    final ghostAngle = math.atan2(ghostDirection.dy, ghostDirection.dx);
    for (var index = 1; index <= 4; index++) {
      final t = index / 5;
      final ghostCenter = source + ghostVector * (t * 1.65);
      final radius = shortSide * (0.012 + (index % 2) * 0.009);
      final ghostAlpha = alpha * (0.12 - index * 0.015);
      final ellipse = index.isEven ? 1.45 : 0.82;
      canvas.save();
      canvas.translate(ghostCenter.dx, ghostCenter.dy);
      canvas.rotate(ghostAngle);
      canvas.scale(ellipse, 1 / ellipse);
      canvas.drawCircle(
        Offset.zero,
        radius,
        Paint()
          ..color = flareColors.$1.withValues(alpha: ghostAlpha * 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.32
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.25)
          ..blendMode = BlendMode.screen,
      );
      canvas.drawCircle(
        Offset(radius * 0.12, 0),
        radius,
        Paint()
          ..color = flareColors.$1.withValues(alpha: ghostAlpha * 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.18
          ..blendMode = BlendMode.screen,
      );
      canvas.drawCircle(
        Offset(-radius * 0.12, 0),
        radius,
        Paint()
          ..color = flareColors.$2.withValues(alpha: ghostAlpha * 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.18
          ..blendMode = BlendMode.screen,
      );
      canvas.drawCircle(
        Offset.zero,
        radius * 0.55,
        Paint()
          ..color = Colors.white.withValues(alpha: ghostAlpha * 0.45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.8)
          ..blendMode = BlendMode.screen,
      );
      canvas.restore();
    }

    // A small fixed ray fan keeps the look cinematic without extra controls.
    final rayBaseAngle = math.atan2(ghostDirection.dy, ghostDirection.dx);
    for (var index = -2; index <= 2; index++) {
      final rayAngle = rayBaseAngle + index * 0.19;
      final ray = Offset(math.cos(rayAngle), math.sin(rayAngle));
      final end = source + ray * diagonal * (0.16 + 0.06 * (2 - index.abs()));
      final path = Path()
        ..moveTo(source.dx, source.dy)
        ..lineTo(end.dx, end.dy)
        ..lineTo(
          end.dx + ray.dy * shortSide * 0.008,
          end.dy - ray.dx * shortSide * 0.008,
        )
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            colors: [
              flareColors.$1.withValues(alpha: alpha * 0.2),
              Colors.transparent,
            ],
          ).createShader(Rect.fromPoints(source, end))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, shortSide * 0.012)
          ..blendMode = BlendMode.screen,
      );
    }

    // Concentrated core and its soft halo.
    canvas.drawCircle(
      source,
      coreRadius * 2.5,
      Paint()
        ..color = flareColors.$1.withValues(alpha: alpha * 0.72)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, coreRadius * 2.4)
        ..blendMode = BlendMode.screen,
    );
    canvas.drawCircle(
      source,
      coreRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: alpha),
            flareColors.$1.withValues(alpha: alpha * 0.7),
            flareColors.$2.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: source, radius: coreRadius))
        ..blendMode = BlendMode.screen,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CinematicFlarePainter oldDelegate) =>
      oldDelegate.parameters != parameters ||
      oldDelegate.timeSeconds != timeSeconds ||
      oldDelegate.mix != mix;
}

class _WaveLoopPainter extends CustomPainter {
  const _WaveLoopPainter({
    required this.parameters,
    required this.timeSeconds,
    required this.mix,
  });

  final Map<String, double> parameters;
  final double timeSeconds;
  final double mix;

  double _v(String key, double fallback, double min, double max) =>
      (parameters[key] ?? fallback).clamp(min, max).toDouble();

  Color _tint(double index, {required bool core}) {
    const coreColors = [
      Color(0xFF19DFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFB638),
      Color(0xFF3978FF),
      Color(0xFFFF39B7),
    ];
    const glowColors = [
      Color(0xFF13BFEA),
      Color(0xFF175DFF),
      Color(0xFFFFA727),
      Color(0xFF8C45FF),
      Color(0xFFE82C9A),
    ];
    final colors = core ? coreColors : glowColors;
    return colors[index.round().clamp(0, colors.length - 1)];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || mix <= 0) return;
    final shortSide = size.shortestSide;
    final center = Offset(
      size.width * _v('wavePositionX', 50, 0, 100) / 100,
      size.height * _v('wavePositionY', 50, 0, 100) / 100,
    );
    final angle = _v('waveRotation', 0, -180, 180) * math.pi / 180;
    final axis = Offset(math.cos(angle), math.sin(angle));
    final normal = Offset(-axis.dy, axis.dx);
    final length =
        math.max(size.width, size.height) * _v('waveLength', 90, 20, 120) / 100;
    final amplitude = shortSide * _v('waveAmplitude', 18, 2, 40) / 100;
    final frequency = _v('waveFrequency', 2, 1, 8).round();
    final count = _v('waveCount', 1, 1, 5).round();
    final spacing = shortSide * _v('waveSpacing', 5, 0, 20) / 100;
    final speed = _v('waveSpeed', 0.35, 0.05, 1.5);
    final phaseOffset = _v('wavePhaseOffset', 0, 0, 360) / 360;
    final phase = (timeSeconds * speed + phaseOffset) % 1;
    final direction = _v('waveDirection', 0, 0, 1) < 0.5 ? 1.0 : -1.0;
    final loopMode = _v('waveLoopMode', 0, 0, 2).round();
    final head = loopMode == 1
        ? (direction > 0
              ? 0.5 - 0.5 * math.cos(phase * math.pi * 2)
              : 1 - (0.5 - 0.5 * math.cos(phase * math.pi * 2)))
        : loopMode == 2
        ? phaseOffset % 1
        : (direction > 0 ? phase : 1 - phase);
    final travelDirection = loopMode == 1 && phase > 0.5
        ? -direction
        : direction;
    final trailLength = _v('waveTrailLength', 32, 5, 90) / 100;
    final decay = 0.35 + 3.65 * _v('waveTrailDecay', 62, 0, 100) / 100;
    final thickness = shortSide * _v('waveThickness', 0.65, 0.1, 3) / 100;
    final turbulence = _v('waveTurbulence', 8, 0, 100) / 100;
    final pulse =
        1 + _v('wavePulse', 18, 0, 100) / 100 * math.sin(phase * math.pi * 2);
    final intensity =
        _v('waveIntensity', 90, 0, 100) /
        100 *
        _v('waveOpacity', 88, 0, 100) /
        100 *
        mix;
    final glowRadius = shortSide * _v('waveGlowRadius', 2.4, 0.2, 8) / 100;
    final softness = _v('waveSoftness', 70, 0, 100) / 100;
    final coreColor = _tint(_v('waveCoreColor', 0, 0, 4), core: true);
    final glowColor = _tint(_v('waveGlowColor', 0, 0, 4), core: false);
    final gradientMode = _v('waveColorGradient', 0, 0, 2).round();
    final blend = switch (_v('waveBlendMode', 2, 0, 2).round()) {
      0 => BlendMode.srcOver,
      1 => BlendMode.plus,
      _ => BlendMode.screen,
    };
    final segmentCount = 48;
    double smoothStep(double edge0, double edge1, double value) {
      final t = ((value - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
      return t * t * (3 - 2 * t);
    }

    Offset pointAt(double u, int waveIndex) {
      final localPhase = waveIndex * math.pi * 2 / count;
      final wobble =
          math.sin(
            phase * math.pi * 2 + u * frequency * math.pi * 4 + waveIndex,
          ) *
          turbulence *
          0.32;
      final waveY =
          amplitude *
              math.sin(u * frequency * math.pi * 2 + localPhase + wobble) +
          (waveIndex - (count - 1) / 2) * spacing;
      return center + axis * ((u - 0.5) * length) + normal * waveY;
    }

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var wave = 0; wave < count; wave++) {
      final waveHead = (head + wave / count) % 1;
      for (var segment = 0; segment < segmentCount; segment++) {
        final u0 = segment / segmentCount;
        final u1 = (segment + 1) / segmentCount;
        final path = Path()
          ..moveTo(pointAt(u0, wave).dx, pointAt(u0, wave).dy)
          ..lineTo(pointAt(u1, wave).dx, pointAt(u1, wave).dy);
        final alongPath = (u0 + u1) * 0.5;
        final travel = travelDirection > 0
            ? (waveHead - alongPath + 1) % 1
            : (alongPath - waveHead + 1) % 1;
        final trailProgress = travel / trailLength;
        final withinTrail =
            1 - smoothStep(trailLength * 0.94, trailLength, travel);
        final tailFade = math.exp(-trailProgress * decay);
        final edgeFade =
            smoothStep(0, 0.035, alongPath) *
            (1 - smoothStep(0.965, 1, alongPath));
        final spatialFade = math.pow(
          math.sin(alongPath * math.pi).clamp(0.0, 1.0),
          0.55,
        );
        final bodyStrength =
            edgeFade * spatialFade * (0.62 + 0.38 * withinTrail * tailFade);
        final fade = bodyStrength;
        final alpha = (fade * intensity * pulse).clamp(0.0, 1.0).toDouble();
        final tint = gradientMode == 1
            ? Color.lerp(glowColor, coreColor, trailProgress.clamp(0.0, 1.0))!
            : gradientMode == 2
            ? HSVColor.fromAHSV(
                1,
                (alongPath * frequency * 360) % 360,
                0.8,
                1,
              ).toColor()
            : Color.lerp(glowColor, coreColor, 0.42)!;
        final width = thickness * (1.25 - trailProgress.clamp(0.0, 1.0) * 0.48);
        canvas.drawPath(
          path,
          Paint()
            ..blendMode = blend
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width * 3.4
            ..color = glowColor.withValues(
              alpha: alpha * (0.35 + softness * 0.2),
            )
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              glowRadius * (0.45 + softness),
            ),
        );
        canvas.drawPath(
          path,
          Paint()
            ..blendMode = blend
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width
            ..color = tint.withValues(alpha: alpha),
        );
        canvas.drawPath(
          path,
          Paint()
            ..blendMode = blend
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width * 0.42
            ..color = Color.lerp(
              coreColor,
              Colors.white,
              0.64,
            )!.withValues(alpha: alpha * 0.82),
        );
      }
      final headPoint = pointAt(waveHead, wave);
      final headEdgeFade =
          (waveHead / 0.035).clamp(0.0, 1.0) *
          ((1 - waveHead) / 0.035).clamp(0.0, 1.0);
      canvas.drawCircle(
        headPoint,
        math.max(1.0, thickness * 1.25),
        Paint()
          ..blendMode = blend
          ..color = Color.lerp(coreColor, Colors.white, 0.42)!.withValues(
            alpha: (intensity * pulse * headEdgeFade * 0.28)
                .clamp(0.0, 1.0)
                .toDouble(),
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, glowRadius * 0.3),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WaveLoopPainter oldDelegate) =>
      oldDelegate.parameters != parameters ||
      oldDelegate.timeSeconds != timeSeconds ||
      oldDelegate.mix != mix;
}

class _OrbitLoopPainter extends CustomPainter {
  const _OrbitLoopPainter({
    required this.parameters,
    required this.timeSeconds,
    required this.mix,
  });

  final Map<String, double> parameters;
  final double timeSeconds;
  final double mix;

  double _v(String key, double fallback, double min, double max) =>
      (parameters[key] ?? fallback).clamp(min, max).toDouble();

  Color _color(double index, {required bool core}) {
    const coreColors = [
      Color(0xFFFFE8B3),
      Color(0xFFFFFFFF),
      Color(0xFFFFAD33),
      Color(0xFF4AEAFF),
      Color(0xFF4D7CFF),
    ];
    const glowColors = [
      Color(0xFFFF921F),
      Color(0xFFFF5714),
      Color(0xFF20CFFF),
      Color(0xFF315FFF),
      Color(0xFFFF35A5),
    ];
    final colors = core ? coreColors : glowColors;
    return colors[index.round().clamp(0, colors.length - 1)];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || mix <= 0) return;
    final shortSide = size.shortestSide;
    final center = Offset(
      size.width * _v('orbitCenterX', 50, 0, 100) / 100,
      size.height * _v('orbitCenterY', 50, 0, 100) / 100,
    );
    final rx = shortSide * _v('orbitRadiusX', 34, 4, 70) / 100;
    final ry = shortSide * _v('orbitRadiusY', 17, 3, 45) / 100;
    final ax = _v('orbitRotationX', 32, -75, 75) * math.pi / 180;
    final ay = _v('orbitRotationY', 8, -75, 75) * math.pi / 180;
    final az = _v('orbitRotationZ', -12, -180, 180) * math.pi / 180;
    final cx = math.cos(ax), sx = math.sin(ax);
    final cy = math.cos(ay), sy = math.sin(ay);
    final cz = math.cos(az), sz = math.sin(az);
    final bx = <double>[rx * cy * cz, rx * cy * sz, -rx * sy];
    final by = <double>[
      ry * (sx * sy * cz - cx * sz),
      ry * (sx * sy * sz + cx * cz),
      ry * sx * cy,
    ];
    final count = _v('orbitCount', 3, 1, 5).round();
    final spacing = shortSide * _v('orbitSpacing', 4, 0, 10) / 100;
    final speed = _v('orbitRotationSpeed', 0.16, 0.05, 1.5);
    final phase =
        ((timeSeconds * speed + _v('orbitPhaseOffset', 0, 0, 360) / 360) % 1) *
        math.pi *
        2;
    final direction = _v('orbitDirection', 0, 0, 1) < 0.5 ? 1.0 : -1.0;
    final trailLength = _v('orbitTrailLength', 32, 8, 95) / 100 * math.pi * 2;
    final thickness = shortSide * _v('orbitTrailThickness', 0.6, 0.1, 3) / 100;
    final decay = 0.65 + 2.95 * _v('orbitTrailDecay', 65, 0, 100) / 100;
    final coreColor = _color(_v('orbitCoreColor', 0, 0, 4), core: true);
    final glowColor = _color(_v('orbitGlowColor', 0, 0, 4), core: false);
    final coreStrength = _v('orbitCoreIntensity', 88, 0, 100) / 100 * mix;
    final glowStrength = _v('orbitGlowIntensity', 62, 0, 100) / 100 * mix;
    final pulseAmount = _v('orbitPulseAmount', 18, 0, 100) / 100;
    final pulseSpeed = _v('orbitPulseSpeed', 2, 0, 8);
    final pulse = 1 + pulseAmount * math.sin(phase * pulseSpeed);
    final perspective = _v('orbitDepthPerspective', 32, 0, 100) / 100;
    final turbulence = _v('orbitTurbulence', 8, 0, 100) / 100;
    final blend = switch (_v('orbitBlendMode', 1, 0, 2).round()) {
      0 => BlendMode.plus,
      2 => BlendMode.srcOver,
      _ => BlendMode.screen,
    };
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var orbit = 0; orbit < count; orbit++) {
      final offset = (orbit - (count - 1) / 2) * spacing;
      final orbitRx = math.max(shortSide * 0.02, rx + offset).toDouble();
      final orbitRy = math
          .max(shortSide * 0.02, ry + offset * ry / rx)
          .toDouble();
      final head = direction * (phase + orbit * math.pi * 2 / count);
      final segments = 42;
      for (var segment = 0; segment < segments; segment++) {
        final startTail = trailLength * segment / segments;
        final endTail = trailLength * (segment + 1) / segments;
        final a0 = head - direction * startTail;
        final a1 = head - direction * endTail;
        final scaleX = orbitRx / rx;
        final scaleY = orbitRy / ry;
        Offset project(double a) {
          final depth =
              bx[2] * scaleX * math.cos(a) + by[2] * scaleY * math.sin(a);
          final scale = (1 + depth / shortSide * perspective * 0.28)
              .clamp(0.68, 1.32)
              .toDouble();
          final wobble =
              math.sin(a * 5 + phase * 0.35 + orbit) *
              turbulence *
              thickness *
              0.8;
          return Offset(
            center.dx +
                (bx[0] * scaleX * math.cos(a) +
                        by[0] * scaleY * math.sin(a) +
                        wobble) *
                    scale,
            center.dy +
                (bx[1] * scaleX * math.cos(a) +
                        by[1] * scaleY * math.sin(a) +
                        wobble) *
                    scale,
          );
        }

        final path = Path()
          ..moveTo(project(a0).dx, project(a0).dy)
          ..lineTo(project(a1).dx, project(a1).dy);
        final progress = (startTail + endTail) * 0.5 / trailLength;
        final fade =
            math.exp(-progress * decay) * (1 - progress).clamp(0.0, 1.0);
        final alpha = (fade * glowStrength * pulse).clamp(0.0, 1.0).toDouble();
        final width = thickness * (1.25 - progress * 0.35);
        canvas.drawPath(
          path,
          Paint()
            ..blendMode = blend
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width * 3.2
            ..color = glowColor.withValues(alpha: alpha * 0.36)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 2.2),
        );
        canvas.drawPath(
          path,
          Paint()
            ..blendMode = blend
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width
            ..color = Color.lerp(
              glowColor,
              coreColor,
              1 - progress,
            )!.withValues(alpha: alpha),
        );
      }
      final headCenter = Offset(
        center.dx +
            bx[0] * (orbitRx / rx) * math.cos(head) +
            by[0] * (orbitRy / ry) * math.sin(head),
        center.dy +
            bx[1] * (orbitRx / rx) * math.cos(head) +
            by[1] * (orbitRy / ry) * math.sin(head),
      );
      final coreRadius = math.max(1.0, thickness * 1.5);
      canvas.drawCircle(
        headCenter,
        coreRadius * 3.6,
        Paint()
          ..blendMode = blend
          ..color = glowColor.withValues(
            alpha: (coreStrength * 0.42).clamp(0.0, 1.0).toDouble(),
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, coreRadius * 3),
      );
      canvas.drawCircle(
        headCenter,
        coreRadius,
        Paint()
          ..blendMode = blend
          ..color = Color.lerp(
            coreColor,
            Colors.white,
            0.45,
          )!.withValues(alpha: coreStrength.clamp(0.0, 1.0).toDouble()),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrbitLoopPainter oldDelegate) =>
      oldDelegate.parameters != parameters ||
      oldDelegate.timeSeconds != timeSeconds ||
      oldDelegate.mix != mix;
}

class _LightSweepPainter extends CustomPainter {
  const _LightSweepPainter({
    required this.direction,
    required this.progress,
    required this.width,
    required this.intensity,
    required this.edgeIntensity,
    required this.color,
    required this.shape,
    required this.additive,
  });

  final (double, double) direction;
  final double progress;
  final double width;
  final double intensity;
  final double edgeIntensity;
  final Color color;
  final int shape;
  final bool additive;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || progress < 0 || progress > 1 || intensity <= 0) return;
    final dx = direction.$1;
    final dy = direction.$2;
    final begin = Alignment(
      dx == 0 ? 0 : (dx > 0 ? -1 : 1),
      dy == 0 ? 0 : (dy > 0 ? -1 : 1),
    );
    final end = Alignment(-begin.x, -begin.y);
    final linearProgress = progress.clamp(0.0, 1.0).toDouble();
    final easedProgress =
        linearProgress * linearProgress * (3 - 2 * linearProgress);
    final directionLength = math.sqrt(dx * dx + dy * dy);
    final projectedFrameLength =
        (dx.abs() / directionLength) * size.width +
        (dy.abs() / directionLength) * size.height;
    final halfWidth =
        (width * 0.5 * math.min(size.width, size.height) / projectedFrameLength)
            .clamp(0.001, 0.5)
            .toDouble();
    final haloWidth = (halfWidth * 2.8).clamp(0.008, 0.48).toDouble();
    final travelPadding = halfWidth * 4.5;
    final center = -travelPadding + easedProgress * (1 + travelPadding * 2);
    final outerStart = (center - haloWidth).clamp(0.0, 1.0).toDouble();
    final innerStart = (center - halfWidth).clamp(0.0, 1.0).toDouble();
    final innerEnd = (center + halfWidth).clamp(0.0, 1.0).toDouble();
    final outerEnd = (center + haloWidth).clamp(0.0, 1.0).toDouble();
    final coreWidth = shape == 2 ? halfWidth * 0.18 : halfWidth * 0.34;
    final coreStart = (center - coreWidth).clamp(0.0, 1.0).toDouble();
    final coreEnd = (center + coreWidth).clamp(0.0, 1.0).toDouble();
    final stops = <double>[
      0,
      outerStart,
      innerStart,
      coreStart,
      center,
      coreEnd,
      innerEnd,
      outerEnd,
      1,
    ];
    // Keep stops ordered when the sweep is close to either frame edge.
    for (var i = 1; i < stops.length; i++) {
      stops[i] = math.max(stops[i], stops[i - 1]).toDouble();
    }
    final strength = intensity.clamp(0.0, 1.0).toDouble();
    final glowAlpha = strength * (shape == 0 ? 0.22 : 0.15);
    final coreAlpha = (strength * (0.25 + edgeIntensity * 0.35))
        .clamp(0.0, 0.82)
        .toDouble();
    final transparent = color.withValues(alpha: 0);
    final gradient = LinearGradient(
      begin: begin,
      end: end,
      colors: [
        transparent,
        transparent,
        color.withValues(alpha: glowAlpha),
        color.withValues(alpha: coreAlpha * 0.72),
        Color.lerp(color, Colors.white, 0.62)!.withValues(alpha: coreAlpha),
        color.withValues(alpha: coreAlpha * 0.72),
        color.withValues(alpha: glowAlpha),
        transparent,
        transparent,
      ],
      stops: stops,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..blendMode = additive ? BlendMode.plus : BlendMode.screen
        ..shader = gradient.createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _LightSweepPainter oldDelegate) =>
      oldDelegate.direction != direction ||
      oldDelegate.progress != progress ||
      oldDelegate.width != width ||
      oldDelegate.intensity != intensity ||
      oldDelegate.edgeIntensity != edgeIntensity ||
      oldDelegate.color != color ||
      oldDelegate.shape != shape ||
      oldDelegate.additive != additive;
}

class _LightRaysPainter extends CustomPainter {
  const _LightRaysPainter({
    required this.sourceX,
    required this.sourceY,
    required this.angleDegrees,
    required this.spreadDegrees,
    required this.rayCount,
    required this.rayLength,
    required this.softness,
    required this.blur,
    required this.intensity,
    required this.motion,
    required this.atmosphere,
    required this.color,
    required this.phaseCycles,
  });

  final double sourceX;
  final double sourceY;
  final double angleDegrees;
  final double spreadDegrees;
  final int rayCount;
  final double rayLength;
  final double softness;
  final double blur;
  final double intensity;
  final double motion;
  final double atmosphere;
  final Color color;
  final double phaseCycles;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || intensity <= 0) return;
    final phase = phaseCycles * math.pi * 2;
    final motionAmount = motion.clamp(0.0, 1.0).toDouble();
    final pulse = 0.94 + 0.06 * (0.5 + 0.5 * math.sin(phase));
    final alpha = (intensity * pulse).clamp(0.0, 1.0).toDouble();
    final origin = Offset(
      (sourceX + math.sin(phase) * 0.012 * motionAmount)
              .clamp(0.0, 1.0)
              .toDouble() *
          size.width,
      (sourceY + math.cos(phase * 0.73) * 0.01 * motionAmount)
              .clamp(0.0, 1.0)
              .toDouble() *
          size.height,
    );
    final baseAngle =
        angleDegrees * math.pi / 180 +
        math.sin(phase) * 0.13962634 * motionAmount;
    final halfSpread = spreadDegrees.clamp(20.0, 160.0) * math.pi / 360;
    final count = rayCount.clamp(3, 20);
    final rayDistance =
        math.sqrt(size.width * size.width + size.height * size.height) *
        rayLength.clamp(0.2, 1.0).toDouble();
    final coreColor = Color.lerp(color, const Color(0xFFFFF2D2), 0.62)!;
    final raySoftness = softness.clamp(0.1, 1.0).toDouble();
    final rayBlur = blur.clamp(0.0, 1.0).toDouble();
    final dustAmount = atmosphere.clamp(0.0, 1.0).toDouble();
    final sigma =
        size.shortestSide * (0.008 + raySoftness * 0.035 + rayBlur * 0.08);
    final stroke = size.shortestSide * (0.012 + (1 - raySoftness) * 0.02);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var index = 0; index < count; index++) {
      final t = count == 1 ? 0.5 : index / (count - 1);
      final angle = baseAngle + (t * 2 - 1) * halfSpread;
      final dustPulse =
          1 -
          dustAmount * 0.12 +
          dustAmount * 0.12 * (0.5 + 0.5 * math.sin(phase + index * 1.7));
      final rayAlpha = alpha * dustPulse;
      final endpoint =
          origin +
          Offset(math.cos(angle) * rayDistance, math.sin(angle) * rayDistance);
      final rayPaint = Paint()
        ..blendMode = BlendMode.screen
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke * (index.isEven ? 1 : 0.72)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma)
        ..shader = ui.Gradient.linear(
          origin,
          endpoint,
          [
            coreColor.withValues(alpha: rayAlpha * 0.72),
            color.withValues(alpha: rayAlpha * 0.34),
            color.withValues(alpha: rayAlpha * 0.16),
            color.withValues(alpha: 0),
          ],
          const [0.0, 0.12, 0.48, 1.0],
        );
      canvas.drawLine(origin, endpoint, rayPaint);
    }

    final glowRect = Rect.fromCircle(
      center: origin,
      radius: size.shortestSide * 0.16,
    );
    canvas.drawCircle(
      origin,
      size.shortestSide * 0.16,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          colors: [
            coreColor.withValues(alpha: alpha * 0.72),
            color.withValues(alpha: alpha * 0.18),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.32, 1],
        ).createShader(glowRect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LightRaysPainter oldDelegate) =>
      oldDelegate.sourceX != sourceX ||
      oldDelegate.sourceY != sourceY ||
      oldDelegate.angleDegrees != angleDegrees ||
      oldDelegate.spreadDegrees != spreadDegrees ||
      oldDelegate.rayCount != rayCount ||
      oldDelegate.rayLength != rayLength ||
      oldDelegate.softness != softness ||
      oldDelegate.blur != blur ||
      oldDelegate.intensity != intensity ||
      oldDelegate.motion != motion ||
      oldDelegate.atmosphere != atmosphere ||
      oldDelegate.color != color ||
      oldDelegate.phaseCycles != phaseCycles;
}

class _LightLeakPainter extends CustomPainter {
  const _LightLeakPainter({
    required this.position,
    required this.direction,
    required this.color,
    required this.intensity,
    required this.spread,
    required this.travelWidth,
    required this.movement,
    required this.softness,
    required this.phaseCycles,
  });

  final int position;
  final int direction;
  final Color color;
  final double intensity;
  final double spread;
  final double travelWidth;
  final double movement;
  final double softness;
  final double phaseCycles;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || intensity <= 0) return;
    final bounds = Offset.zero & size;
    final phase = phaseCycles * math.pi * 2;
    final pulse = 0.88 + 0.12 * (0.5 + 0.5 * math.sin(phase));
    final alpha = (intensity * pulse).clamp(0.0, 1.0).toDouble();
    final animatedSpread =
        (spread * (0.82 + 0.18 * math.sin(phase * 2) * movement))
            .clamp(0.1, 0.98)
            .toDouble();
    final offset = math.sin(phase) * movement * 0.36;

    final coreColor = Color.lerp(color, const Color(0xFFFFC98A), 0.38)!;

    void drawLayer(
      Alignment begin,
      Alignment end,
      Color tint,
      double width,
      double opacity,
    ) {
      final safeWidth = width.clamp(0.1, 0.99).toDouble();
      final softStart =
          safeWidth * (0.72 - softness.clamp(0.1, 1.0).toDouble() * 0.4);
      final gradient = LinearGradient(
        begin: begin,
        end: end,
        colors: [
          tint.withValues(alpha: alpha * opacity * 0.55),
          tint.withValues(alpha: alpha * opacity),
          tint.withValues(alpha: alpha * opacity * 0.42),
          tint.withValues(alpha: alpha * opacity * 0.04),
          tint.withValues(alpha: 0),
        ],
        stops: [0, softStart * 0.42, softStart, safeWidth, 1],
      );
      canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = gradient.createShader(bounds),
      );
    }

    void drawHotspot(Alignment center) {
      final gradient = RadialGradient(
        center: center,
        radius: 0.78,
        colors: [
          coreColor.withValues(alpha: alpha * 0.3),
          coreColor.withValues(alpha: alpha * 0.12),
          coreColor.withValues(alpha: 0),
        ],
        stops: const [0, 0.36, 1],
      );
      canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = gradient.createShader(bounds),
      );
    }

    void drawLeak(Alignment begin, Alignment end, Alignment center) {
      drawLayer(begin, end, color, animatedSpread, 0.62);
      drawLayer(begin, end, color, animatedSpread * 1.55, 0.18);
      drawLayer(begin, end, coreColor, animatedSpread * 0.52, 0.38);
      drawHotspot(center);
    }

    void drawLeft() => drawLeak(
      Alignment.centerLeft,
      Alignment.centerRight,
      Alignment(-1, offset),
    );

    void drawRight() {
      drawLeak(
        Alignment.centerRight,
        Alignment.centerLeft,
        Alignment(1, offset),
      );
    }

    void drawTop() {
      drawLeak(
        Alignment.topCenter,
        Alignment.bottomCenter,
        Alignment(offset, -1),
      );
    }

    void drawBottom() {
      drawLeak(
        Alignment.bottomCenter,
        Alignment.topCenter,
        Alignment(offset, 1),
      );
    }

    void drawTravelingGlow() {
      final reverse = direction == 1 || direction == 3;
      final center = reverse ? 1 - phaseCycles : phaseCycles;
      final widthScale = 0.45 + travelWidth.clamp(0.1, 1.0) * 1.95;
      final halfWidth = (0.24 * widthScale).clamp(0.08, 0.58).toDouble();
      final coreWidth = (0.075 * widthScale).clamp(0.025, 0.3).toDouble();
      final start = (center - halfWidth).clamp(0.0, 1.0).toDouble();
      final innerStart = (center - coreWidth).clamp(0.0, 1.0).toDouble();
      final innerEnd = (center + coreWidth).clamp(0.0, 1.0).toDouble();
      final end = (center + halfWidth).clamp(0.0, 1.0).toDouble();
      final fade =
          (phaseCycles / 0.055).clamp(0.0, 1.0) *
          ((1 - phaseCycles) / 0.055).clamp(0.0, 1.0);
      final stops = [0.0, start, innerStart, center, innerEnd, end, 1.0];
      final colors = [
        color.withValues(alpha: 0),
        color.withValues(alpha: 0),
        color.withValues(alpha: alpha * 0.22 * fade),
        coreColor.withValues(alpha: alpha * 0.9 * fade),
        color.withValues(alpha: alpha * 0.32 * fade),
        color.withValues(alpha: 0),
        color.withValues(alpha: 0),
      ];
      final horizontal = direction < 2;
      final gradient = LinearGradient(
        begin: horizontal ? Alignment.centerLeft : Alignment.topCenter,
        end: horizontal ? Alignment.centerRight : Alignment.bottomCenter,
        colors: colors,
        stops: stops,
      );
      canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = gradient.createShader(bounds),
      );
    }

    switch (position) {
      case 1:
        drawRight();
      case 2:
        drawTop();
      case 3:
        drawBottom();
      case 4:
        drawLeft();
        drawRight();
        drawTop();
        drawBottom();
      default:
        drawLeft();
    }
    drawTravelingGlow();
  }

  @override
  bool shouldRepaint(covariant _LightLeakPainter oldDelegate) =>
      oldDelegate.position != position ||
      oldDelegate.direction != direction ||
      oldDelegate.color != color ||
      oldDelegate.intensity != intensity ||
      oldDelegate.spread != spread ||
      oldDelegate.travelWidth != travelWidth ||
      oldDelegate.movement != movement ||
      oldDelegate.softness != softness ||
      oldDelegate.phaseCycles != phaseCycles;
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
