import 'dart:io';

import 'package:flutter/services.dart';

import '../../models/clip.dart';
import '../../models/track.dart';

class ExportManager {
  const ExportManager();

  static const MethodChannel _channel = MethodChannel('cinerok/media');

  bool get isAvailable => Platform.isAndroid || Platform.isIOS;

  Future<String> exportTimeline({
    required List<Clip> clips,
    required List<Track> tracks,
    required Map<String, String> mediaPaths,
    required Map<String, String> clipEffects,
    required int outputWidth,
    required int outputHeight,
    required int frameRate,
    required int videoBitrate,
  }) async {
    if (!isAvailable) {
      throw UnsupportedError(
        'Video export is not available on this device yet.',
      );
    }
    final exportable = clips.where((clip) {
      final track = tracks.where((item) => item.id == clip.trackId).firstOrNull;
      return track != null &&
          !track.isMuted &&
          ((track.type != TrackType.video && track.type != TrackType.text) ||
              track.isVisible) &&
          (clip.type == ClipType.video ||
              clip.type == ClipType.image ||
              clip.type == ClipType.audio ||
              clip.type == ClipType.text);
    }).toList();
    if (!exportable.any(
      (clip) => clip.type == ClipType.video || clip.type == ClipType.image,
    )) {
      throw StateError('Add a video or photo before exporting.');
    }
    final payload = [
      for (final clip in exportable)
        {
          'id': clip.id,
          'trackId': clip.trackId,
          'trackOrder': tracks
              .firstWhere((track) => track.id == clip.trackId)
              .order,
          'type': clip.type.name,
          'path': clip.mediaAssetId == null
              ? null
              : mediaPaths[clip.mediaAssetId!],
          'timelineStartUs': clip.timelineStartUs,
          'sourceInUs': clip.sourceInUs,
          'sourceOutUs': clip.sourceOutUs,
          'volume': clip.volume,
          'speed': clip.speed,
          'cropScale': clip.cropScale,
          'opacity': clip.opacity,
          'rotationDegrees': clip.rotationDegrees,
          'isReversed': clip.isReversed,
          'effect': clipEffects[clip.id] ?? 'none',
          'textContent': clip.textContent,
          'textStyle': clip.textStyle?.toMap(),
        },
    ];
    return await _channel.invokeMethod<String>('exportTimeline', {
          'clips': payload,
          'trackTypes': {for (final track in tracks) track.id: track.type.name},
          'outputWidth': outputWidth,
          'outputHeight': outputHeight,
          'frameRate': frameRate,
          'videoBitrate': videoBitrate,
        }) ??
        (throw StateError('The exporter did not return an output file.'));
  }

  Future<String> saveToGallery(String outputPath) async {
    if (!isAvailable) {
      throw UnsupportedError('Saving exports is not available on this device.');
    }
    return await _channel.invokeMethod<String>('saveExportToGallery', {
          'path': outputPath,
        }) ??
        (throw StateError('The exported video could not be saved.'));
  }

  Future<void> shareExport(String uriOrPath) async {
    if (!isAvailable) {
      throw UnsupportedError(
        'Sharing exports is not available on this device.',
      );
    }
    await _channel.invokeMethod<void>('shareExport', {'uriOrPath': uriOrPath});
  }
}
