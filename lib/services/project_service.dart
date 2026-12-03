import 'dart:io';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../features/media_selector/selected_media.dart';
import '../models/media_asset.dart';
import '../models/clip.dart';
import '../models/project.dart';
import '../models/sequence.dart';
import '../models/track.dart';
import 'project_repository.dart';
import 'timeline_repository.dart';

class ProjectService {
  const ProjectService(this._repository, {this.timelineRepository});

  final ProjectRepository _repository;
  final TimelineRepository? timelineRepository;
  static const MethodChannel _projectTransferChannel = MethodChannel(
    'cinerok/project_transfer',
  );

  Future<List<Project>> getProjects() => _repository.getProjects();

  Future<Project?> getProject(String id) => _repository.getProject(id);

  Future<void> shareProject(String projectId) async {
    if (timelineRepository == null) {
      throw StateError('Project timelines are unavailable.');
    }
    final project = await _repository.getProject(projectId);
    final timeline = await timelineRepository?.load(projectId);
    if (project == null || timeline == null) {
      throw StateError('Project timeline could not be loaded.');
    }
    final effectData = await timelineRepository!.loadClipEffectData(
      timeline.sequence.id,
    );
    final mediaEntries = <Map<String, String>>[];
    final mediaManifest = <Map<String, Object?>>[];
    for (final asset in project.media) {
      final file = File(asset.path);
      if (!await file.exists()) {
        throw StateError('Missing project media: ${asset.name}');
      }
      final bundlePath = 'media/${asset.order}_${path.basename(asset.name)}';
      mediaEntries.add({'bundlePath': bundlePath, 'path': file.path});
      mediaManifest.add({...asset.toMap(), 'bundle_path': bundlePath});
    }
    final manifest = <String, Object?>{
      'format': 'cinerok-project',
      'version': 2,
      'project': {
        'name': project.name,
        'durationMs': project.durationMs,
        'aspectRatio': project.aspectRatio,
        'playheadUs': project.playheadUs,
        'thumbnailMediaId': project.media
            .where((asset) => asset.path == project.thumbnailPath)
            .firstOrNull
            ?.id,
      },
      'media': mediaManifest,
      'sequence': timeline.sequence.toMap(),
      'tracks': timeline.tracks.map((track) => track.toMap()).toList(),
      'clips': timeline.clips.map((clip) => clip.toMap()).toList(),
      'clipEffects': [
        for (final entry in effectData.entries)
          {'clipId': entry.key, ...entry.value},
      ],
    };
    await _projectTransferChannel.invokeMethod<void>('shareProjectBundle', {
      'fileName': '${_safeFileStem(project.name)}.cinerok',
      'manifestJson': jsonEncode(manifest),
      'mediaFiles': mediaEntries,
    });
  }

