import 'package:sqflite/sqflite.dart';

import '../models/media_asset.dart';
import '../models/project.dart';
import 'project_database.dart';

abstract interface class ProjectRepository {
  Future<List<Project>> getProjects();
  Future<Project?> getProject(String id);
  Future<void> saveProject(Project project);
  Future<void> addMediaAssets(
    String projectId,
    List<MediaAsset> assets,
    DateTime updatedAt,
  );
  Future<void> updateProjectName(String id, String name, DateTime updatedAt);
  Future<void> deleteProject(String id);
}

class SqliteProjectRepository implements ProjectRepository {
  const SqliteProjectRepository(this._database);

  final ProjectDatabase _database;

  @override
  Future<List<Project>> getProjects() async {
    final db = _database.database;
    final rows = await db.query('projects', orderBy: 'updated_at DESC');
    final projects = <Project>[];
    for (final row in rows) {
      final assets = await db.query(
        'project_media',
        where: 'project_id = ?',
        whereArgs: [row['id']],
        orderBy: 'sort_order ASC',
      );
      projects.add(
        Project.fromMap(
          row,
          media: assets.map(MediaAsset.fromMap).toList(growable: false),
        ),
      );
    }
    return projects;
  }

  @override
  Future<Project?> getProject(String id) async {
    final db = _database.database;
    final rows = await db.query('projects', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final assets = await db.query(
      'project_media',
      where: 'project_id = ?',
      whereArgs: [id],
      orderBy: 'sort_order ASC',
    );
    return Project.fromMap(
      rows.single,
      media: assets.map(MediaAsset.fromMap).toList(growable: false),
    );
  }

  @override
  Future<void> saveProject(Project project) async {
    final db = _database.database;
    await db.transaction((transaction) async {
      await transaction.insert(
        'projects',
        project.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      for (final asset in project.media) {
        await transaction.insert('project_media', asset.toMap());
      }
    });
  }

  @override
  Future<void> addMediaAssets(
    String projectId,
    List<MediaAsset> assets,
    DateTime updatedAt,
  ) async {
    final db = _database.database;
    await db.transaction((transaction) async {
      final updated = await transaction.update(
        'projects',
        {'updated_at': updatedAt.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [projectId],
      );
      if (updated != 1) {
        throw StateError('Project $projectId no longer exists.');
      }
      for (final asset in assets) {
        await transaction.insert('project_media', asset.toMap());
      }
    });
  }

  @override
  Future<void> updateProjectName(
    String id,
    String name,
    DateTime updatedAt,
  ) async {
    final count = await _database.database.update(
      'projects',
      {'name': name, 'updated_at': updatedAt.millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count != 1) throw StateError('Project $id no longer exists.');
  }

  @override
  Future<void> deleteProject(String id) async {
    final count = await _database.database.delete(
      'projects',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count != 1) throw StateError('Project $id no longer exists.');
  }
}
