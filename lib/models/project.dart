import 'package:intl/intl.dart';

import 'media_asset.dart';

class Project {
  const Project({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    required this.media,
    this.durationMs,
    this.thumbnailPath,
    this.aspectRatio = 'original',
    this.playheadUs = 0,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<MediaAsset> media;
  final int? durationMs;
  final String? thumbnailPath;
  final String aspectRatio;
  final int playheadUs;

  String get durationLabel {
    if (durationMs == null) return '--:--';
    final totalSeconds = durationMs! ~/ 1000;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String get modifiedLabel => DateFormat('MMM d, yyyy').format(updatedAt);

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'created_at': createdAt.millisecondsSinceEpoch,
    'updated_at': updatedAt.millisecondsSinceEpoch,
    'duration_ms': durationMs,
    'thumbnail_path': thumbnailPath,
    'aspect_ratio': aspectRatio,
    'playhead_us': playheadUs,
  };

  factory Project.fromMap(
    Map<String, Object?> map, {
    List<MediaAsset> media = const [],
  }) => Project(
    id: map['id']! as String,
    name: map['name']! as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at']! as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at']! as int),
    durationMs: map['duration_ms'] as int?,
    thumbnailPath: map['thumbnail_path'] as String?,
    media: media,
    aspectRatio: (map['aspect_ratio'] as String?) ?? 'original',
    playheadUs: (map['playhead_us'] as int?) ?? 0,
  );
}
