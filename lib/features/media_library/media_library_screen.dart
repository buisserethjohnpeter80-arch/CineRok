import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../models/project.dart';
import '../../theme/app_theme.dart';
import '../../widgets/empty_state.dart';

class MediaLibraryScreen extends StatefulWidget {
  const MediaLibraryScreen({
    required this.projects,
    required this.isLoading,
    required this.onRetry,
    required this.onImport,
    super.key,
    this.error,
  });

  final List<Project> projects;
  final bool isLoading;
  final Object? error;
  final VoidCallback onRetry;
  final VoidCallback onImport;

  @override
  State<MediaLibraryScreen> createState() => _MediaLibraryScreenState();
}

class _MediaLibraryScreenState extends State<MediaLibraryScreen> {
  String? _selectedProjectId;
  MediaType? _selectedType;

  String? get _activeProjectId =>
      widget.projects.any((project) => project.id == _selectedProjectId)
      ? _selectedProjectId
      : null;

  List<MediaAsset> get _allMedia => [
    for (final project in widget.projects) ...project.media,
  ];

  List<MediaAsset> _mediaForProject(String? projectId) => [
    for (final project in widget.projects)
      if (projectId == null || project.id == projectId) ...project.media,
  ];

  int _countForType(MediaType? type) =>
      _mediaForProject(_activeProjectId)
          .where((asset) => type == null || asset.type == type)
          .length;

  @override
  Widget build(BuildContext context) {
    final selectedProject = widget.projects
        .where((project) => project.id == _activeProjectId)
        .firstOrNull;
    final visibleProjects = widget.projects.where(
      (project) => selectedProject == null || project.id == selectedProject.id,
    );
    final filteredCount = _countForType(_selectedType);

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
      children: [
        const Text(
          'Media',
          style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text(
          'Browse the videos, photos and audio used in your projects.',
          style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
        ),
        const SizedBox(height: 20),
        if (widget.isLoading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(36),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (widget.error != null)
          EmptyState(
            icon: Icons.error_outline,
            title: 'Media could not be loaded',
            message: '${widget.error}',
            action: TextButton(
              onPressed: widget.onRetry,
              child: const Text('Retry'),
            ),
          )
        else if (_allMedia.isEmpty)
          EmptyState(
            icon: Icons.photo_library_outlined,
            title: 'No imported media',
            message: 'Import photos, videos or audio to create a project.',
            action: FilledButton.icon(
              onPressed: widget.onImport,
              icon: const Icon(Icons.add),
              label: const Text('Import media'),
            ),
          )
        else ...[
          Row(
            children: [
              const Text(
                'Project',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondaryText,
                ),
              ),
              const Spacer(),
              Container(
                constraints: const BoxConstraints(maxWidth: 230),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.divider),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String?>(
                    value: selectedProject?.id,
                    isDense: true,
                    isExpanded: true,
                    icon: const Icon(Icons.expand_more, size: 20),
                    dropdownColor: AppColors.surface,
                    hint: const Text('All projects'),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All projects'),
                      ),
                      for (final project in widget.projects)
                        DropdownMenuItem<String?>(
                          value: project.id,
                          child: SizedBox(
                            width: 145,
                            child: Text(
                              project.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ],
                    onChanged: (projectId) =>
                        setState(() => _selectedProjectId = projectId),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _MediaTypeChip(
                  label: 'All',
                  count: _countForType(null),
                  selected: _selectedType == null,
                  onSelected: () => setState(() => _selectedType = null),
                ),
                const SizedBox(width: 8),
                _MediaTypeChip(
                  label: 'Videos',
                  count: _countForType(MediaType.video),
                  selected: _selectedType == MediaType.video,
                  onSelected: () =>
                      setState(() => _selectedType = MediaType.video),
                ),
                const SizedBox(width: 8),
                _MediaTypeChip(
                  label: 'Photos',
                  count: _countForType(MediaType.image),
                  selected: _selectedType == MediaType.image,
                  onSelected: () =>
                      setState(() => _selectedType = MediaType.image),
                ),
                const SizedBox(width: 8),
                _MediaTypeChip(
                  label: 'Audio',
                  count: _countForType(MediaType.audio),
                  selected: _selectedType == MediaType.audio,
                  onSelected: () =>
                      setState(() => _selectedType = MediaType.audio),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (filteredCount == 0)
            EmptyState(
              icon: Icons.filter_list_off,
              title: 'No media in this view',
              message: selectedProject == null
                  ? 'Choose another media type to see your files.'
                  : 'This project has no ${_typeLabel(_selectedType)} yet.',
            )
          else ...[
            Text(
              selectedProject == null ? 'All projects' : selectedProject.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            for (final project in visibleProjects)
              for (final item in project.media)
                if (_selectedType == null || item.type == _selectedType)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: _MediaTile(asset: item, projectName: project.name),
                  ),
          ],
        ],
      ],
    );
  }

  String _typeLabel(MediaType? type) => switch (type) {
    MediaType.video => 'videos',
    MediaType.image => 'photos',
    MediaType.audio => 'audio files',
    null => 'media',
  };
}

class _MediaTypeChip extends StatelessWidget {
  const _MediaTypeChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text('$label  $count'),
      selected: selected,
      onSelected: (_) => onSelected(),
      selectedColor: AppColors.primary.withValues(alpha: 0.2),
      side: BorderSide(color: selected ? AppColors.primary : AppColors.divider),
      labelStyle: TextStyle(
        color: selected ? AppColors.primary : AppColors.primaryText,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({required this.asset, required this.projectName});

  final MediaAsset asset;
  final String projectName;

  @override
  Widget build(BuildContext context) {
    final icon = switch (asset.type) {
      MediaType.video => Icons.videocam_outlined,
      MediaType.image => Icons.image_outlined,
      MediaType.audio => Icons.audiotrack_outlined,
    };
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 58,
              height: 54,
              child: asset.type == MediaType.image
                  ? Image.file(
                      File(asset.path),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _MediaIcon(icon: icon),
                    )
                  : _MediaIcon(icon: icon),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  asset.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  projectName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.secondaryText,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            asset.type.name.toUpperCase(),
            style: const TextStyle(
              color: AppColors.secondaryText,
              fontSize: 9,
              letterSpacing: 0.7,
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaIcon extends StatelessWidget {
  const _MediaIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.background,
      child: Center(
        child: Icon(icon, size: 22, color: AppColors.secondaryText),
      ),
    );
  }
}
