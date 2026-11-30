import 'package:cinerok/features/timeline/timeline_engine.dart';
import 'package:cinerok/models/clip.dart';
import 'package:cinerok/models/track.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = TimelineEngine();

  test('converts timeline time and pixels consistently', () {
    expect(engine.timeToPixels(2500000, 180), 450);
    expect(engine.pixelsToTime(450, 180), 2500000);
  });

  test('calculates clip duration and source position', () {
    const clip = Clip(
      id: 'clip',
      trackId: 'v1',
      mediaAssetId: 'media',
      type: ClipType.video,
      name: 'clip.mp4',
      timelineStartUs: 10000000,
      sourceInUs: 2000000,
      sourceOutUs: 7000000,
    );
    expect(engine.clipDurationUs(2000000, 7000000), 5000000);
    expect(engine.timelineEndUs(clip), 15000000);
    expect(engine.sourcePositionUs(clip, 13000000), 5000000);
  });

  test('finds active clip and prevents invalid clip movement', () {
    const clip = Clip(
      id: 'clip',
      trackId: 'v1',
      mediaAssetId: 'media',
      type: ClipType.video,
      name: 'clip.mp4',
      timelineStartUs: 0,
      sourceInUs: 0,
      sourceOutUs: 5000000,
    );
    expect(engine.activeClip([clip], 2500000)?.id, 'clip');
    const track = Track(
      id: 'v1',
      sequenceId: 'sequence',
      name: 'V1',
      type: TrackType.video,
      order: 0,
      isLocked: true,
    );
    expect(
      engine.canMoveClip(
        clip: clip,
        destinationTrack: track,
        newStartUs: 1000000,
        trackClips: [clip],
      ),
      isFalse,
    );
  });

  test('snaps to playhead within tolerance', () {
    const playhead = 2020000;
    final snapped = engine.snapTimeUs(
      2000000,
      playhead,
      const [],
      180,
      true,
    );
    expect(snapped, playhead);
  });
}
