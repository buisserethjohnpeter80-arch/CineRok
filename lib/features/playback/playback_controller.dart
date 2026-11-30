import 'dart:io';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../../models/clip.dart';
import '../../models/media_asset.dart';
import '../../models/sequence.dart';

class CineRokPlaybackController extends ChangeNotifier {
  CineRokPlaybackController({
    required Sequence sequence,
    required List<Clip> clips,
    required this.media,
  }) : sequence = sequence,
       clips = List<Clip>.unmodifiable(clips);

  Sequence sequence;
  List<Clip> clips;
  final List<MediaAsset> media;

  VideoPlayerController? _activeController;
  VideoPlayerController? get activeController => _activeController;

  String? get activeAssetId => _activeAssetId;
  String? _activeAssetId;
  String? _activeClipId;
  int playheadUs = 0;
  bool isPlaying = false;
  bool isBuffering = false;
  Object? playbackError;
  Timer? _playbackTimer;
  DateTime? _lastTick;
  bool _seeking = false;

  void updateClips(List<Clip> updatedClips) {
    clips = List<Clip>.unmodifiable(updatedClips);
    notifyListeners();
  }

  void updateSequence(Sequence updatedSequence) {
    sequence = updatedSequence;
    playheadUs = playheadUs.clamp(0, sequence.durationUs).toInt();
    notifyListeners();
  }

  Future<void> initialize(int initialPlayheadUs) async {
    playheadUs = initialPlayheadUs.clamp(0, sequence.durationUs).toInt();
    await seek(playheadUs, loadOnly: true);
  }

  MediaAsset? assetForClip(Clip clip) {
    for (final asset in media) {
      if (asset.id == clip.mediaAssetId) return asset;
    }
    return null;
  }

  Clip? clipAt(int positionUs) {
    // Audio clips are deliberately excluded from the single-video preview.
    for (final clip in clips.reversed) {
      if (clip.type != ClipType.video && clip.type != ClipType.image) continue;
      if (clip.containsTimelinePosition(positionUs)) return clip;
    }
    return null;
  }

  Future<void> play() async {
    if (playheadUs >= sequence.durationUs) {
      await seek(0);
    }
    isPlaying = true;
    _lastTick = DateTime.now();
    await _activeController?.play();
    _playbackTimer ??= Timer.periodic(
      const Duration(milliseconds: 33),
      (_) => _tick(),
    );
    notifyListeners();
  }

  Future<void> _tick() async {
    if (!isPlaying || _seeking) return;
    final now = DateTime.now();
    final elapsed = now.difference(_lastTick ?? now).inMicroseconds;
    _lastTick = now;
    final clip = clipAt(playheadUs);
    if (clip != null &&
        clip.type == ClipType.video &&
        _activeClipId == clip.id &&
        _activeController?.value.isInitialized == true) {
      if (_activeController!.value.isCompleted) {
        playheadUs = clip.timelineEndUs;
      } else {
        playheadUs =
            clip.timelineStartUs +
            (_activeController!.value.position.inMicroseconds - clip.sourceInUs)
                .clamp(0, clip.durationUs)
                .toInt();
      }
    } else {
      playheadUs += elapsed;
    }
    if (playheadUs >= sequence.durationUs) {
      playheadUs = sequence.durationUs;
      await pause();
      return;
    }
    final nextClip = clipAt(playheadUs);
    if (nextClip?.type == ClipType.video && _activeClipId != nextClip!.id) {
      await seek(playheadUs, loadOnly: true);
      if (isPlaying) await _activeController?.play();
    } else if (nextClip?.type != ClipType.video && _activeController != null) {
      await _disposeActive();
    }
    notifyListeners();
  }

  Future<void> pause() async {
    await _activeController?.pause();
    isPlaying = false;
    _playbackTimer?.cancel();
    _playbackTimer = null;
    _lastTick = null;
    notifyListeners();
  }

  Future<void> seek(int positionUs, {bool loadOnly = false}) async {
    if (_seeking) return;
    _seeking = true;
    try {
      final clamped = positionUs.clamp(0, sequence.durationUs).toInt();
      playheadUs = clamped;
      final clip = clipAt(clamped);
      if (clip == null || clip.type != ClipType.video) {
        await _disposeActive();
        notifyListeners();
        return;
      }
      final asset = assetForClip(clip);
      if (asset == null || !await File(asset.path).exists()) {
        await _disposeActive();
        playbackError = 'Media file is missing.';
        notifyListeners();
        return;
      }
      if (_activeClipId != clip.id || _activeAssetId != asset.id) {
        await _disposeActive();
        final controller = VideoPlayerController.file(File(asset.path));
        _activeController = controller;
        _activeAssetId = asset.id;
        _activeClipId = clip.id;
        isBuffering = true;
        notifyListeners();
        try {
          await controller.initialize();
          controller.addListener(_onControllerChanged);
        } catch (error) {
          playbackError = error;
          await _disposeActive();
          notifyListeners();
          return;
        }
      }
      final sourceUs = clip.sourcePositionUs(clamped);
      await _activeController!.seekTo(Duration(microseconds: sourceUs));
      isBuffering = false;
      playbackError = null;
      if (isPlaying && !loadOnly) await _activeController!.play();
      notifyListeners();
    } finally {
      _seeking = false;
    }
  }

  void _onControllerChanged() {
    final controller = _activeController;
    if (controller == null) return;
    if (controller.value.isBuffering != isBuffering) {
      isBuffering = controller.value.isBuffering;
      notifyListeners();
    }
  }

  Future<void> nextClip() async {
    final next =
        clips
            .where(
              (clip) =>
                  clip.timelineStartUs > playheadUs &&
                  (clip.type == ClipType.video || clip.type == ClipType.image),
            )
            .toList()
          ..sort((a, b) => a.timelineStartUs.compareTo(b.timelineStartUs));
    if (next.isNotEmpty) await seek(next.first.timelineStartUs);
  }

  Future<void> previousClip() async {
    final previous =
        clips
            .where(
              (clip) =>
                  clip.timelineStartUs < playheadUs &&
                  (clip.type == ClipType.video || clip.type == ClipType.image),
            )
            .toList()
          ..sort((a, b) => b.timelineStartUs.compareTo(a.timelineStartUs));
    if (previous.isNotEmpty) {
      await seek(previous.first.timelineStartUs);
    } else {
      await seek(0);
    }
  }

  Future<void> _disposeActive() async {
    final controller = _activeController;
    _activeController = null;
    _activeAssetId = null;
    _activeClipId = null;
    if (controller != null) {
      controller.removeListener(_onControllerChanged);
      await controller.dispose();
    }
  }

  @override
  void dispose() {
    _playbackTimer?.cancel();
    _disposeActive();
    super.dispose();
  }
}
