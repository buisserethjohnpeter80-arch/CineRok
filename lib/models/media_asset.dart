enum MediaType {
  video,
  image,
  audio;

  static MediaType fromExtension(String extension) {
    final normalized = extension.toLowerCase().replaceFirst('.', '');
    if (const {
      'mp4',
      'mov',
      'm4v',
      'webm',
      'mkv',
      '3gp',
    }.contains(normalized)) {
      return MediaType.video;
    }
    if (const {
      'jpg',
      'jpeg',
      'png',
      'heic',
      'webp',
      'gif',
      'bmp',
    }.contains(normalized)) {
      return MediaType.image;
    }
    if (const {
      'mp3',
      'm4a',
      'aac',
      'wav',
      'flac',
      'ogg',
      'aiff',
    }.contains(normalized)) {
      return MediaType.audio;
    }
    throw ArgumentError.value(
      extension,
      'extension',
      'Unsupported media type.',
    );
  }

  static MediaType fromValue(String value) => MediaType.values.byName(value);
}

class MediaAsset {
  const MediaAsset({
    required this.id,
    required this.projectId,
    required this.path,
    required this.name,
    required this.type,
    required this.order,
    this.durationMs,
  });

  final String id;
  final String projectId;
  final String path;
  final String name;
  final MediaType type;
  final int order;
  final int? durationMs;

  Map<String, Object?> toMap() => {
    'id': id,
    'project_id': projectId,
    'path': path,
    'name': name,
    'type': type.name,
    'sort_order': order,
    'duration_ms': durationMs,
  };

  factory MediaAsset.fromMap(Map<String, Object?> map) => MediaAsset(
    id: map['id']! as String,
    projectId: map['project_id']! as String,
    path: map['path']! as String,
    name: map['name']! as String,
    type: MediaType.fromValue(map['type']! as String),
    order: map['sort_order']! as int,
    durationMs: map['duration_ms'] as int?,
  );
}