  Future<Project> importSharedProject(String bundlePath) async {
    final timelineRepo = timelineRepository;
    if (timelineRepo == null) {
      throw StateError('Project timelines are unavailable.');
    }
    final decoded = await _projectTransferChannel
        .invokeMapMethod<String, Object?>('importProjectBundle', {
          'path': bundlePath,
        });
    if (decoded == null || decoded['manifestJson'] is! String) {
      if (decoded != null) await _cleanupExtraction(decoded);
      throw FormatException('This is not a valid CineRok project file.');
    }
    dynamic manifest;
    try {
      manifest = jsonDecode(decoded['manifestJson']! as String);
    } catch (_) {
      await _cleanupExtraction(decoded);
      rethrow;
    }
    if (manifest is! Map<String, dynamic> ||
        manifest['format'] != 'cinerok-project' ||
        (manifest['version'] != 1 && manifest['version'] != 2)) {
      await _cleanupExtraction(decoded);
      throw FormatException('This CineRok project version is not supported.');
    }
    final projectData = manifest['project'];
    final mediaData = manifest['media'];
    final sequenceData = manifest['sequence'];
    final tracksData = manifest['tracks'];
    final clipsData = manifest['clips'];
    final effectsData = manifest['clipEffects'];
    final extracted = decoded['mediaFiles'];
    if (projectData is! Map<String, dynamic> ||
        mediaData is! List ||
        sequenceData is! Map<String, dynamic> ||
        tracksData is! List ||
        clipsData is! List ||
        effectsData is! List ||
        extracted is! Map) {
      await _cleanupExtraction(decoded);
      throw FormatException('The project file is incomplete.');
    }

    final id = _newProjectId();
    final targetDirectory = await _projectDirectory(id);
    var projectSaved = false;
    try {
      await targetDirectory.create(recursive: true);
      final now = DateTime.now();
      final mediaIdMap = <String, String>{};
      final importedMedia = <MediaAsset>[];
      final extractedPaths = extracted.map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      );
      for (var index = 0; index < mediaData.length; index++) {
        final raw = mediaData[index];
        if (raw is! Map<String, dynamic>) {
          throw FormatException('A media entry in the project is invalid.');
        }
        final entry = raw['bundle_path'] as String?;
        final sourcePath = entry == null ? null : extractedPaths[entry];
        if (sourcePath == null || !await File(sourcePath).exists()) {
          throw FormatException('A project media file is missing.');
        }
        final assetId = '${id}_$index';
        final assetName = path.basename(
          raw['name'] as String? ?? 'media_$index',
        );
        final stored = await File(sourcePath)
            .copy(path.join(targetDirectory.path, '${index}_$assetName'));
        final asset = MediaAsset(
          id: assetId,
          projectId: id,
          path: stored.path,
          name: assetName,
          type: MediaType.fromValue(raw['type'] as String),
          order: index,
          durationMs: raw['duration_ms'] as int?,
        );
        mediaIdMap[raw['id'] as String] = assetId;
        importedMedia.add(asset);
      }

      final sequenceId = '${id}_sequence';
      final sourceSequence = Sequence.fromMap(sequenceData);
      final sequence = Sequence(
        id: sequenceId,
        projectId: id,
        durationUs: sourceSequence.durationUs,
        aspectRatio: sourceSequence.aspectRatio,
        frameRate: sourceSequence.frameRate,
      );
      final trackIdMap = <String, String>{};
      final importedTracks = <Track>[];
      for (var index = 0; index < tracksData.length; index++) {
        final raw = tracksData[index];
        if (raw is! Map<String, dynamic>) {
          throw FormatException('A track entry in the project is invalid.');
        }
        final oldId = raw['id'] as String;
        final track = Track(
          id: '${sequenceId}_track_$index',
          sequenceId: sequenceId,
          name: raw['name'] as String,
          type: TrackType.values.byName(raw['type'] as String),
          order: raw['sort_order'] as int,
          isMuted: raw['is_muted'] == 1,
          isLocked: raw['is_locked'] == 1,
          isVisible: raw['is_visible'] == 1,
        );
        trackIdMap[oldId] = track.id;
        importedTracks.add(track);
      }
      final importedClips = <Clip>[];
      final clipIdMap = <String, String>{};
      for (var index = 0; index < clipsData.length; index++) {
        final raw = clipsData[index];
        if (raw is! Map<String, dynamic>) {
          throw FormatException('A clip entry in the project is invalid.');
        }
        final oldId = raw['id'] as String;
        final trackId = trackIdMap[raw['track_id'] as String];
        final oldMediaId = raw['media_asset_id'] as String?;
        final mediaId = oldMediaId == null ? null : mediaIdMap[oldMediaId];
        final isTextClip = raw['type'] == ClipType.text.name;
        final isEffectClip = raw['type'] == ClipType.effect.name;
        if (trackId == null ||
            (oldMediaId != null && mediaId == null) ||
            (!isTextClip && !isEffectClip && mediaId == null)) {
          throw FormatException('A clip refers to missing project data.');
        }
        final newClipId = '${id}_clip_$index';
        final clip = Clip.fromMap(raw)
            .copyWith(id: newClipId, trackId: trackId);
        // Clip.mediaAssetId is immutable; reconstruct it with the imported id.
        importedClips.add(
          Clip(
            id: clip.id,
            trackId: clip.trackId,
            mediaAssetId: mediaId,
            type: clip.type,
            name: clip.name,
            timelineStartUs: clip.timelineStartUs,
            sourceInUs: clip.sourceInUs,
            sourceOutUs: clip.sourceOutUs,
            volume: clip.volume,
            speed: clip.speed,
            cropScale: clip.cropScale,
            opacity: clip.opacity,
            rotationDegrees: clip.rotationDegrees,
            isReversed: clip.isReversed,
            textContent: clip.textContent,
            textStyle: clip.textStyle,
          ),
        );
        clipIdMap[oldId] = newClipId;
      }
      final importedEffects = <String, Map<String, String>>{};
      for (final raw in effectsData) {
        if (raw is! Map<String, dynamic>) continue;
        final clipId = clipIdMap[raw['clipId'] as String?];
        final trackId = trackIdMap[raw['trackId'] as String?];
        if (clipId != null && trackId != null && raw['preset'] is String) {
          importedEffects[clipId] = {
            'trackId': trackId,
            'preset': raw['preset'] as String,
          };
        }
      }
      final thumbnailId = projectData['thumbnailMediaId'] as String?;
      final thumbnailPath = importedMedia
          .where((asset) => asset.id == mediaIdMap[thumbnailId])
          .firstOrNull
          ?.path;
      final project = Project(
        id: id,
        name:
            '${projectData['name'] as String? ?? 'Imported Project'} (Imported)',
        createdAt: now,
        updatedAt: now,
        media: importedMedia,
        durationMs: projectData['durationMs'] as int?,
        thumbnailPath: thumbnailPath,
        aspectRatio: projectData['aspectRatio'] as String? ?? 'original',
        playheadUs: (projectData['playheadUs'] as int? ?? 0).clamp(
          0,
          sequence.durationUs,
        ),
      );
      await _repository.saveProject(project);
      projectSaved = true;
      await timelineRepo.importTimeline(
        sequence: sequence,
        tracks: importedTracks,
        clips: importedClips,
        clipEffects: importedEffects,
      );
      return project;
    } catch (_) {
      if (projectSaved) await _repository.deleteProject(id);
      if (await targetDirectory.exists()) {
        await targetDirectory.delete(recursive: true);
      }
      rethrow;
    } finally {
      final tempDirectory = decoded['extractionDirectory'] as String?;
      if (tempDirectory != null) {
        final directory = Directory(tempDirectory);
        if (await directory.exists()) await directory.delete(recursive: true);
      }
    }
  }

  String _safeFileStem(String value) => value
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');

  Future<void> _cleanupExtraction(Map<String, Object?> decoded) async {
    final tempDirectory = decoded['extractionDirectory'] as String?;
    if (tempDirectory == null) return;
    final directory = Directory(tempDirectory);
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  Future<List<MediaAsset>> getAllMedia() async {
    final projects = await _repository.getProjects();
    return [for (final project in projects) ...project.media];
  }

  Future<List<MediaAsset>> addMediaToProject(
    Project project,
    List<SelectedMedia> selection,
  ) async {
    if (selection.isEmpty) return const [];
    final directory = await _projectDirectory(project.id);
    await directory.create(recursive: true);
    final added = <MediaAsset>[];
    final copiedFiles = <File>[];
    final nowUs = DateTime.now().microsecondsSinceEpoch;
    try {
      for (var index = 0; index < selection.length; index++) {
        final selected = selection[index];
        final order = project.media.length + index;
        final assetId = '${project.id}_${nowUs}_$index';
        final file = await File(selected.sourcePath).copy(
          path.join(
            directory.path,
            '${order}_${nowUs}_${path.basename(selected.name)}',
          ),
        );
        copiedFiles.add(file);
        int? durationMs = selected.durationMs;
        if (selected.type == MediaType.video ||
            selected.type == MediaType.audio) {
          final controller = VideoPlayerController.file(file);
          try {
            try {
              await controller.initialize();
              final detectedDurationMs =
                  controller.value.duration.inMilliseconds;
              if (detectedDurationMs > 0) {
                durationMs = detectedDurationMs;
              }
            } catch (_) {
              // Keep a duration supplied by the recorder if metadata probing
              // is unavailable for the platform's audio decoder.
            }
          } finally {
            await controller.dispose();
          }
        }
        added.add(
          MediaAsset(
            id: assetId,
            projectId: project.id,
            path: file.path,
            name: selected.name,
            type: selected.type,
            order: order,
            durationMs: durationMs,
          ),
        );
      }
      await _repository.addMediaAssets(project.id, added, DateTime.now());
      return added;
    } catch (_) {
      for (final file in copiedFiles) {
        if (await file.exists()) await file.delete();
      }
      rethrow;
    }
  }

  Future<Project> createProject(List<SelectedMedia> selection) async {
    if (selection.isEmpty) {
      throw ArgumentError('A project needs at least one selected media file.');
    }

    final id = _newProjectId();
    final projectDirectory = await _projectDirectory(id);
    await projectDirectory.create(recursive: true);

    try {
      final media = <MediaAsset>[];
      int totalVideoDuration = 0;
      var hasUnknownVideoDuration = false;
      var hasVideo = false;
      String? thumbnailPath;

      for (var index = 0; index < selection.length; index++) {
        final selected = selection[index];
        final safeName = path.basename(selected.name);
        final storedFile = await File(selected.sourcePath)
            .copy(path.join(projectDirectory.path, '${index}_$safeName'));

        int? durationMs;
        if (selected.type == MediaType.video ||
            selected.type == MediaType.audio) {
          if (selected.type == MediaType.video) hasVideo = true;
          final controller = VideoPlayerController.file(storedFile);
          try {
            try {
              await controller.initialize();
              durationMs = controller.value.duration.inMilliseconds;
            } catch (_) {
              // Keep importing the project even if one media decoder fails.
              durationMs = null;
            }
          } finally {
            await controller.dispose();
          }
          if ((durationMs ?? 0) > 0) {
            totalVideoDuration += durationMs!;
          } else {
            hasUnknownVideoDuration = true;
          }
        }

        if (thumbnailPath == null && selected.type == MediaType.image) {
          thumbnailPath = storedFile.path;
        }

        media.add(
          MediaAsset(
            id: '${id}_$index',
            projectId: id,
            path: storedFile.path,
            name: selected.name,
            type: selected.type,
            order: index,
            durationMs: durationMs,
          ),
        );
      }

      final now = DateTime.now();
      final project = Project(
        id: id,
        name: _defaultProjectName(now),
        createdAt: now,
        updatedAt: now,
        media: media,
        durationMs: !hasVideo || hasUnknownVideoDuration
            ? null
            : totalVideoDuration,
        thumbnailPath: thumbnailPath,
      );
      await _repository.saveProject(project);
      await timelineRepository?.createInitial(project);
      return project;
    } catch (_) {
      if (await projectDirectory.exists()) {
        await projectDirectory.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<void> renameProject(String id, String newName) async {
    final trimmedName = newName.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError.value(newName, 'newName', 'Name cannot be empty.');
    }
    await _repository.updateProjectName(id, trimmedName, DateTime.now());
  }

  Future<Project> duplicateProject(Project original) async {
    final id = _newProjectId();
    final targetDirectory = await _projectDirectory(id);
    await targetDirectory.create(recursive: true);

    try {
      final media = <MediaAsset>[];
      for (final asset in original.media) {
        final copiedFile = await File(asset.path).copy(
          path.join(
            targetDirectory.path,
            '${asset.order}_${path.basename(asset.path)}',
          ),
        );
        media.add(
          MediaAsset(
            id: '${id}_${asset.order}',
            projectId: id,
            path: copiedFile.path,
            name: asset.name,
            type: asset.type,
            order: asset.order,
            durationMs: asset.durationMs,
          ),
        );
      }
      final thumbnail = original.thumbnailPath == null
          ? null
          : path.join(
              targetDirectory.path,
              path.basename(original.thumbnailPath!),
            );
      if (thumbnail != null) {
        await File(original.thumbnailPath!).copy(thumbnail);
      }

      final now = DateTime.now();
      final copy = Project(
        id: id,
        name: '${original.name} copy',
        createdAt: now,
        updatedAt: now,
        media: media,
        durationMs: original.durationMs,
        thumbnailPath: thumbnail,
        aspectRatio: original.aspectRatio,
        playheadUs: original.playheadUs,
      );
      await _repository.saveProject(copy);
      await timelineRepository?.duplicate(original, copy);
      return copy;
    } catch (_) {
      if (await targetDirectory.exists()) {
        await targetDirectory.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<void> deleteProject(Project project) async {
    await _repository.deleteProject(project.id);
    final directory = await _projectDirectory(project.id);
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
    try {
      final documents = await getApplicationDocumentsDirectory();
      final thumbnailDirectory = Directory(
        path.join(documents.path, 'CineRok', 'thumbnails', project.id),
      );
      if (await thumbnailDirectory.exists()) {
        await thumbnailDirectory.delete(recursive: true);
      }
    } catch (_) {
      // The project is deleted already; thumbnail cleanup is best effort.
    }
  }

  Future<Directory> _projectDirectory(String id) async {
    final documents = await getApplicationDocumentsDirectory();
    return Directory(path.join(documents.path, 'CineRok', 'projects', id));
  }

  String _newProjectId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';

  String _defaultProjectName(DateTime createdAt) {
    final date = createdAt.toLocal();
    final dateLabel =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final timeLabel =
        '${date.hour.toString().padLeft(2, '0')}-'
        '${date.minute.toString().padLeft(2, '0')}';
    return 'Untitled $dateLabel $timeLabel';
  }
}
