import 'package:cinerok/models/media_asset.dart';
import 'package:cinerok/models/clip.dart';
import 'package:cinerok/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clip animation configuration persists across database maps', () {
    const clip = Clip(
      id: 'clip-1',
      trackId: 'video-1',
      mediaAssetId: 'asset-1',
      type: ClipType.video,
      name: 'sample.mp4',
      timelineStartUs: 1000000,
      sourceInUs: 200000,
      sourceOutUs: 3200000,
      animationIn: {'presetId': 'elastic_impact', 'durationUs': 600000},
      animationOut: {'presetId': 'spiral_motion', 'durationUs': 800000},
      animationLoop: {'presetId': 'rhythmic_pulse', 'durationUs': 1000000},
    );

    final restored = Clip.fromMap(clip.toMap());

    expect(restored.animationIn, clip.animationIn);
    expect(restored.animationOut, clip.animationOut);
    expect(restored.animationLoop, clip.animationLoop);
  });

  group('MediaType', () {
    test('recognizes supported video, image, and audio extensions', () {
      expect(MediaType.fromExtension('.MP4'), MediaType.video);
      expect(MediaType.fromExtension('jpeg'), MediaType.image);
      expect(MediaType.fromExtension('.m4a'), MediaType.audio);
    });

    test('rejects unknown extensions', () {
      expect(() => MediaType.fromExtension('.txt'), throwsArgumentError);
    });
  });

  test(
    'project persistence round trip retains metadata and media ordering',
    () {
      final timestamp = DateTime(2026, 11, 29, 12);
      final assets = [
        const MediaAsset(
          id: 'media-1',
          projectId: 'project-1',
          path: '/local/first.mp4',
          name: 'first.mp4',
          type: MediaType.video,
          order: 0,
          durationMs: 65000,
        ),
        const MediaAsset(
          id: 'media-2',
          projectId: 'project-1',
          path: '/local/song.mp3',
          name: 'song.mp3',
          type: MediaType.audio,
          order: 1,
        ),
      ];
      final project = Project(
        id: 'project-1',
        name: 'Travel film',
        createdAt: timestamp,
        updatedAt: timestamp,
        durationMs: 65000,
        thumbnailPath: '/local/thumb.jpg',
        media: assets,
      );

      final restored = Project.fromMap(project.toMap(), media: assets);

      expect(restored.id, project.id);
      expect(restored.name, project.name);
      expect(restored.createdAt, timestamp);
      expect(restored.updatedAt, timestamp);
      expect(restored.durationLabel, '1:05');
      expect(restored.thumbnailPath, project.thumbnailPath);
      expect(restored.media.map((asset) => asset.order), [0, 1]);
    },
  );
}
