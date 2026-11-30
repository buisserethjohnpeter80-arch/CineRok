import '../models/clip.dart';
import '../models/media_asset.dart';
import '../models/project.dart';
import '../models/sequence.dart';
import '../models/track.dart';
import 'project_database.dart';

class TimelineData {
  const TimelineData({
    required this.sequence,
    required this.tracks,
    required this.clips,
  });

  final Sequence sequence;
  final List<Track> tracks;
  final List<Clip> clips;
}

class TimelineRepository {
  const TimelineRepository(this._database);

  final ProjectDatabase _database;

  Future<TimelineData?> load(String projectId) async {
    final db = _database.database;
    final sequenceRows = await db.query(
      'sequences',
      where: 'project_id = ?',
      whereArgs: [projectId],
    );
    if (sequenceRows.isEmpty) return null;
    final sequence = Sequence.fromMap(sequenceRows.single);
    final trackRows = await db.query(
      'tracks',
      where: 'sequence_id = ?',
      whereArgs: [sequence.id],
      orderBy: 'sort_order ASC',
    );
    final tracks = trackRows.map(Track.fromMap).toList(growable: false);
    final clips = <Clip>[];
    for (final track in tracks) {
      final clipRows = await db.query(
        'clips',
        where: 'track_id = ?',
        whereArgs: [track.id],
        orderBy: 'timeline_start_us ASC',
      );
      clips.addAll(clipRows.map(Clip.fromMap));
    }
    return TimelineData(sequence: sequence, tracks: tracks, clips: clips);
  }

  Future<TimelineData> createInitial(Project project) async {
    final db = _database.database;
    final sequenceId = '${project.id}_sequence';
    final videoTrackId = '${project.id}_v1';
    final audioTrackId = '${project.id}_a1';
    final tracks = <Track>[
      Track(
        id: videoTrackId,
        sequenceId: sequenceId,
        name: 'V1',
        type: TrackType.video,
        order: 0,
      ),
      Track(
        id: audioTrackId,
        sequenceId: sequenceId,
        name: 'A1',
        type: TrackType.audio,
        order: 1,
      ),
    ];
    final clips = <Clip>[];
    var visualStartUs = 0;
    var audioStartUs = 0;
    var hasUnknownDuration = false;

    await db.transaction((tx) async {
      await tx.insert('sequences', {
        'id': sequenceId,
        'project_id': project.id,
        'duration_us': 0,
        'aspect_ratio': project.aspectRatio,
        'frame_rate': 30,
      });
      for (final track in tracks) {
        await tx.insert('tracks', track.toMap());
      }

      for (final asset in project.media) {
        if (asset.type == MediaType.video) {
          final durationUs = (asset.durationMs ?? 0) * 1000;
          if (durationUs <= 0) {
            hasUnknownDuration = true;
            continue;
          }
          clips.add(
            Clip(
              id: '${asset.id}_clip',
              trackId: videoTrackId,
              mediaAssetId: asset.id,
              type: ClipType.video,
              name: asset.name,
              timelineStartUs: visualStartUs,
              sourceInUs: 0,
              sourceOutUs: durationUs,
            ),
          );
          visualStartUs += durationUs;
        } else if (asset.type == MediaType.image) {
          const durationUs = 3000000;
          clips.add(
            Clip(
              id: '${asset.id}_clip',
              trackId: videoTrackId,
              mediaAssetId: asset.id,
              type: ClipType.image,
              name: asset.name,
              timelineStartUs: visualStartUs,
              sourceInUs: 0,
              sourceOutUs: durationUs,
            ),
          );
          visualStartUs += durationUs;
        } else if (asset.type == MediaType.audio) {
          final durationUs = (asset.durationMs ?? 0) * 1000;
          if (durationUs <= 0) {
            hasUnknownDuration = true;
            continue;
          }
          clips.add(
            Clip(
              id: '${asset.id}_clip',
              trackId: audioTrackId,
              mediaAssetId: asset.id,
              type: ClipType.audio,
              name: asset.name,
              timelineStartUs: audioStartUs,
              sourceInUs: 0,
              sourceOutUs: durationUs,
            ),
          );
          audioStartUs += durationUs;
        }
      }
      for (final clip in clips) {
        await tx.insert('clips', clip.toMap());
      }
      final durationUs = clips.fold<int>(
        0,
        (maxEnd, clip) =>
            clip.timelineEndUs > maxEnd ? clip.timelineEndUs : maxEnd,
      );
      await tx.update(
        'sequences',
        {'duration_us': durationUs},
        where: 'id = ?',
        whereArgs: [sequenceId],
      );
    });

    if (hasUnknownDuration) {
      // Unknown durations remain in project.media but are marked by omission.
    }
    final sequence = Sequence(
      id: sequenceId,
      projectId: project.id,
      durationUs: clips.fold<int>(
        0,
        (end, clip) => clip.timelineEndUs > end ? clip.timelineEndUs : end,
      ),
      aspectRatio: project.aspectRatio,
    );
    return TimelineData(sequence: sequence, tracks: tracks, clips: clips);
  }

