import 'dart:io';

import 'package:flutter/services.dart';

import '../../models/clip.dart';
import '../../models/track.dart';

class ExportManager {
  const ExportManager();

  static const MethodChannel _channel = MethodChannel('cinerok/media');

  bool get isAvailable => Platform.isAndroid;

  Future<String> exportTimeline({
    required List<Clip> clips,
    required List<Track> tracks,
    required Map<String, String> mediaPaths,
    required Map<String, String> clipEffects,
  }) async {
    if (!isAvailable) {
      throw UnsupportedError('Video export is currently available on Android.');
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
        }) ??
        (throw StateError('The exporter did not return an output file.'));
  }
}
