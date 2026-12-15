import 'package:cinerok/features/export_manager/export_manager.dart';
import 'package:cinerok/models/clip.dart';
import 'package:cinerok/models/timeline_effect.dart';
import 'package:cinerok/models/track.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final effectStack = CineRokEffectStack.encode([
    CineRokEffectInstance.create(CineRokEffectRegistry.rgbSplit, 0),
  ]);
  final clip = Clip(
    id: 'clip-1',
    trackId: 'video-1',
    mediaAssetId: 'asset-1',
    type: ClipType.video,
    name: 'sample.mp4',
    timelineStartUs: 0,
    sourceInUs: 0,
    sourceOutUs: 1_000_000,
  );

  Map<String, Object?> exportWithFxTrack(Track fxTrack) =>
      ExportManager.buildTimelinePayload(
        clips: [clip],
        tracks: [
          const Track(
            id: 'video-1',
            sequenceId: 'sequence-1',
            name: 'V1',
            type: TrackType.video,
            order: 0,
          ),
          fxTrack,
        ],
        mediaPaths: const {'asset-1': '/media/sample.mp4'},
        clipEffects: {'clip-1': effectStack},
        outputWidth: 1920,
        outputHeight: 1080,
        frameRate: 30,
        videoBitrate: 9_000_000,
      );

  test('keeps clip-attached effects when the FX track is hidden or muted', () {
    for (final track in [
      const Track(
        id: 'fx-1',
        sequenceId: 'sequence-1',
        name: 'FX1',
        type: TrackType.effects,
        order: 1,
        isVisible: false,
      ),
      const Track(
        id: 'fx-1',
        sequenceId: 'sequence-1',
        name: 'FX1',
        type: TrackType.effects,
        order: 1,
        isMuted: true,
      ),
    ]) {
      final payload = exportWithFxTrack(track);
      final clipPayload = (payload['clips'] as List).single as Map;
      expect(clipPayload['effect'], effectStack);
      expect(clipPayload['effects'], hasLength(1));
    }
  });

  test('exports clip-attached effects independently of an FX track', () {
    final payload = exportWithFxTrack(
      const Track(
        id: 'fx-1',
        sequenceId: 'sequence-1',
        name: 'FX1',
        type: TrackType.effects,
        order: 1,
      ),
    );
    final clipPayload = (payload['clips'] as List).single as Map;
    expect(clipPayload['effects'], hasLength(1));
    expect((clipPayload['effects'] as List).single['effectId'], 'FX001');
  });

  test('includes clip animations in the export payload', () {
    final animatedClip = clip.copyWith(
      animationIn: {'presetId': 'elastic_impact', 'durationUs': 600000},
      animationOut: {'presetId': 'spiral_motion', 'durationUs': 800000},
      animationLoop: {'presetId': 'rhythmic_pulse', 'durationUs': 1000000},
    );
    final payload = ExportManager.buildTimelinePayload(
      clips: [animatedClip],
      tracks: [
        const Track(
          id: 'video-1',
          sequenceId: 'sequence-1',
          name: 'V1',
          type: TrackType.video,
          order: 0,
        ),
      ],
      mediaPaths: const {'asset-1': '/media/sample.mp4'},
      clipEffects: const {},
      outputWidth: 1920,
      outputHeight: 1080,
      frameRate: 30,
      videoBitrate: 9_000_000,
    );
    final clipPayload = (payload['clips'] as List<Map<String, Object?>>).single;
    expect(clipPayload['animationIn'], animatedClip.animationIn);
    expect(clipPayload['animationOut'], animatedClip.animationOut);
    expect(clipPayload['animationLoop'], animatedClip.animationLoop);
  });
}
