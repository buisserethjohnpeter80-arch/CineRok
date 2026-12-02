import 'dart:io';

import 'package:flutter/material.dart';

import '../models/media_asset.dart';
import '../services/thumbnail_service.dart';
import '../theme/app_theme.dart';

class MediaThumbnail extends StatefulWidget {
  const MediaThumbnail({
    required this.asset,
    required this.width,
    required this.height,
    this.showVideoBadge = true,
    super.key,
  });

  final MediaAsset asset;
  final double width;
  final double height;
  final bool showVideoBadge;

  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  final ThumbnailService _thumbnailService = ThumbnailService();
  Future<String?>? _videoThumbnail;

  @override
  void initState() {
    super.initState();
    _loadVideoThumbnail();
  }

  @override
  void didUpdateWidget(covariant MediaThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id ||
        oldWidget.asset.path != widget.asset.path ||
        oldWidget.asset.projectId != widget.asset.projectId ||
        oldWidget.asset.durationMs != widget.asset.durationMs) {
      _loadVideoThumbnail();
    }
  }

  void _loadVideoThumbnail() {
    final asset = widget.asset;
    if (asset.type != MediaType.video) {
      _videoThumbnail = null;
      return;
    }
    final durationMs = asset.durationMs;
    final frameTimeMs = durationMs == null || durationMs <= 0
        ? 500
        : (durationMs ~/ 2).clamp(0, 1000).toInt();
    _videoThumbnail = _thumbnailService.cachedVideoFrame(
      projectId: asset.projectId,
      mediaId: asset.id,
      sourcePath: asset.path,
      positionUs: frameTimeMs * 1000,
    );
  }

  @override
  Widget build(BuildContext context) {
    final asset = widget.asset;
    final icon = switch (asset.type) {
      MediaType.video => Icons.videocam_outlined,
      MediaType.image => Icons.image_outlined,
      MediaType.audio => Icons.audiotrack_outlined,
    };
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (widget.width * dpr).round().clamp(1, 1024).toInt();

    Widget image(String filePath) => Image.file(
      File(filePath),
      width: widget.width,
      height: widget.height,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      errorBuilder: (_, _, _) => _ThumbnailFallback(icon: icon),
    );

    Widget content;
    if (asset.type == MediaType.image) {
      content = image(asset.path);
    } else if (asset.type == MediaType.video) {
      content = FutureBuilder<String?>(
        future: _videoThumbnail,
        builder: (context, snapshot) {
          final filePath = snapshot.data;
          if (snapshot.connectionState == ConnectionState.done &&
              filePath != null) {
            return image(filePath);
          }
          return _ThumbnailFallback(icon: icon);
        },
      );
    } else {
      content = _ThumbnailFallback(icon: icon);
    }

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          content,
          if (asset.type == MediaType.video && widget.showVideoBadge)
            Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(3),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 13,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ThumbnailFallback extends StatelessWidget {
  const _ThumbnailFallback({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.background,
    child: Center(
      child: Icon(icon, color: AppColors.secondaryText, size: 22),
    ),
  );
}
