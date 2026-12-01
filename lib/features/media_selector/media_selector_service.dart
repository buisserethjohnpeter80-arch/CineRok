import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;

import '../../models/media_asset.dart';
import 'selected_media.dart';

class MediaSelectorService {
  MediaSelectorService({ImagePicker? imagePicker})
    : _imagePicker = imagePicker ?? ImagePicker();

  static const _allowedExtensions = [
    'mp4',
    'mov',
    'm4v',
    'webm',
    'mkv',
    '3gp',
    'jpg',
    'jpeg',
    'png',
    'heic',
    'webp',
    'gif',
    'bmp',
    'mp3',
    'm4a',
    'aac',
    'wav',
    'flac',
    'ogg',
    'aiff',
  ];

  final ImagePicker _imagePicker;

  Future<List<SelectedMedia>?> pickProjectMedia({
    bool allowMultiple = true,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: _allowedExtensions,
      allowMultiple: allowMultiple,
      withData: false,
    );
    if (result == null) return null;

    return result.files
        .map((file) {
          final sourcePath = file.path;
          if (sourcePath == null) {
            throw StateError(
              'The selected file "${file.name}" could not be read.',
            );
          }
          return SelectedMedia(
            sourcePath: sourcePath,
            name: file.name,
            type: MediaType.fromExtension(path.extension(file.name)),
          );
        })
        .toList(growable: false);
  }

  Future<String?> pickSharedProject() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['cinerok'],
      allowMultiple: false,
      withData: false,
    );
    if (result == null) return null;
    final filePath = result.files.single.path;
    if (filePath == null) {
      throw StateError('The selected CineRok project could not be read.');
    }
    return filePath;
  }

  Future<SelectedMedia?> recordVideo() async {
    final file = await _imagePicker.pickVideo(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (file == null) return null;
    return SelectedMedia(
      sourcePath: file.path,
      name: path.basename(file.path),
      type: MediaType.video,
    );
  }
}
