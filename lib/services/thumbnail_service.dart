import 'dart:io';
import 'dart:ui' as ui;

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';

class ThumbnailService {
  ThumbnailService();

  static const MethodChannel _mediaChannel = MethodChannel('cinerok/media');
  final Map<String, Future<String?>> _pending = {};
  final Map<String, String> _resolved = {};

  Future<String?> cachedImage({
    required String projectId,
    required String mediaId,
    required String sourcePath,
  }) {
    final key = '${projectId}_$mediaId';
    if (_resolved[key] case final cachedPath?) {
      return Future.value(cachedPath);
    }
    return _pending.putIfAbsent(key, () async {
      try {
        final source = File(sourcePath);
        if (!await source.exists()) return null;
        final documents = await getApplicationDocumentsDirectory();
        final cacheDirectory = Directory(
          path.join(documents.path, 'CineRok', 'thumbnails', projectId),
        );
        await cacheDirectory.create(recursive: true);
        final outputPath = path.join(cacheDirectory.path, '$mediaId.png');
        if (await File(outputPath).exists()) {
          _resolved[key] = outputPath;
          return outputPath;
        }
        final codec = await ui.instantiateImageCodec(
          await source.readAsBytes(),
          targetWidth: 320,
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final bytes = await frame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (bytes == null) return null;
            await File(outputPath).writeAsBytes(bytes.buffer.asUint8List());
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
        _resolved[key] = outputPath;
        return outputPath;
      } finally {
        _pending.remove(key);
      }
    });
  }

  Future<String?> cachedVideoFrame({
    required String projectId,
    required String mediaId,
    required String sourcePath,
    required int positionUs,
  }) {
    final timeMs = positionUs ~/ 1000;
    final key = '${projectId}_${mediaId}_$timeMs';
    if (_resolved[key] case final cachedPath?) {
      return Future.value(cachedPath);
    }
    return _pending.putIfAbsent(key, () async {
      try {
        final source = File(sourcePath);
        if (!await source.exists()) return null;
        final documents = await getApplicationDocumentsDirectory();
        final directory = Directory(
          path.join(documents.path, 'CineRok', 'thumbnails', projectId),
        );
        await directory.create(recursive: true);
        final outputPath = path.join(directory.path, '$mediaId-$timeMs.jpg');
        if (await File(outputPath).exists()) {
          _resolved[key] = outputPath;
          return outputPath;
        }
        final generated = await _mediaChannel.invokeMethod<String>(
          'videoThumbnail',
          {
            'sourcePath': sourcePath,
            'positionMs': timeMs,
            'outputPath': outputPath,
            'maxWidth': 640,
            'maxHeight': 640,
          },
        );
        if (generated != null) _resolved[key] = generated;
        return generated;
      } on PlatformException {
        return null;
      } on MissingPluginException {
        return null;
      } finally {
        _pending.remove(key);
      }
    });
  }

  Future<String?> cachedImageEffect({
    required String projectId,
    required String mediaId,
    required String sourcePath,
    required String effect,
  }) {
    const effectIds = {'noir': 1, 'vintage': 2, 'vivid': 3, 'negative': 4};
    final effectId = effectIds[effect];
    if (effectId == null) {
      return cachedImage(
        projectId: projectId,
        mediaId: mediaId,
        sourcePath: sourcePath,
      );
    }
    final key = '${projectId}_${mediaId}_effect_$effect';
    if (_resolved[key] case final cachedPath?) {
      return Future.value(cachedPath);
    }
    return _pending.putIfAbsent(key, () async {
      try {
        final source = File(sourcePath);
        if (!await source.exists()) return null;
        final documents = await getApplicationDocumentsDirectory();
        final directory = Directory(
          path.join(documents.path, 'CineRok', 'thumbnails', projectId),
        );
        await directory.create(recursive: true);
        final outputPath = path.join(directory.path, '$mediaId-$effect.jpg');
        if (await File(outputPath).exists()) {
          _resolved[key] = outputPath;
          return outputPath;
        }
        final result = await _mediaChannel.invokeMethod<String>(
          'processImageEffect',
          {
            'sourcePath': sourcePath,
            'outputPath': outputPath,
            'effectId': effectId,
            'intensity': 1.0,
          },
        );
        if (result != null) _resolved[key] = result;
        return result;
      } on PlatformException {
        return null;
      } on MissingPluginException {
        return null;
      } finally {
        _pending.remove(key);
      }
    });
  }
}
