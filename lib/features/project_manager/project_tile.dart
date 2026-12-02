import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../models/project.dart';
import '../../theme/app_theme.dart';
import '../../widgets/media_thumbnail.dart';

enum _ProjectAction { share, rename, duplicate, delete }

class ProjectTile extends StatelessWidget {
  const ProjectTile({
    required this.project,
    required this.onOpen,
    required this.onRename,
    required this.onDuplicate,
    required this.onDelete,
    required this.onShare,
    super.key,
  });

  final Project project;
  final VoidCallback onOpen;
  final Future<void> Function(String) onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _ProjectThumbnail(project: project),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${project.durationLabel}  ·  ${project.modifiedLabel}',
                      style: const TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_ProjectAction>(
                tooltip: 'Project options',
                icon: const Icon(
                  Icons.more_vert,
                  color: AppColors.secondaryText,
                ),
                onSelected: (action) => _handleAction(context, action),
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: _ProjectAction.share,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.share_outlined),
                      title: Text('Share Project'),
                    ),
                  ),
                  PopupMenuItem(
                    value: _ProjectAction.rename,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Rename'),
                    ),
                  ),
                  PopupMenuItem(
                    value: _ProjectAction.duplicate,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.copy_outlined),
                      title: Text('Duplicate'),
                    ),
                  ),
                  PopupMenuItem(
                    value: _ProjectAction.delete,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.delete_outline),
                      title: Text('Delete'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    _ProjectAction action,
  ) async {
    switch (action) {
      case _ProjectAction.share:
        onShare();
        return;
      case _ProjectAction.rename:
        final controller = TextEditingController(text: project.name);
        final name = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Rename project'),
            content: TextField(
              controller: controller,
              autofocus: true,
              maxLength: 80,
              decoration: const InputDecoration(hintText: 'Project name'),
              onSubmitted: (value) => Navigator.pop(context, value),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, controller.text),
                child: const Text('Save'),
              ),
            ],
          ),
        );
        controller.dispose();
        if (name != null && name.trim().isNotEmpty) await onRename(name);
        return;
      case _ProjectAction.duplicate:
        onDuplicate();
        return;
      case _ProjectAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Delete project?'),
            content: Text(
              '"${project.name}" and its imported files will be removed.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD84343),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (confirmed == true) onDelete();
        return;
    }
  }
}

class _ProjectThumbnail extends StatelessWidget {
  const _ProjectThumbnail({required this.project});

  final Project project;

  @override
  Widget build(BuildContext context) {
    final coverAsset = project.media
        .where(
          (asset) =>
              asset.type == MediaType.video || asset.type == MediaType.image,
        )
        .toList()
      ..sort((first, second) => first.order.compareTo(second.order));
    final fallbackAsset = coverAsset.firstOrNull;
    final thumbnailPath = project.thumbnailPath;

    Widget fallback() => fallbackAsset == null
        ? const _ThumbnailFallback()
        : MediaThumbnail(
            asset: fallbackAsset,
            width: 83,
            height: 62,
            showVideoBadge: false,
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SizedBox(
        width: 83,
        height: 62,
        child: thumbnailPath != null
            ? Image.file(
                File(thumbnailPath),
                fit: BoxFit.cover,
                cacheWidth: 166,
                errorBuilder: (_, _, _) => fallback(),
              )
            : fallback(),
      ),
    );
  }
}

class _ThumbnailFallback extends StatelessWidget {
  const _ThumbnailFallback();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.background,
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          color: AppColors.secondaryText,
          size: 25,
        ),
      ),
    );
  }
}
