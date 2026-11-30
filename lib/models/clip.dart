
enum ClipType { video, image, audio, text, effect }

class Clip {
  const Clip({
    required this.id,
    required this.trackId,
    required this.mediaAssetId,
    required this.type,
    required this.name,
    required this.timelineStartUs,
    required this.sourceInUs,
    required this.sourceOutUs,
  });

  final String id;
  final String trackId;
  final String mediaAssetId;
  final ClipType type;
  final String name;
  final int timelineStartUs;
  final int sourceInUs;
  final int sourceOutUs;

  int get durationUs => sourceOutUs - sourceInUs;
  int get timelineEndUs => timelineStartUs + durationUs;

  bool containsTimelinePosition(int positionUs) =>
      positionUs >= timelineStartUs && positionUs < timelineEndUs;

  int sourcePositionUs(int playheadUs) =>
      sourceInUs + (playheadUs - timelineStartUs);

  Map<String, Object?> toMap() => {
    'id': id,
    'track_id': trackId,
    'media_asset_id': mediaAssetId,
    'type': type.name,
    'name': name,
    'timeline_start_us': timelineStartUs,
    'source_in_us': sourceInUs,
    'source_out_us': sourceOutUs,
  };

  factory Clip.fromMap(Map<String, Object?> map) => Clip(
    id: map['id']! as String,
    trackId: map['track_id']! as String,
    mediaAssetId: map['media_asset_id']! as String,
    type: ClipType.values.byName(map['type']! as String),
    name: map['name']! as String,
    timelineStartUs: map['timeline_start_us']! as int,
    sourceInUs: map['source_in_us']! as int,
    sourceOutUs: map['source_out_us']! as int,
  );

  Clip copyWith({String? trackId, int? timelineStartUs}) => Clip(
    id: id,
    trackId: trackId ?? this.trackId,
    mediaAssetId: mediaAssetId,
    type: type,
    name: name,
    timelineStartUs: timelineStartUs ?? this.timelineStartUs,
    sourceInUs: sourceInUs,
    sourceOutUs: sourceOutUs,
  );
}
