import '../../models/clip.dart';
import '../../models/track.dart';

class TimelineEngine {
  const TimelineEngine();

  double timeToPixels(int timeUs, double pixelsPerSecond) =>
      timeUs / 1000000 * pixelsPerSecond;

  int pixelsToTime(double pixels, double pixelsPerSecond) {
    if (pixelsPerSecond <= 0) return 0;
    return (pixels / pixelsPerSecond * 1000000).round();
  }

  int clipDurationUs(int sourceInUs, int sourceOutUs) =>
      sourceOutUs - sourceInUs;

  int timelineEndUs(Clip clip) => clip.timelineEndUs;

  int sourcePositionUs(Clip clip, int playheadUs) =>
      clip.sourcePositionUs(playheadUs);

  Clip? activeClip(List<Clip> clips, int playheadUs) {
    for (final clip in clips.reversed) {
      if (clip.containsTimelinePosition(playheadUs)) return clip;
    }
    return null;
  }

  bool canMoveClip({
    required Clip clip,
    required Track destinationTrack,
    required int newStartUs,
    required List<Clip> trackClips,
  }) {
    if (destinationTrack.isLocked) return false;
    if (newStartUs < 0) return false;
    final compatible = switch (destinationTrack.type) {
      TrackType.video =>
        clip.type == ClipType.video || clip.type == ClipType.image,
      TrackType.audio => clip.type == ClipType.audio,
      TrackType.text => clip.type == ClipType.text,
      TrackType.effects => clip.type == ClipType.effect,
    };
    if (!compatible) return false;
    final newEndUs = newStartUs + clip.timelineDurationUs;
    for (final other in trackClips) {
      if (other.id == clip.id) continue;
      if (newStartUs < other.timelineEndUs &&
          newEndUs > other.timelineStartUs) {
        return false;
      }
    }
    return true;
  }

  int snapTimeUs(
    int candidateUs,
    int playheadUs,
    List<Clip> clips,
    double pixelsPerSecond,
    bool snappingEnabled,
  ) {
    if (!snappingEnabled) return candidateUs;
    final toleranceUs = (12 / pixelsPerSecond * 1000000)
        .clamp(50000, 250000)
        .round();
    final points = <int>{0, playheadUs};
    for (final clip in clips) {
      points.add(clip.timelineStartUs);
      points.add(clip.timelineEndUs);
    }
    int? nearest;
    int nearestDistance = toleranceUs + 1;
    for (final point in points) {
      final distance = (candidateUs - point).abs();
      if (distance <= toleranceUs && distance < nearestDistance) {
        nearest = point;
        nearestDistance = distance;
      }
    }
    return nearest ?? candidateUs;
  }
}
