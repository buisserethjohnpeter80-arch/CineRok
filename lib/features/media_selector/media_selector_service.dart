import 'dart:io';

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
  static const _audioExtensions = [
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

    try {
      return result.files
          .map((file) {
            final sourcePath = file.path;
            if (sourcePath == null) {
              throw const FormatException(
                'This media file could not be opened. Choose another file.',
              );
            }
            return SelectedMedia(
              sourcePath: sourcePath,
              name: file.name,
              type: MediaType.fromExtension(path.extension(file.name)),
            );
          })
          .toList(growable: false);
    } on ArgumentError {
      throw const FormatException(
        'This media format is not supported. Choose a supported video, photo, or audio file.',
      );
    }
  }

  Future<SelectedMedia?> pickGalleryMedia() async {
    final file = await _imagePicker.pickMedia();
    if (file == null) return null;
    final type = MediaType.fromExtension(path.extension(file.name));
    if (type != MediaType.image && type != MediaType.video) {
      throw const FormatException('Choose a photo or video from your gallery.');
    }
    return SelectedMedia(
      sourcePath: file.path,
      name: file.name,
      type: type,
      isTemporary: true,
    );
  }

  Future<SelectedMedia?> pickAudioMedia() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: _audioExtensions,
      allowMultiple: false,
      withData: false,
    );
    if (result == null) return null;
    final file = result.files.single;
    final sourcePath = file.path;
    if (sourcePath == null) {
      throw const FormatException('This audio file could not be opened.');
    }
    final extension = path.extension(file.name).toLowerCase();
    if (!_audioExtensions.contains(extension.replaceFirst('.', ''))) {
      throw const FormatException(
        'This audio format is not supported. Choose MP3, M4A, AAC, WAV, FLAC, OGG, or AIFF.',
      );
    }
    return SelectedMedia(
      sourcePath: sourcePath,
      name: file.name,
      type: MediaType.audio,
    );
  }

  Future<SelectedMedia?> capturePhoto() async {
    final file = await _imagePicker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (file == null) return null;
    return SelectedMedia(
      sourcePath: file.path,
      name: path.basename(file.path),
      type: MediaType.image,
      isTemporary: true,
    );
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
      isTemporary: true,
    );
  }

  Future<void> cleanupTemporaryMedia(SelectedMedia media) async {
    if (!media.isTemporary) return;
    try {
      final file = File(media.sourcePath);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Temporary-file cleanup should never fail the media import flow.
    }
  }
}
