import 'dart:math' as math;

import '../../models/clip.dart';

const _knownAnimationPresets = {
  'elastic_impact',
  'cinematic_drift',
  'gravity_drop',
  'magnetic_snap',
  'liquid_motion',
  'perspective_3d',
  'rhythmic_pulse',
  'spiral_motion',
};

class ClipAnimationVisual {
  const ClipAnimationVisual({
    this.dx = 0,
    this.dy = 0,
    this.scale = 1,
    this.rotation = 0,
    this.opacity = 1,
  });

  final double dx;
  final double dy;
  final double scale;
  final double rotation;
  final double opacity;
}

ClipAnimationVisual evaluateClipAnimation(Clip? clip, int playheadUs) {
  if (clip == null ||
      clip.type == ClipType.audio ||
      clip.type == ClipType.effect) {
    return const ClipAnimationVisual();
  }

  final localUs = playheadUs - clip.timelineStartUs;
  final clipDurationUs = clip.timelineDurationUs;
  if (clipDurationUs <= 0 || localUs < 0 || localUs > clipDurationUs) {
    return const ClipAnimationVisual();
  }

  final (inDurationUs, outDurationUs) = _resolveBoundaryDurations(
    clip.animationIn,
    clip.animationOut,
    clipDurationUs,
  );
  var dx = 0.0;
  var dy = 0.0;
  var scale = 1.0;
  var rotation = 0.0;
  var opacity = 1.0;

  final inAnimation = _evaluateEntranceExit(
    clip.animationIn,
    localUs,
    clipDurationUs,
    inDurationUs,
    isIn: true,
  );
  if (inAnimation != null) {
    dx += inAnimation.dx;
    dy += inAnimation.dy;
    scale *= inAnimation.scale;
    rotation += inAnimation.rotation;
    opacity *= inAnimation.opacity;
  }

  final outAnimation = _evaluateEntranceExit(
    clip.animationOut,
    localUs,
    clipDurationUs,
    outDurationUs,
    isIn: false,
  );
  if (outAnimation != null) {
    dx += outAnimation.dx;
    dy += outAnimation.dy;
    scale *= outAnimation.scale;
    rotation += outAnimation.rotation;
    opacity *= outAnimation.opacity;
  }

  final loopAnimation = _evaluateLoop(clip.animationLoop, localUs);
  if (loopAnimation != null) {
    dx += loopAnimation.dx;
    dy += loopAnimation.dy;
    scale *= loopAnimation.scale;
    rotation += loopAnimation.rotation;
  }

  return ClipAnimationVisual(
    dx: dx,
    dy: dy,
    scale: scale,
    rotation: rotation,
    opacity: opacity.clamp(0.0, 1.0).toDouble(),
  );
}

int _configuredDuration(Map<String, Object?>? animation) {
  final id = animation?['presetId'] as String?;
  final durationUs = (animation?['durationUs'] as num?)?.toInt() ?? 600000;
  return id == null || !_knownAnimationPresets.contains(id) || durationUs <= 0
      ? 0
      : durationUs;
}

(int, int) _resolveBoundaryDurations(
  Map<String, Object?>? animationIn,
  Map<String, Object?>? animationOut,
  int clipDurationUs,
) {
  final inDurationUs = _configuredDuration(animationIn);
  final outDurationUs = _configuredDuration(animationOut);
  final requestedUs = inDurationUs + outDurationUs;
  if (requestedUs <= clipDurationUs || requestedUs == 0) {
    return (inDurationUs, outDurationUs);
  }
  final resolvedInUs = (inDurationUs * clipDurationUs / requestedUs)
      .round()
      .clamp(0, clipDurationUs)
      .toInt();
  return (resolvedInUs, clipDurationUs - resolvedInUs);
}

