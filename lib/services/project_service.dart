import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../features/media_selector/selected_media.dart';
import '../models/media_asset.dart';
import '../models/project.dart';
import 'project_repository.dart';
import 'timeline_repository.dart';

class ProjectService {
  const ProjectService(this._repository, {this.timelineRepository});

  final ProjectRepository _repository;
  final TimelineRepository? timelineRepository;

  Future<List<Project>> getProjects() => _repository.getProjects();

  Future<Project?> getProject(String id) => _repository.getProject(id);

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
        int? durationMs;
        if (selected.type == MediaType.video ||
            selected.type == MediaType.audio) {
          final controller = VideoPlayerController.file(file);
          try {
            try {
              await controller.initialize();
              durationMs = controller.value.duration.inMilliseconds;
            } catch (_) {
              durationMs = null;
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
