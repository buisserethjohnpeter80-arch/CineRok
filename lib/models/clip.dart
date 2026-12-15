import 'dart:convert';

import 'text_clip_style.dart';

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
    this.volume = 1,
    this.speed = 1,
    this.cropScale = 1,
    this.opacity = 1,
    this.rotationDegrees = 0,
    this.isReversed = false,
    this.textContent,
    this.textStyle,
    this.animationIn,
    this.animationOut,
    this.animationLoop,
  });

  final String id;
  final String trackId;
  final String? mediaAssetId;
  final ClipType type;
  final String name;
  final int timelineStartUs;
  final int sourceInUs;
  final int sourceOutUs;
  final double volume;
  final double speed;
  final double cropScale;
  final double opacity;
  final int rotationDegrees;
  final bool isReversed;
  final String? textContent;
  final TextClipStyle? textStyle;
  final Map<String, Object?>? animationIn;
  final Map<String, Object?>? animationOut;
  final Map<String, Object?>? animationLoop;

  int get durationUs => sourceOutUs - sourceInUs;
  int get timelineDurationUs => (durationUs / speed).round();
  int get timelineEndUs => timelineStartUs + timelineDurationUs;

  bool containsTimelinePosition(int positionUs) =>
      positionUs >= timelineStartUs && positionUs < timelineEndUs;

  int sourcePositionUs(int playheadUs) =>
      sourceInUs + ((playheadUs - timelineStartUs) * speed).round();

  Map<String, Object?> toMap() => {
    'id': id,
    'track_id': trackId,
    'media_asset_id': mediaAssetId,
    'type': type.name,
    'name': name,
    'timeline_start_us': timelineStartUs,
    'source_in_us': sourceInUs,
    'source_out_us': sourceOutUs,
    'volume': volume,
    'speed': speed,
    'crop_scale': cropScale,
    'opacity': opacity,
    'rotation_degrees': rotationDegrees,
    'is_reversed': isReversed ? 1 : 0,
    'text_content': textContent,
    'text_style_json': textStyle == null
        ? null
        : jsonEncode(textStyle!.toMap()),
    'animation_in_json': animationIn == null ? null : jsonEncode(animationIn),
    'animation_out_json': animationOut == null
        ? null
        : jsonEncode(animationOut),
    'animation_loop_json': animationLoop == null
        ? null
        : jsonEncode(animationLoop),
  };

  factory Clip.fromMap(Map<String, Object?> map) => Clip(
    id: map['id']! as String,
    trackId: map['track_id']! as String,
    mediaAssetId: map['media_asset_id'] as String?,
    type: ClipType.values.byName(map['type']! as String),
    name: map['name']! as String,
    timelineStartUs: map['timeline_start_us']! as int,
    sourceInUs: map['source_in_us']! as int,
    sourceOutUs: map['source_out_us']! as int,
    volume: (map['volume'] as num?)?.toDouble() ?? 1,
    speed: (map['speed'] as num?)?.toDouble() ?? 1,
    cropScale: (map['crop_scale'] as num?)?.toDouble() ?? 1,
    opacity: (map['opacity'] as num?)?.toDouble() ?? 1,
    rotationDegrees: (map['rotation_degrees'] as num?)?.toInt() ?? 0,
    isReversed: map['is_reversed'] == 1,
    textContent: map['text_content'] as String?,
    textStyle: _textStyleFromJson(map['text_style_json'] as String?),
    animationIn: _mapFromJson(map['animation_in_json'] as String?),
    animationOut: _mapFromJson(map['animation_out_json'] as String?),
    animationLoop: _mapFromJson(map['animation_loop_json'] as String?),
  );

  static Map<String, Object?>? _mapFromJson(String? json) {
    if (json == null || json.isEmpty) return null;
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map) return Map<String, Object?>.from(decoded);
    } catch (_) {}
    return null;
  }

  static TextClipStyle? _textStyleFromJson(String? json) {
    if (json == null || json.isEmpty) return null;
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map<String, dynamic>) {
        return TextClipStyle.fromMap(decoded);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Clip copyWith({
    String? id,
    String? trackId,
    String? mediaAssetId,
    String? name,
    int? timelineStartUs,
    int? sourceInUs,
    int? sourceOutUs,
    double? volume,
    double? speed,
    double? cropScale,
    double? opacity,
    int? rotationDegrees,
    bool? isReversed,
    String? textContent,
    TextClipStyle? textStyle,
    Map<String, Object?>? animationIn,
    Map<String, Object?>? animationOut,
    Map<String, Object?>? animationLoop,
  }) => Clip(
    id: id ?? this.id,
    trackId: trackId ?? this.trackId,
    mediaAssetId: mediaAssetId ?? this.mediaAssetId,
    type: type,
    name: name ?? this.name,
    timelineStartUs: timelineStartUs ?? this.timelineStartUs,
    sourceInUs: sourceInUs ?? this.sourceInUs,
    sourceOutUs: sourceOutUs ?? this.sourceOutUs,
    volume: volume ?? this.volume,
    speed: speed ?? this.speed,
    cropScale: cropScale ?? this.cropScale,
    opacity: opacity ?? this.opacity,
    rotationDegrees: rotationDegrees ?? this.rotationDegrees,
    isReversed: isReversed ?? this.isReversed,
    textContent: textContent ?? this.textContent,
    textStyle: textStyle ?? this.textStyle,
    animationIn: animationIn ?? this.animationIn,
    animationOut: animationOut ?? this.animationOut,
    animationLoop: animationLoop ?? this.animationLoop,
  );
}
