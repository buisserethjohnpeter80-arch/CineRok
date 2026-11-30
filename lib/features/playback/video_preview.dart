import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../models/clip.dart';
import '../../models/media_asset.dart';
import '../../theme/app_theme.dart';
import 'playback_controller.dart';

class VideoPreview extends StatelessWidget {
  const VideoPreview({
    required this.controller,
    required this.projectAspectRatio,
    required this.projectClips,
    required this.media,
    super.key,
  });

  final CineRokPlaybackController controller;
  final String projectAspectRatio;
  final List<Clip> projectClips;
  final List<MediaAsset> media;

  @override
  Widget build(BuildContext context) {
    final clip = controller.clipAt(controller.playheadUs);
    final asset = clip == null ? null : controller.assetForClip(clip);
    final active = controller.activeController;

    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = _canvasSize(constraints, projectAspectRatio);
          return SizedBox(
            width: size.width,
            height: size.height,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (controller.isBuffering)
                    const Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  else if (clip?.type == ClipType.image &&
                      asset != null &&
                      File(asset.path).existsSync())
                    Image.file(
                      File(asset.path),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const _MissingPreview(),
                    )
                  else if ((clip?.type == ClipType.video ||
                          clip?.type == ClipType.audio) &&
                      active != null &&
                      active.value.isInitialized)
                    FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: active.value.size.width,
                        height: active.value.size.height,
                        child: VideoPlayer(active),
                      ),
                    )
                  else
                    const _MissingPreview(),
                  if (controller.playbackError != null)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          '${controller.playbackError}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.secondaryText,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Size _canvasSize(BoxConstraints constraints, String aspectRatio) {
    final ratios = <String, double>{
      '16:9': 16 / 9,
      '9:16': 9 / 16,
      '1:1': 1,
      '4:5': 4 / 5,
      '4:3': 4 / 3,
      '21:9': 21 / 9,
    };
    final controllerAspect = activeControllerAspect();
    final ratio = ratios[aspectRatio] ?? controllerAspect;
    var width = constraints.maxWidth;
    var height = width / ratio;
    if (height > constraints.maxHeight) {
      height = constraints.maxHeight;
      width = height * ratio;
    }
    return Size(width, height);
  }

  double activeControllerAspect() {
    final active = controller.activeController;
    if (active != null && active.value.isInitialized) {
      return active.value.aspectRatio;
    }
    return 16 / 9;
  }
}

class _MissingPreview extends StatelessWidget {
  const _MissingPreview();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Colors.black,
      child: Center(
        child: Icon(
          Icons.movie_creation_outlined,
          color: AppColors.secondaryText,
          size: 38,
        ),
      ),
    );
  }
}
