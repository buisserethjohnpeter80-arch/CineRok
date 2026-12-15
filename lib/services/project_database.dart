import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class ProjectDatabase {
  const ProjectDatabase._(this.database);

  final Database database;

  static Future<ProjectDatabase> open() async {
    final databasePath = path.join(await getDatabasesPath(), 'cinerok.db');
    final database = await openDatabase(
      databasePath,
      version: 7,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await _createV1(db);
        await _createV2(db);
        await _createV3(db);
        await _createV4(db);
        await _createV5(db);
        await _createV6(db);
        await _createV7(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE projects ADD COLUMN aspect_ratio TEXT NOT NULL '
            "DEFAULT 'original'",
          );
          await db.execute(
            'ALTER TABLE projects ADD COLUMN playhead_us INTEGER NOT NULL '
            'DEFAULT 0',
          );
          await _createV2(db);
        }
        if (oldVersion < 3) await _createV3(db);
        if (oldVersion < 4) await _createV4(db);
        if (oldVersion < 5) await _createV5(db);
        if (oldVersion < 6) await _createV6(db);
        if (oldVersion < 7) await _createV7(db);
      },
    );
    return ProjectDatabase._(database);
  }

  static Future<void> _createV1(Database db) async {
    await db.execute('''
      CREATE TABLE projects (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        duration_ms INTEGER,
        thumbnail_path TEXT,
        aspect_ratio TEXT NOT NULL DEFAULT 'original',
        playhead_us INTEGER NOT NULL DEFAULT 0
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
  }

  static Future<void> _createV2(Database db) async {
    await db.execute('''
      CREATE TABLE sequences (
        id TEXT PRIMARY KEY,
        project_id TEXT NOT NULL UNIQUE,
        duration_us INTEGER NOT NULL DEFAULT 0,
        aspect_ratio TEXT NOT NULL DEFAULT 'original',
        frame_rate REAL NOT NULL DEFAULT 30,
        FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE tracks (
        id TEXT PRIMARY KEY,
        sequence_id TEXT NOT NULL,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        sort_order INTEGER NOT NULL,
        is_muted INTEGER NOT NULL DEFAULT 0,
        is_locked INTEGER NOT NULL DEFAULT 0,
        is_visible INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY(sequence_id) REFERENCES sequences(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE clips (
        id TEXT PRIMARY KEY,
        track_id TEXT NOT NULL,
        media_asset_id TEXT NOT NULL,
        type TEXT NOT NULL,
        name TEXT NOT NULL,
        timeline_start_us INTEGER NOT NULL,
        source_in_us INTEGER NOT NULL,
        source_out_us INTEGER NOT NULL,
        FOREIGN KEY(track_id) REFERENCES tracks(id) ON DELETE CASCADE,
        FOREIGN KEY(media_asset_id) REFERENCES project_media(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX clips_track_start ON clips(track_id, timeline_start_us)',
    );
  }

  static Future<void> _createV3(Database db) async {
    await db.execute('''
      CREATE TABLE clip_effects (
        clip_id TEXT PRIMARY KEY,
        track_id TEXT NOT NULL,
        preset TEXT NOT NULL,
        intensity REAL NOT NULL DEFAULT 1,
        FOREIGN KEY(clip_id) REFERENCES clips(id) ON DELETE CASCADE,
        FOREIGN KEY(track_id) REFERENCES tracks(id) ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createV4(Database db) async {
    await db.execute(
      'ALTER TABLE clips ADD COLUMN volume REAL NOT NULL DEFAULT 1',
    );
    await db.execute(
      'ALTER TABLE clips ADD COLUMN speed REAL NOT NULL DEFAULT 1',
    );
    await db.execute(
      'ALTER TABLE clips ADD COLUMN crop_scale REAL NOT NULL DEFAULT 1',
    );
    await db.execute(
      'ALTER TABLE clips ADD COLUMN opacity REAL NOT NULL DEFAULT 1',
    );
    await db.execute(
      'ALTER TABLE clips ADD COLUMN rotation_degrees INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute(
      'ALTER TABLE clips ADD COLUMN is_reversed INTEGER NOT NULL DEFAULT 0',
    );
  }

  static Future<void> _createV5(Database db) async {
    await db.execute(
      'CREATE TEMP TABLE clip_effects_backup AS SELECT * FROM clip_effects',
    );
    await db.execute('DROP TABLE clip_effects');
    await db.execute('''
      CREATE TABLE clips_v5 (
        id TEXT PRIMARY KEY,
        track_id TEXT NOT NULL,
        media_asset_id TEXT,
        type TEXT NOT NULL,
        name TEXT NOT NULL,
        timeline_start_us INTEGER NOT NULL,
        source_in_us INTEGER NOT NULL,
        source_out_us INTEGER NOT NULL,
        volume REAL NOT NULL DEFAULT 1,
        speed REAL NOT NULL DEFAULT 1,
        crop_scale REAL NOT NULL DEFAULT 1,
        opacity REAL NOT NULL DEFAULT 1,
        rotation_degrees INTEGER NOT NULL DEFAULT 0,
        is_reversed INTEGER NOT NULL DEFAULT 0,
        text_content TEXT,
        text_style_json TEXT,
        FOREIGN KEY(track_id) REFERENCES tracks(id) ON DELETE CASCADE,
        FOREIGN KEY(media_asset_id) REFERENCES project_media(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      INSERT INTO clips_v5 (
        id, track_id, media_asset_id, type, name, timeline_start_us,
        source_in_us, source_out_us, volume, speed, crop_scale, opacity,
        rotation_degrees, is_reversed
      )
      SELECT id, track_id, media_asset_id, type, name, timeline_start_us,
        source_in_us, source_out_us, volume, speed, crop_scale, opacity,
        rotation_degrees, is_reversed FROM clips
    ''');
    await db.execute('DROP TABLE clips');
    await db.execute('ALTER TABLE clips_v5 RENAME TO clips');
    await db.execute(
      'CREATE INDEX clips_track_start ON clips(track_id, timeline_start_us)',
    );
    await db.execute('''
      CREATE TABLE clip_effects (
        clip_id TEXT PRIMARY KEY,
        track_id TEXT NOT NULL,
        preset TEXT NOT NULL,
        intensity REAL NOT NULL DEFAULT 1,
        FOREIGN KEY(clip_id) REFERENCES clips(id) ON DELETE CASCADE,
        FOREIGN KEY(track_id) REFERENCES tracks(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      INSERT INTO clip_effects (clip_id, track_id, preset, intensity)
      SELECT clip_id, track_id, preset, intensity FROM clip_effects_backup
    ''');
    await db.execute('DROP TABLE clip_effects_backup');
  }

  static Future<void> _createV6(Database db) async {
    await db.execute('''
      CREATE TABLE user_effect_presets (
        id TEXT PRIMARY KEY,
        effect_id TEXT NOT NULL,
        name TEXT NOT NULL,
        parameters_json TEXT NOT NULL,
        mix REAL NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        UNIQUE(effect_id, name)
      )
    ''');
  }

  static Future<void> _createV7(Database db) async {
    await db.execute('ALTER TABLE clips ADD COLUMN animation_in_json TEXT');
    await db.execute('ALTER TABLE clips ADD COLUMN animation_out_json TEXT');
    await db.execute('ALTER TABLE clips ADD COLUMN animation_loop_json TEXT');
  }
}
