import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../theme/app_theme.dart';
import '../../widgets/empty_state.dart';

class MediaLibraryScreen extends StatelessWidget {
  const MediaLibraryScreen({
    required this.media,
    required this.isLoading,
    required this.onRetry,
    required this.onImport,
    super.key,
    this.error,
  });

  final List<MediaAsset> media;
  final bool isLoading;
  final Object? error;
  final VoidCallback onRetry;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
      children: [
        const Text(
          'Media',
          style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text(
          'Media saved inside your local projects.',
          style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
        ),
        const SizedBox(height: 20),
        if (isLoading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(36),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (error != null)
          EmptyState(
            icon: Icons.error_outline,
            title: 'Media could not be loaded',
            message: '$error',
            action: TextButton(onPressed: onRetry, child: const Text('Retry')),
          )
        else if (media.isEmpty)
          EmptyState(
            icon: Icons.photo_library_outlined,
            title: 'No imported media',
            message: 'Import photos, videos or audio to create a project.',
            action: FilledButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.add),
              label: const Text('Import media'),
            ),
          )
        else ...[
          for (final item in media)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _MediaTile(asset: item),
            ),
        ],
      ],
    );
  }
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({required this.asset});

  final MediaAsset asset;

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
            child: Text(
              asset.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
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
