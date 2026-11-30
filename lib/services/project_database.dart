import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class ProjectDatabase {
  const ProjectDatabase._(this.database);

  final Database database;

  static Future<ProjectDatabase> open() async {
    final databasePath = path.join(await getDatabasesPath(), 'cinerok.db');
    final database = await openDatabase(
      databasePath,
      version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE projects (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            duration_ms INTEGER,
            thumbnail_path TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE project_media (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL,
            path TEXT NOT NULL,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            sort_order INTEGER NOT NULL,
            duration_ms INTEGER,
            FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE
          )
        ''');
        await db.execute(
          'CREATE INDEX project_media_project_order '
          'ON project_media(project_id, sort_order)',
        );
      },
    );
    return ProjectDatabase._(database);
  }
}