ClipAnimationVisual? _evaluateEntranceExit(
  Map<String, Object?>? animation,
  int localUs,
  int clipDurationUs,
  int durationUs, {
  required bool isIn,
}) {
  final id = animation?['presetId'] as String?;
  if (id == null || !_knownAnimationPresets.contains(id) || durationUs <= 0) {
    return null;
  }

  final elapsedUs = isIn ? localUs : localUs - (clipDurationUs - durationUs);
  if (elapsedUs < 0 || elapsedUs > durationUs) return null;

  final p = (elapsedUs / durationUs).clamp(0.0, 1.0).toDouble();
  final eased = p * p * (3 - 2 * p);
  var scale = 1.0;
  var dx = 0.0;
  var dy = 0.0;
  var rotation = 0.0;
  var opacity = 1.0;

  switch (id) {
    case 'elastic_impact':
      final bounce = math.exp(-7 * p) * math.sin(p * math.pi * 5);
      scale = isIn
          ? 0.88 + 0.12 * eased + 0.045 * bounce
          : 1 - 0.12 * eased + 0.025 * bounce;
      opacity = isIn ? eased : 1 - eased;
    case 'cinematic_drift':
      dx = isIn ? (1 - eased) * 0.075 : -eased * 0.075;
      scale = isIn ? 1.04 - 0.04 * eased : 1 + 0.025 * eased;
      rotation = isIn ? (1 - eased) * 0.025 : -eased * 0.025;
      opacity = isIn ? eased : 1 - eased;
    case 'gravity_drop':
      dy = isIn ? -(1 - eased) * 0.12 : eased * 0.12;
      scale = isIn
          ? 1 - 0.025 * math.sin(p * math.pi)
          : 1 + 0.015 * math.sin(p * math.pi);
      opacity = isIn ? eased : 1 - eased;
    case 'magnetic_snap':
      final overshoot = math.exp(-8 * p) * math.sin(p * math.pi * 3);
      dx = isIn
          ? (1 - eased) * 0.09 + overshoot * 0.018
          : -eased * 0.09 - overshoot * 0.018;
      scale = isIn
          ? 0.94 + 0.06 * eased + overshoot * 0.025
          : 1 - 0.06 * eased + overshoot * 0.02;
      opacity = isIn ? eased : 1 - eased;
    case 'liquid_motion':
      final wave = math.sin(p * math.pi * 2) * math.sin(p * math.pi);
      scale = 1 + wave * 0.035;
      dx = wave * 0.018;
      dy = -wave * 0.014;
      opacity = isIn ? eased : 1 - eased;
    case 'perspective_3d':
      rotation = isIn ? -(1 - eased) * 0.12 : eased * 0.12;
      scale = isIn ? 0.92 + 0.08 * eased : 1 - 0.08 * eased;
      opacity = isIn ? eased : 1 - eased;
    case 'rhythmic_pulse':
      scale = 1 + 0.025 * math.sin(p * math.pi * 2) * math.sin(p * math.pi);
      opacity = isIn ? eased : 1 - eased;
    case 'spiral_motion':
      rotation = isIn ? -(1 - eased) * math.pi * 0.5 : eased * math.pi * 0.5;
      scale = isIn ? 0.88 + 0.12 * eased : 1 - 0.12 * eased;
      dx = isIn
          ? (1 - eased) * 0.065 * math.cos(p * math.pi * 2)
          : -eased * 0.065 * math.cos(p * math.pi * 2);
      dy = isIn
          ? (1 - eased) * 0.065 * math.sin(p * math.pi * 2)
          : eased * 0.065 * math.sin(p * math.pi * 2);
      opacity = isIn ? eased : 1 - eased;
  }

  return ClipAnimationVisual(
    dx: dx,
    dy: dy,
    scale: scale,
    rotation: rotation,
    opacity: opacity.clamp(0.0, 1.0).toDouble(),
  );
}

ClipAnimationVisual? _evaluateLoop(Map<String, Object?>? loop, int localUs) {
  final loopId = loop?['presetId'] as String?;
  final cycleUs = (loop?['durationUs'] as num?)?.toInt() ?? 1000000;
  if (loopId == null || cycleUs <= 0) return null;

  final p = ((localUs % cycleUs) / cycleUs).toDouble();
  final wave = math.sin(p * math.pi * 2);
  switch (loopId) {
    case 'elastic_impact':
      final bounce = math.exp(-5 * p) * math.sin(p * math.pi * 4);
      return ClipAnimationVisual(scale: 1 + 0.08 * bounce);
    case 'cinematic_drift':
      return ClipAnimationVisual(
        dx: wave * 0.06,
        scale: 1.04 + wave * 0.025,
        rotation: wave * 0.015,
      );
    case 'gravity_drop':
      return ClipAnimationVisual(
        dy: wave * 0.06,
        scale: 1 + math.cos(p * math.pi * 2) * 0.025,
      );
    case 'magnetic_snap':
      return ClipAnimationVisual(
        dx: wave * 0.035,
        scale: 1 + (1 - math.cos(p * math.pi * 2)) * 0.04,
      );
    case 'liquid_motion':
      return ClipAnimationVisual(
        dx: wave * 0.025,
        dy: math.cos(p * math.pi * 2) * 0.02,
        scale: 1 + wave * 0.06,
      );
    case 'perspective_3d':
      return ClipAnimationVisual(
        rotation: wave * 0.12,
        scale: 1.02 + math.cos(p * math.pi * 2) * 0.02,
      );
    case 'rhythmic_pulse':
      return ClipAnimationVisual(
        scale: 1 + math.pow(math.max(0, wave), 3) * 0.09,
      );
    case 'spiral_motion':
      return ClipAnimationVisual(
        dx: wave * 0.04,
        dy: math.cos(p * math.pi * 2) * 0.04,
        rotation: p * math.pi * 2,
      );
  }
  return null;
}
