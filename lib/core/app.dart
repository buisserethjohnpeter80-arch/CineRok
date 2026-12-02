import 'package:flutter/material.dart';

import '../features/media_selector/media_selector_service.dart';
import '../features/project_manager/app_shell.dart';
import 'cinerok_route_observer.dart';
import '../services/project_service.dart';
import '../theme/app_theme.dart';
import '../widgets/splash_screen.dart';

class CineRokApp extends StatefulWidget {
  const CineRokApp({required this.projectService, super.key});

  final ProjectService projectService;

  @override
  State<CineRokApp> createState() => _CineRokAppState();
}

class _CineRokAppState extends State<CineRokApp> {
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _showSplash = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CineRok',
      debugShowCheckedModeBanner: false,
      navigatorObservers: [cinerokRouteObserver],
      theme: AppTheme.dark,
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        child: _showSplash
            ? const SplashScreen(key: ValueKey('splash'))
            : AppShell(
                key: const ValueKey('shell'),
                projectService: widget.projectService,
                mediaSelector: MediaSelectorService(),
              ),
      ),
    );
  }
}
