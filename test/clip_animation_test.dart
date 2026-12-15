import 'package:cinerok/features/playback/clip_animation.dart';
import 'package:cinerok/models/clip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const presetIds = [
    'elastic_impact',
    'cinematic_drift',
    'gravity_drop',
    'magnetic_snap',
    'liquid_motion',
    'perspective_3d',
    'rhythmic_pulse',
    'spiral_motion',
  ];

  Clip clipWith({
    Map<String, Object?>? animationIn,
    Map<String, Object?>? animationOut,
    Map<String, Object?>? animationLoop,
    double speed = 1,
    int timelineStartUs = 2000000,
    int sourceInUs = 0,
    int sourceOutUs = 8000000,
  }) {
    return Clip(
      id: 'clip',
      trackId: 'video',
      mediaAssetId: 'media',
      type: ClipType.video,
      name: 'clip.mp4',
      timelineStartUs: timelineStartUs,
      sourceInUs: sourceInUs,
      sourceOutUs: sourceOutUs,
      speed: speed,
      animationIn: animationIn,
      animationOut: animationOut,
      animationLoop: animationLoop,
    );
  }

  test('evaluates all presets at clip start, middle, and end', () {
    for (final presetId in presetIds) {
      final clip = clipWith(
        animationIn: {'presetId': presetId, 'durationUs': 1000000},
        animationOut: {'presetId': presetId, 'durationUs': 1000000},
        animationLoop: {'presetId': presetId, 'durationUs': 1000000},
      );

      for (final playheadUs in const [2000000, 5000000, 10000000]) {
        final visual = evaluateClipAnimation(clip, playheadUs);
        expect(
          visual.dx.isFinite,
          isTrue,
          reason: '$presetId at $playheadUs dx',
        );
        expect(
          visual.dy.isFinite,
          isTrue,
          reason: '$presetId at $playheadUs dy',
        );
        expect(
          visual.scale.isFinite,
          isTrue,
          reason: '$presetId at $playheadUs scale',
        );
        expect(
          visual.rotation.isFinite,
          isTrue,
          reason: '$presetId at $playheadUs rotation',
        );
        expect(
          visual.opacity,
          inInclusiveRange(0, 1),
          reason: '$presetId at $playheadUs opacity',
        );
      }
    }
  });

  test('entrance animations settle back to a neutral transform', () {
    for (final presetId in presetIds) {
      final clip = clipWith(
        animationIn: {'presetId': presetId, 'durationUs': 1000000},
      );
      final settled = evaluateClipAnimation(
        clip,
        clip.timelineStartUs + 1000000,
      );

      expect(settled.dx, closeTo(0, 1e-9), reason: presetId);
      expect(settled.dy, closeTo(0, 1e-9), reason: presetId);
      expect(settled.scale, closeTo(1, 1e-9), reason: presetId);
      expect(settled.rotation, closeTo(0, 1e-9), reason: presetId);
      expect(settled.opacity, closeTo(1, 1e-9), reason: presetId);
    }
  });

  test('treats clip start and clip end as exact local boundaries', () {
    for (final speed in const [0.5, 1.0, 2.0, 4.0]) {
      final clip = clipWith(
        speed: speed,
        sourceInUs: 1000000,
        sourceOutUs: 9000000,
        animationIn: {'presetId': 'elastic_impact', 'durationUs': 500000},
        animationOut: {'presetId': 'spiral_motion', 'durationUs': 500000},
        animationLoop: {'presetId': 'rhythmic_pulse', 'durationUs': 800000},
      );
      final durationUs = clip.timelineDurationUs;

      final atStart = evaluateClipAnimation(clip, clip.timelineStartUs);
      final atMiddle = evaluateClipAnimation(
        clip,
        clip.timelineStartUs + durationUs ~/ 2,
      );
      final atEnd = evaluateClipAnimation(clip, clip.timelineEndUs);

      expect(atStart.dx.isFinite, isTrue);
      expect(atStart.scale.isFinite, isTrue);
      expect(atMiddle.rotation.isFinite, isTrue);
      expect(atEnd.opacity, inInclusiveRange(0, 1));
      expect(clip.timelineDurationUs, ((8000000 / speed).round()));
    }
  });

  test('supports reversed and normal clip speeds consistently', () {
    for (final speed in const [0.25, 0.5, 1.0, 2.0, 4.0]) {
      final clip = clipWith(
        speed: speed,
        animationIn: {'presetId': 'cinematic_drift', 'durationUs': 600000},
      );

      final localStart = evaluateClipAnimation(clip, clip.timelineStartUs);
      final localMiddle = evaluateClipAnimation(
        clip,
        clip.timelineStartUs + clip.timelineDurationUs ~/ 2,
      );
      final localEnd = evaluateClipAnimation(clip, clip.timelineEndUs);

      expect(localStart.dx.isFinite, isTrue);
      expect(localMiddle.scale.isFinite, isTrue);
      expect(localEnd.scale.isFinite, isTrue);
      expect(
        clip.timelineEndUs,
        clip.timelineStartUs + ((8000000 / speed).round()),
      );
    }
  });

  test('uses clip-local timeline time for entrance animations', () {
    for (final presetId in presetIds) {
      final clip = clipWith(
        animationIn: {'presetId': presetId, 'durationUs': 1000000},
      );

      final before = evaluateClipAnimation(clip, 1000000);
      final start = evaluateClipAnimation(clip, 2000000);
      final middle = evaluateClipAnimation(clip, 2500000);
      final end = evaluateClipAnimation(clip, 3000000);

      expect(before.scale, 1);
      expect(start.opacity, lessThanOrEqualTo(1));
      expect(middle.scale.isFinite, isTrue);
      expect(end.scale.isFinite, isTrue);
    }
  });

  test('uses remaining clip time for exit animations', () {
    for (final presetId in presetIds) {
      final clip = clipWith(
        animationOut: {'presetId': presetId, 'durationUs': 1000000},
      );
      final exitStartUs = clip.timelineEndUs - 1000000;
      final atExitStart = evaluateClipAnimation(clip, exitStartUs);
      final duringExit = evaluateClipAnimation(clip, exitStartUs + 500000);
      final atClipEnd = evaluateClipAnimation(clip, clip.timelineEndUs);
      final outside = evaluateClipAnimation(clip, clip.timelineEndUs + 1);

      expect(atExitStart.scale, closeTo(1, 1e-9), reason: presetId);
      expect(atExitStart.dx, closeTo(0, 1e-9), reason: presetId);
      expect(atExitStart.opacity, closeTo(1, 1e-9), reason: presetId);
      expect(duringExit.opacity, inInclusiveRange(0, 1), reason: presetId);
      expect(atClipEnd.opacity, closeTo(0, 1e-9), reason: presetId);
      expect(outside.scale, 1, reason: presetId);
      expect(outside.opacity, 1, reason: presetId);
    }
  });

  test('fits entrance and exit durations to short clips without overlap', () {
    final clip = clipWith(
      sourceOutUs: 1000000,
      animationIn: {'presetId': 'gravity_drop', 'durationUs': 2000000},
      animationOut: {'presetId': 'gravity_drop', 'durationUs': 2000000},
    );

    final midpoint = evaluateClipAnimation(
      clip,
      clip.timelineStartUs + clip.timelineDurationUs ~/ 2,
    );

    expect(midpoint.dx, 0);
    expect(midpoint.dy, closeTo(0, 1e-9));
    expect(midpoint.scale, closeTo(1, 1e-9));
    expect(midpoint.opacity, closeTo(1, 1e-9));
  });

  test('supports every preset as a clip loop', () {
    for (final presetId in presetIds) {
      final clip = clipWith(
        animationLoop: {'presetId': presetId, 'durationUs': 1000000},
      );

      final first = evaluateClipAnimation(clip, 2000000);
      final middle = evaluateClipAnimation(clip, 2500000);

      expect(first.scale.isFinite, isTrue);
      expect(first.rotation.isFinite, isTrue);
      expect(middle.dx.isFinite, isTrue);
      expect(middle.dy.isFinite, isTrue);
    }
  });

  test('combines loop and entrance transforms instead of replacing them', () {
    final clip = clipWith(
      animationIn: {'presetId': 'cinematic_drift', 'durationUs': 1000000},
      animationLoop: {'presetId': 'liquid_motion', 'durationUs': 1000000},
    );

    final combined = evaluateClipAnimation(clip, 2500000);

    expect(combined.dx, isNot(0));
    expect(combined.scale, isNot(1));
  });

  test('ignores invalid and audio-only animation configurations', () {
    final invalidLoop = clipWith(
      animationLoop: {'presetId': 'spiral_motion', 'durationUs': 0},
    );
    expect(evaluateClipAnimation(invalidLoop, 2500000).scale, 1);

    final invalidEntrance = clipWith(
      animationIn: {'presetId': 'elastic_impact', 'durationUs': 0},
      animationOut: {'presetId': '', 'durationUs': 600000},
    );
    expect(evaluateClipAnimation(invalidEntrance, 2500000).scale, 1);
    expect(evaluateClipAnimation(invalidEntrance, 2500000).opacity, 1);

    final unknownPreset = clipWith(
      animationIn: {'presetId': 'unknown', 'durationUs': 600000},
      animationOut: {'presetId': 'gravity_drop', 'durationUs': 600000},
    );
    final knownOutStart = evaluateClipAnimation(
      unknownPreset,
      unknownPreset.timelineEndUs - 600000,
    );
    expect(knownOutStart.opacity, 1);

    const audio = Clip(
      id: 'audio',
      trackId: 'audio',
      mediaAssetId: 'media',
      type: ClipType.audio,
      name: 'audio.mp3',
      timelineStartUs: 0,
      sourceInUs: 0,
      sourceOutUs: 5000000,
      animationLoop: {'presetId': 'rhythmic_pulse', 'durationUs': 1000000},
    );
    expect(evaluateClipAnimation(audio, 2500000).scale, 1);
  });
}
