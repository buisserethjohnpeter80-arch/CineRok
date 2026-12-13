import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'project_database.dart';

class UserEffectPresetRepository {
  Future<Database> get _database async =>
      (await ProjectDatabase.open()).database;

  Future<List<Map<String, Object?>>> list(String effectId) async {
    final db = await _database;
    return db.query(
      'user_effect_presets',
      where: 'effect_id = ?',
      whereArgs: [effectId],
      orderBy: 'name COLLATE NOCASE',
    );
  }

  Future<void> save({
    required String effectId,
    required String name,
    required Map<String, double> parameters,
    required double mix,
  }) async {
    final db = await _database;
    final now = DateTime.now().microsecondsSinceEpoch;
    await db.insert('user_effect_presets', {
      'id': '${effectId}_$now',
      'effect_id': effectId,
      'name': name.trim(),
      'parameters_json': jsonEncode(parameters),
      'mix': mix.clamp(0, 1),
      'created_at': now,
    });
  }

  Future<void> delete(String id) async {
    final db = await _database;
    await db.delete('user_effect_presets', where: 'id = ?', whereArgs: [id]);
  }

  Map<String, double> decodeParameters(Object? encoded) {
    if (encoded is! String) return const {};
    final decoded = jsonDecode(encoded);
    if (decoded is! Map) return const {};
    return decoded.map(
      (key, value) => MapEntry(key.toString(), (value as num).toDouble()),
    );
  }
}