  Future<void> saveMoves(List<Clip> clips) async {
    final db = _database.database;
    await db.transaction((tx) async {
      for (final clip in clips) {
        await tx.update(
          'clips',
          {'track_id': clip.trackId, 'timeline_start_us': clip.timelineStartUs},
          where: 'id = ?',
          whereArgs: [clip.id],
        );
      }
    });
  }

  Future<void> saveDuration(String sequenceId, int durationUs) async {
    await _database.database.update(
      'sequences',
      {'duration_us': durationUs},
      where: 'id = ?',
      whereArgs: [sequenceId],
    );
  }

  Future<void> saveAspectRatio(
    String projectId,
    String sequenceId,
    String aspectRatio,
  ) async {
    await _database.database.transaction((tx) async {
      await tx.update(
        'projects',
        {
          'aspect_ratio': aspectRatio,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [projectId],
      );
      await tx.update(
        'sequences',
        {'aspect_ratio': aspectRatio},
        where: 'id = ?',
        whereArgs: [sequenceId],
      );
    });
  }

  Future<void> savePlayhead(String projectId, int playheadUs) async {
    await _database.database.update(
      'projects',
      {'playhead_us': playheadUs},
      where: 'id = ?',
      whereArgs: [projectId],
    );
  }

  Future<Track> addTrack(Sequence sequence, TrackType type) async {
    final tracks = await _database.database.query(
      'tracks',
      where: 'sequence_id = ?',
      whereArgs: [sequence.id],
      orderBy: 'sort_order DESC',
      limit: 1,
    );
    final order = tracks.isEmpty
        ? 0
        : ((tracks.single['sort_order']! as int) + 1);
    final prefix = type == TrackType.video ? 'V' : 'A';
    final count = order + 1;
    final track = Track(
      id: '${sequence.id}_${type.name}_$count',
      sequenceId: sequence.id,
      name: '$prefix$count',
      type: type,
      order: order,
    );
    await _database.database.insert('tracks', track.toMap());
    return track;
  }

  Future<void> renameTrack(Track track, String name) async {
    await _database.database.update(
      'tracks',
      {'name': name},
      where: 'id = ?',
      whereArgs: [track.id],
    );
  }

  Future<void> updateTrackLock(Track track, bool isLocked) async {
    await _database.database.update(
      'tracks',
      {'is_locked': isLocked ? 1 : 0},
      where: 'id = ?',
      whereArgs: [track.id],
    );
  }

  Future<void> deleteTrack(Track track) async {
    await _database.database.delete(
      'tracks',
      where: 'id = ?',
      whereArgs: [track.id],
    );
  }

  Future<void> duplicate(Project sourceProject, Project target) async {
    final source = await load(sourceProject.id);
    if (source == null) {
      await createInitial(target);
      return;
    }
    final db = _database.database;
    final sequenceId = '${target.id}_sequence';
    final trackIdMap = <String, String>{};
    final mediaIdMap = <String, String>{};
    for (final sourceAsset in sourceProject.media) {
      MediaAsset? match;
      for (final targetAsset in target.media) {
        if (targetAsset.order == sourceAsset.order) {
          match = targetAsset;
          break;
        }
      }
      if (match != null) mediaIdMap[sourceAsset.id] = match.id;
    }
    await db.transaction((tx) async {
      await tx.insert('sequences', {
        'id': sequenceId,
        'project_id': target.id,
        'duration_us': source.sequence.durationUs,
        'aspect_ratio': source.sequence.aspectRatio,
        'frame_rate': source.sequence.frameRate,
      });
      for (final track in source.tracks) {
        final copiedTrackId = '${target.id}_${track.id.hashCode.abs()}';
        trackIdMap[track.id] = copiedTrackId;
        await tx.insert('tracks', {
          ...track.toMap(),
          'id': copiedTrackId,
          'sequence_id': sequenceId,
        });
      }
      for (final clip in source.clips) {
        final targetTrackId = trackIdMap[clip.trackId];
        final targetMediaId = mediaIdMap[clip.mediaAssetId];
        if (targetTrackId == null || targetMediaId == null) continue;
        await tx.insert('clips', {
          ...clip.toMap(),
          'id': '${target.id}_${clip.id.hashCode.abs()}',
          'track_id': targetTrackId,
          'media_asset_id': targetMediaId,
        });
      }
    });
  }
}
