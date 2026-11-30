import 'package:flutter/material.dart';

import '../features/media_selector/media_selector_service.dart';
import '../features/project_manager/app_shell.dart';
import '../services/project_service.dart';
import '../theme/app_theme.dart';

class CineRokApp extends StatelessWidget {
  const CineRokApp({required this.projectService, super.key});

  final ProjectService projectService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CineRok',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: AppShell(
        projectService: projectService,
        mediaSelector: MediaSelectorService(),
      ),
    );
  }
}
