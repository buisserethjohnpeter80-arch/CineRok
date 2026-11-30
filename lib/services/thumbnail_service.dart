import 'dart:io';
import 'dart:ui' as ui;

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class ThumbnailService {
  ThumbnailService();

  final Map<String, Future<String?>> _pending = {};

  Future<String?> cachedImage({
    required String projectId,
    required String mediaId,
    required String sourcePath,
  }) {
    final key = '${projectId}_$mediaId';
    return _pending.putIfAbsent(key, () async {
      try {
        final source = File(sourcePath);
        if (!await source.exists()) return null;
        final documents = await getApplicationDocumentsDirectory();
        final cacheDirectory = Directory(
          path.join(documents.path, 'CineRok', 'thumbnails', projectId),
        );
        await cacheDirectory.create(recursive: true);
        final outputPath = path.join(cacheDirectory.path, '$mediaId.jpg');
        if (await File(outputPath).exists()) return outputPath;
        final codec = await ui.instantiateImageCodec(
          await source.readAsBytes(),
          targetWidth: 320,
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final bytes = await frame.image.toByteData(
              format: ui.ImageByteFormat.jpeg,
              quality: 72,
            );
            if (bytes == null) return null;
            await File(outputPath).writeAsBytes(bytes.buffer.asUint8List());
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
        return outputPath;
      } finally {
        _pending.remove(key);
      }
    });
  }
}
