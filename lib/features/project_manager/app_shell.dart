import 'package:flutter/material.dart';

import '../../features/media_selector/media_selector_service.dart';
import '../../features/media_selector/selected_media.dart';
import '../../features/video_editor/video_editor_screen.dart';
import '../../models/project.dart';
import '../../services/project_service.dart';
import '../media_library/media_library_screen.dart';
import 'project_manager_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    required this.projectService,
    required this.mediaSelector,
    super.key,
  });

  final ProjectService projectService;
  final MediaSelectorService mediaSelector;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedTab = 0;
  bool _isLoading = true;
  Object? _loadError;
  List<Project> _projects = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final projects = await widget.projectService.getProjects();
      if (!mounted) return;
      setState(() {
        _projects = projects;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _isLoading = false;
      });
    }
  }

  Future<void> _createFromPicker({required bool useCamera}) async {
    try {
      final List<SelectedMedia>? selection;
      if (useCamera) {
        final item = await widget.mediaSelector.recordVideo();
        selection = item == null ? null : [item];
      } else {
        selection = await widget.mediaSelector.pickProjectMedia();
      }
      if (!mounted || selection == null || selection.isEmpty) return;

      final project = await widget.projectService.createProject(selection);
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoEditorScreen(
            project: project,
            projectService: widget.projectService,
            mediaSelector: widget.mediaSelector,
          ),
        ),
      );
      if (mounted) await _reload();
    } on FormatException catch (error) {
      if (mounted) _showError(error.message);
    } catch (_) {
      if (mounted) {
        _showError('Could not import this media. Please choose another file.');
      }
    }
  }

  Future<void> _openProject(Project project) async {
    final currentProject = await widget.projectService.getProject(project.id);
    if (!mounted || currentProject == null) {
      if (mounted) _showError('This project is no longer available.');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoEditorScreen(
          project: currentProject,
          projectService: widget.projectService,
          mediaSelector: widget.mediaSelector,
        ),
      ),
    );
    if (mounted) await _reload();
  }

  Future<void> _importSharedProject() async {
    try {
      final filePath = await widget.mediaSelector.pickSharedProject();
      if (filePath == null || !mounted) return;
      final project = await widget.projectService.importSharedProject(filePath);
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoEditorScreen(
            project: project,
            projectService: widget.projectService,
            mediaSelector: widget.mediaSelector,
          ),
        ),
      );
      if (mounted) await _reload();
    } catch (error) {
      if (mounted) _showError('Could not import project: $error');
    }
  }

  Future<void> _shareProject(Project project) async {
    try {
      await widget.projectService.shareProject(project.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Project ready to share.')),
        );
      }
    } catch (error) {
      if (mounted) _showError('Could not share project: $error');
    }
  }

  Future<void> _renameProject(Project project, String name) async {
    try {
      await widget.projectService.renameProject(project.id, name);
      await _reload();
    } catch (error) {
      if (mounted) _showError('Could not rename project: $error');
    }
  }

  Future<void> _duplicateProject(Project project) async {
    try {
      await widget.projectService.duplicateProject(project);
      await _reload();
    } catch (error) {
      if (mounted) _showError('Could not duplicate project: $error');
    }
  }

  Future<void> _deleteProject(Project project) async {
    try {
      await widget.projectService.deleteProject(project);
      await _reload();
    } catch (error) {
      if (mounted) _showError('Could not delete project: $error');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      ProjectManagerScreen(
        projects: _projects,
        isLoading: _isLoading,
        error: _loadError,
        onRetry: _reload,
        onCreateProject: () => _createFromPicker(useCamera: false),
        onCamera: () => _createFromPicker(useCamera: true),
        onImportProject: _importSharedProject,
        onOpenProject: _openProject,
        onRenameProject: _renameProject,
        onDuplicateProject: _duplicateProject,
        onDeleteProject: _deleteProject,
        onShareProject: _shareProject,
        onSettings: _openSettings,
      ),
      MediaLibraryScreen(
        projects: _projects,
        isLoading: _isLoading,
        error: _loadError,
        onRetry: _reload,
        onImport: () => _createFromPicker(useCamera: false),
      ),
      const ProfileScreen(),
    ];

    return Scaffold(
      body: SafeArea(
        child: IndexedStack(index: _selectedTab, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) => setState(() => _selectedTab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library),
            label: 'Projects',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library),
            label: 'Media',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
