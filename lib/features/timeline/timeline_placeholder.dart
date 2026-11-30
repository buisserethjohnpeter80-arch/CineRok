import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../theme/app_theme.dart';

class TimelinePlaceholder extends StatelessWidget {
  const TimelinePlaceholder({required this.media, super.key});

  final List<MediaAsset> media;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(15),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'MEDIA IN THIS PROJECT',
            style: TextStyle(
              color: AppColors.secondaryText,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.separated(
              itemCount: media.length,
              separatorBuilder: (_, _) => const SizedBox(height: 9),
              itemBuilder: (context, index) {
                final item = media[index];
                final icon = switch (item.type) {
                  MediaType.video => Icons.videocam_outlined,
                  MediaType.image => Icons.image_outlined,
                  MediaType.audio => Icons.audiotrack_outlined,
                };
                return Row(
                  children: [
                    Icon(icon, color: AppColors.primary, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(
                      '${index + 1}',
                      style: const TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Timeline editing is not available in this version.',
            style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
