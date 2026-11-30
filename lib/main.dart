import 'package:flutter/material.dart';

import 'core/app.dart';
import 'services/project_database.dart';
import 'services/project_repository.dart';
import 'services/project_service.dart';
import 'services/timeline_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await ProjectDatabase.open();
  final service = ProjectService(
    SqliteProjectRepository(database),
    timelineRepository: TimelineRepository(database),
  );
  runApp(CineRokApp(projectService: service));
}
