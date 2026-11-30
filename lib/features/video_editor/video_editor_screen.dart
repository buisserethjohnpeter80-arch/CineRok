import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/project.dart';
import '../../theme/app_theme.dart';
import '../timeline/timeline_placeholder.dart';

class VideoEditorScreen extends StatelessWidget {
  const VideoEditorScreen({required this.project, super.key});

  final Project project;

  @override
  Widget build(BuildContext context) {
    final previewPath = project.thumbnailPath;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          project.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16),
        ),
        leading: IconButton(
          tooltip: 'Back to projects',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
          IconButton(
            tooltip: 'Editor information',
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Editor foundation'),
                content: const Text(
                  'Your project and imported media are saved locally. '
                  'Editing and export tools will be added in a later phase.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('OK'),
                  ),
                ],
              ),
            ),
            icon: const Icon(Icons.info_outline),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 5,
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: previewPath != null
                      ? Image.file(
                          File(previewPath),
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              const _PreviewPlaceholder(),
                        )
                      : const _PreviewPlaceholder(),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Icon(
                    Icons.video_library_outlined,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${project.media.length} imported '
                    '${project.media.length == 1 ? 'item' : 'items'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  Text(
                    project.durationLabel,
                    style: const TextStyle(color: AppColors.secondaryText),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                flex: 3,
                child: TimelinePlaceholder(media: project.media),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewPlaceholder extends StatelessWidget {
  const _PreviewPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.movie_creation_outlined,
            size: 42,
            color: AppColors.secondaryText,
          ),
          SizedBox(height: 12),
          Text(
            'Preview workspace',
            style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
