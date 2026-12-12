import '../models/clip.dart';
import '../models/media_asset.dart';
import '../models/project.dart';
import '../models/sequence.dart';
import '../models/track.dart';

import 'package:sqflite/sqflite.dart';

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

  Future<void> importTimeline({
    required Sequence sequence,
    required List<Track> tracks,
    required List<Clip> clips,
    required Map<String, Map<String, String>> clipEffects,
  }) async {
    final db = _database.database;
    await db.transaction((tx) async {
      await tx.insert('sequences', sequence.toMap());
      for (final track in tracks) {
        await tx.insert('tracks', track.toMap());
      }
      for (final clip in clips) {
        await tx.insert('clips', clip.toMap());
      }
      for (final entry in clipEffects.entries) {
        await tx.insert('clip_effects', {
          'clip_id': entry.key,
          'track_id': entry.value['trackId'],
          'preset': entry.value['preset'],
        });
      }
    });
  }

  Future<void> restoreTimeline({
    required String projectId,
    required Sequence sequence,
    required List<Track> tracks,
    required List<Clip> clips,
    required Map<String, String> effectsByClip,
  }) async {
    final db = _database.database;
    await db.transaction((tx) async {
      await tx.update(
        'projects',
        {
          'aspect_ratio': sequence.aspectRatio,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [projectId],
      );
      await tx.delete('sequences', where: 'id = ?', whereArgs: [sequence.id]);
      await tx.insert('sequences', sequence.toMap());
      for (final track in tracks) {
        await tx.insert('tracks', track.toMap());
      }
      for (final clip in clips) {
        await tx.insert('clips', clip.toMap());
      }
      final trackByClipId = {for (final clip in clips) clip.id: clip.trackId};
      for (final entry in effectsByClip.entries) {
        final trackId = trackByClipId[entry.key];
        if (trackId == null) continue;
        await tx.insert('clip_effects', {
          'clip_id': entry.key,
          'track_id': trackId,
          'preset': entry.value,
        });
      }
    });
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
        await tx.update(
          'clip_effects',
          {'track_id': clip.trackId},
          where: 'clip_id = ?',
          whereArgs: [clip.id],
        );
      }
    });
  }

  Future<void> insertClipAndShift(Clip clip, List<Clip> shiftedClips) async {
    final db = _database.database;
    await db.transaction((tx) async {
      await tx.insert('clips', clip.toMap());
      for (final shifted in shiftedClips) {
        await tx.update(
          'clips',
          {'timeline_start_us': shifted.timelineStartUs},
          where: 'id = ?',
          whereArgs: [shifted.id],
        );
      }
    });
  }

  Future<void> insertClipWithRipple({
    required Clip insertedClip,
    required List<Clip> updatedClips,
    required List<Clip> addedClips,
  }) async {
    final db = _database.database;
    await db.transaction((tx) async {
      for (final clip in updatedClips) {
        final values = clip.toMap()
          ..remove('id')
          ..remove('media_asset_id')
          ..remove('type')
          ..remove('name');
        await tx.update('clips', values, where: 'id = ?', whereArgs: [clip.id]);
      }
      await tx.insert('clips', insertedClip.toMap());
      for (final clip in addedClips) {
        await tx.insert('clips', clip.toMap());
      }
    });
  }

  Future<void> insertClip(Clip clip) async {
    await _database.database.insert('clips', clip.toMap());
  }

  Future<void> updateClipMediaAsset(String clipId, String mediaAssetId) async {
    await _database.database.update(
      'clips',
      {'media_asset_id': mediaAssetId},
      where: 'id = ?',
      whereArgs: [clipId],
    );
  }

  Future<void> insertClipAndUpdateDuration(
    Clip clip,
    String sequenceId,
    int durationUs,
  ) async {
    final db = _database.database;
    await db.transaction((tx) async {
      await tx.insert('clips', clip.toMap());
      await tx.update(
        'sequences',
        {'duration_us': durationUs},
        where: 'id = ?',
        whereArgs: [sequenceId],
      );
    });
  }

  Future<void> insertEffectClip({
    required Clip clip,
    required String preset,
    required String sequenceId,
    required int durationUs,
  }) async {
    final db = _database.database;
    await db.transaction((tx) async {
      await tx.insert('clips', clip.toMap());
      await tx.insert('clip_effects', {
        'clip_id': clip.id,
        'track_id': clip.trackId,
        'preset': preset,
      });
      await tx.update(
        'sequences',
        {'duration_us': durationUs},
        where: 'id = ?',
        whereArgs: [sequenceId],
      );
    });
  }

  Future<void> deleteClip(String clipId) async {
    await _database.database.delete(
      'clips',
      where: 'id = ?',
      whereArgs: [clipId],
    );
  }

  Future<void> saveClipAndMoves(Clip clip, List<Clip> shiftedClips) async {
    final db = _database.database;
    final values = clip.toMap()
      ..remove('id')
      ..remove('media_asset_id')
      ..remove('type')
      ..remove('name');
    await db.transaction((tx) async {
      await tx.update('clips', values, where: 'id = ?', whereArgs: [clip.id]);
      for (final shifted in shiftedClips) {
        await tx.update(
          'clips',
          {'timeline_start_us': shifted.timelineStartUs},
          where: 'id = ?',
          whereArgs: [shifted.id],
        );
      }
    });
  }

  Future<void> saveClipMovesAndDuration({
    required Clip clip,
    required List<Clip> shiftedClips,
    required String sequenceId,
    required int durationUs,
  }) async {
    final db = _database.database;
    final values = clip.toMap()
      ..remove('id')
      ..remove('media_asset_id')
      ..remove('type')
      ..remove('name');
    await db.transaction((tx) async {
      await tx.update('clips', values, where: 'id = ?', whereArgs: [clip.id]);
      for (final shifted in shiftedClips) {
        await tx.update(
          'clips',
          {'timeline_start_us': shifted.timelineStartUs},
          where: 'id = ?',
          whereArgs: [shifted.id],
        );
      }
      await tx.update(
        'sequences',
        {'duration_us': durationUs},
        where: 'id = ?',
        whereArgs: [sequenceId],
      );
    });
  }

  Future<void> splitClip(Clip firstHalf, Clip secondHalf) async {
    final db = _database.database;
    await db.transaction((tx) async {
      await tx.update(
        'clips',
        {
          'timeline_start_us': firstHalf.timelineStartUs,
          'source_in_us': firstHalf.sourceInUs,
          'source_out_us': firstHalf.sourceOutUs,
        },
        where: 'id = ?',
        whereArgs: [firstHalf.id],
      );
      await tx.insert('clips', secondHalf.toMap());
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

  Future<Map<String, String>> loadClipEffects(String sequenceId) async {
    final rows = await _database.database.rawQuery(
      'SELECT e.clip_id, e.preset FROM clip_effects e '
      'JOIN tracks t ON t.id = e.track_id WHERE t.sequence_id = ?',
      [sequenceId],
    );
    return {
      for (final row in rows)
        row['clip_id']! as String: row['preset']! as String,
    };
  }

  Future<Map<String, Map<String, String>>> loadClipEffectData(
    String sequenceId,
  ) async {
    final rows = await _database.database.rawQuery(
      'SELECT e.clip_id, e.track_id, e.preset FROM clip_effects e '
      'JOIN tracks t ON t.id = e.track_id WHERE t.sequence_id = ?',
      [sequenceId],
    );
    return {
      for (final row in rows)
        row['clip_id']! as String: {
          'trackId': row['track_id']! as String,
          'preset': row['preset']! as String,
        },
    };
  }

  Future<void> saveClipEffect({
    required String clipId,
    required String effectTrackId,
    required String preset,
  }) async {
    if (preset == 'none') {
      await _database.database.delete(
        'clip_effects',
        where: 'clip_id = ?',
        whereArgs: [clipId],
      );
      return;
    }
    await _database.database.insert('clip_effects', {
      'clip_id': clipId,
      'track_id': effectTrackId,
      'preset': preset,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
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
    final db = _database.database;
    late final Track track;
    await db.transaction((tx) async {
      final rows = await tx.query(
        'tracks',
        where: 'sequence_id = ?',
        whereArgs: [sequence.id],
        orderBy: 'sort_order ASC',
      );
      final tracks = rows.map(Track.fromMap).toList();
      final siblings = tracks.where((item) => item.type == type).toList();
      final insertionOrder = siblings.isNotEmpty
          ? siblings.last.order + 1
          : tracks
                    .where((item) => item.type.index > type.index)
                    .map((item) => item.order)
                    .firstOrNull ??
                (tracks.isEmpty ? 0 : tracks.last.order + 1);
      for (final existing in tracks.reversed) {
        if (existing.order >= insertionOrder) {
          await tx.update(
            'tracks',
            {'sort_order': existing.order + 1},
            where: 'id = ?',
            whereArgs: [existing.id],
          );
        }
      }
      final prefix = _trackPrefix(type);
      final usedNumbers = siblings
          .map(
            (item) => item.name.startsWith(prefix)
                ? int.tryParse(item.name.substring(prefix.length))
                : null,
          )
          .whereType<int>()
          .toSet();
      var nextNumber = usedNumbers.isEmpty
          ? 1
          : usedNumbers.reduce((left, right) => left > right ? left : right) +
                1;
      while (usedNumbers.contains(nextNumber)) {
        nextNumber++;
      }
      final name = '$prefix$nextNumber';
      track = Track(
        id: '${sequence.id}_${type.name}_${DateTime.now().microsecondsSinceEpoch}',
        sequenceId: sequence.id,
        name: name,
        type: type,
        order: insertionOrder,
      );
      await tx.insert('tracks', track.toMap());
    });
    return track;
  }

  String _trackPrefix(TrackType type) => switch (type) {
    TrackType.video => 'V',
    TrackType.audio => 'A',
    TrackType.text => 'T',
    TrackType.effects => 'FX',
  };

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

  Future<void> updateTrackMute(Track track, bool isMuted) async {
    await _database.database.update(
      'tracks',
      {'is_muted': isMuted ? 1 : 0},
      where: 'id = ?',
      whereArgs: [track.id],
    );
  }

  Future<void> updateTrackVisibility(Track track, bool isVisible) async {
    await _database.database.update(
      'tracks',
      {'is_visible': isVisible ? 1 : 0},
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
        final targetMediaId = clip.mediaAssetId == null
            ? null
            : mediaIdMap[clip.mediaAssetId!];
        if (targetTrackId == null ||
            (clip.mediaAssetId == null && clip.type != ClipType.text) ||
            (clip.mediaAssetId != null && targetMediaId == null)) {
          continue;
        }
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
