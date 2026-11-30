import 'package:flutter/material.dart';

import '../../models/project.dart';
import '../../theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/section_heading.dart';
import 'project_tile.dart';

class ProjectManagerScreen extends StatelessWidget {
  const ProjectManagerScreen({
    required this.projects,
    required this.isLoading,
    required this.onRetry,
    required this.onCreateProject,
    required this.onCamera,
    required this.onOpenProject,
    required this.onRenameProject,
    required this.onDuplicateProject,
    required this.onDeleteProject,
    required this.onSettings,
    super.key,
    this.error,
  });

  final List<Project> projects;
  final bool isLoading;
  final Object? error;
  final VoidCallback onRetry;
  final VoidCallback onCreateProject;
  final VoidCallback onCamera;
  final ValueChanged<Project> onOpenProject;
  final Future<void> Function(Project, String) onRenameProject;
  final ValueChanged<Project> onDuplicateProject;
  final ValueChanged<Project> onDeleteProject;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = constraints.maxWidth > 720
            ? 680.0
            : double.infinity;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: contentWidth,
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
                  sliver: SliverList.list(
                    children: [
                      Row(
                        children: [
                          const _BrandMark(),
                          const SizedBox(width: 11),
                          const Text(
                            'CineRok',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: onSettings,
                            tooltip: 'Settings',
                            icon: const Icon(Icons.settings_outlined),
                          ),
                        ],
                      ),
                      const SizedBox(height: 26),
                      const Text(
                        'My Projects',
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.7,
                        ),
                      ),
                      const SizedBox(height: 17),
                      _NewProjectButton(onPressed: onCreateProject),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _QuickAction(
                              icon: Icons.photo_camera_outlined,
                              label: 'Camera',
                              onPressed: onCamera,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: _QuickAction(
                              icon: Icons.add_photo_alternate_outlined,
                              label: 'Import Media',
                              onPressed: onCreateProject,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 29),
                      const SectionHeading('Recent Projects'),
                      const SizedBox(height: 13),
                      if (isLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 38),
                          child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else if (error != null)
                        _LoadError(error: error!, onRetry: onRetry)
                      else if (projects.isEmpty)
                        const EmptyState(
                          icon: Icons.video_library_outlined,
                          title: 'No projects yet',
                          message:
                              'Your local video projects will appear here. '
                              'Import media to start a project.',
                        )
                      else
                        ...projects.map(
                          (project) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: ProjectTile(
                              project: project,
                              onOpen: () => onOpenProject(project),
                              onRename: (name) =>
                                  onRenameProject(project, name),
                              onDuplicate: () => onDuplicateProject(project),
                              onDelete: () => onDeleteProject(project),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(
        Icons.movie_creation_outlined,
        color: AppColors.background,
        size: 22,
      ),
    );
  }
}

class _NewProjectButton extends StatelessWidget {
  const _NewProjectButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(17),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(17),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.background.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: AppColors.primaryText,
                ),
              ),
              const SizedBox(width: 13),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'New Project',
                      style: TextStyle(
                        color: AppColors.primaryText,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Create a video from your media',
                      style: TextStyle(color: Color(0xFFE9E2DE), fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 19),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primaryText,
        backgroundColor: AppColors.surface,
        side: const BorderSide(color: AppColors.divider),
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.error_outline,
      title: 'Projects could not be loaded',
      message: '$error',
      action: FilledButton.tonal(
        onPressed: onRetry,
        child: const Text('Try again'),
      ),
    );
  }
}
