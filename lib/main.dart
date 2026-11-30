import 'package:flutter/material.dart';

import 'core/app.dart';
import 'services/project_database.dart';
import 'services/project_repository.dart';
import 'services/project_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await ProjectDatabase.open();
  final service = ProjectService(SqliteProjectRepository(database));
  runApp(CineRokApp(projectService: service));
}
