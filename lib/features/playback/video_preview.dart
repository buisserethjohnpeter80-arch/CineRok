import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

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
    required this.effectPresetForClip,
    this.previewResolutionDivisor = 1,
    this.effectPreset = 'none',
    super.key,
  });

  final CineRokPlaybackController controller;
  final String projectAspectRatio;
  final List<Clip> projectClips;
  final List<MediaAsset> media;
  final ThumbnailService thumbnailService;
  final String Function(String?) effectPresetForClip;
  final String effectPreset;
  final int previewResolutionDivisor;

  @override
  Widget build(BuildContext context) {
    final clip = controller.clipAt(controller.playheadUs);
    final asset = clip == null ? null : controller.assetForClip(clip);
    final active = controller.activeController;
    final effectStack = CineRokEffectStack.decode(effectPreset);
    final useNativePreview =
        (Platform.isAndroid || Platform.isIOS) &&
        asset != null &&
        (clip?.type == ClipType.video ||
            (clip?.type == ClipType.image &&
                (effectStack.isNotEmpty || previewResolutionDivisor > 1)));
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
                    previewResolutionDivisor: previewResolutionDivisor,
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
                      effects: CineRokEffectStack.decode(
                        effectPresetForClip(textClip.id),
                      ),
                      clipTimeSeconds:
                          (controller.playheadUs - textClip.timelineStartUs) /
                          1000000,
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
        case 'FX001':
          final motion = _textRgbMotion(
            mode: value('mode', 0).round().clamp(0, 7),
            time: clipTimeSeconds,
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
          final intensity =
              value('intensity', 35).clamp(0, 100).toDouble() / 100;
          final frequency = value('frequency', 8).clamp(1, 30).toDouble();
          final seed = value('seed', 1).round();
          final step = (clipTimeSeconds * frequency).floor();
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
                offset: Offset(shift.toDouble(), 0),
                child: Opacity(
                  opacity: intensity * effect.mix * 0.35,
                  child: textLayer(style.copyWith(colorValue: 0xFF50D9FF)),
                ),
              ),
              result,
            ],
          );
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
