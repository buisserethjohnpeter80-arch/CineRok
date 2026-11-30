class Sequence {
  const Sequence({
    required this.id,
    required this.projectId,
    required this.durationUs,
    this.aspectRatio = 'original',
    this.frameRate = 30,
  });

  final String id;
  final String projectId;
  final int durationUs;
  final String aspectRatio;
  final double frameRate;

  Map<String, Object?> toMap() => {
    'id': id,
    'project_id': projectId,
    'duration_us': durationUs,
    'aspect_ratio': aspectRatio,
    'frame_rate': frameRate,
  };

  factory Sequence.fromMap(Map<String, Object?> map) => Sequence(
    id: map['id']! as String,
    projectId: map['project_id']! as String,
    durationUs: map['duration_us']! as int,
    aspectRatio: (map['aspect_ratio'] as String?) ?? 'original',
    frameRate: (map['frame_rate'] as num?)?.toDouble() ?? 30,
  );

  Sequence copyWith({int? durationUs, String? aspectRatio}) => Sequence(
    id: id,
    projectId: projectId,
    durationUs: durationUs ?? this.durationUs,
    aspectRatio: aspectRatio ?? this.aspectRatio,
    frameRate: frameRate,
  );
}
