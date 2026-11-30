enum TrackType { video, audio, text, effects }

class Track {
  const Track({
    required this.id,
    required this.sequenceId,
    required this.name,
    required this.type,
    required this.order,
    this.isMuted = false,
    this.isLocked = false,
    this.isVisible = true,
  });

  final String id;
  final String sequenceId;
  final String name;
  final TrackType type;
  final int order;
  final bool isMuted;
  final bool isLocked;
  final bool isVisible;

  Map<String, Object?> toMap() => {
    'id': id,
    'sequence_id': sequenceId,
    'name': name,
    'type': type.name,
    'sort_order': order,
    'is_muted': isMuted ? 1 : 0,
    'is_locked': isLocked ? 1 : 0,
    'is_visible': isVisible ? 1 : 0,
  };

  factory Track.fromMap(Map<String, Object?> map) => Track(
    id: map['id']! as String,
    sequenceId: map['sequence_id']! as String,
    name: map['name']! as String,
    type: TrackType.values.byName(map['type']! as String),
    order: map['sort_order']! as int,
    isMuted: map['is_muted'] == 1,
    isLocked: map['is_locked'] == 1,
    isVisible: map['is_visible'] == 1,
  );

  Track copyWith({String? name, bool? isLocked, bool? isMuted, bool? isVisible}) =>
      Track(
        id: id,
        sequenceId: sequenceId,
        name: name ?? this.name,
        type: type,
        order: order,
        isMuted: isMuted ?? this.isMuted,
        isLocked: isLocked ?? this.isLocked,
        isVisible: isVisible ?? this.isVisible,
      );
}
