import 'dart:io';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../../models/clip.dart';
import '../../models/media_asset.dart';
import '../../models/sequence.dart';
import '../../models/track.dart';

class CineRokPlaybackController extends ChangeNotifier {
  CineRokPlaybackController({
    required this.sequence,
    required List<Clip> clips,
    required List<Track> tracks,
    required this.media,
  }) : clips = List<Clip>.unmodifiable(clips),
       tracks = List<Track>.unmodifiable(tracks);

  Sequence sequence;
  List<Clip> clips;
  List<Track> tracks;
  List<MediaAsset> media;
  final Map<String, VideoPlayerController> _audioPlayers = {};
  Set<String> _activeAudioIds = {};
  bool _syncingAudio = false;
  int? _pendingAudioPositionUs;
  bool _pendingAudioForceSeek = false;
  DateTime _lastAudioSync = DateTime.fromMillisecondsSinceEpoch(0);

  VideoPlayerController? _activeController;
  VideoPlayerController? get activeController => _activeController;

  String? get activeAssetId => _activeAssetId;
  String? _activeAssetId;
  String? _activeClipId;
  int playheadUs = 0;
  int seekRevision = 0;
  bool isPlaying = false;
  bool isBuffering = false;
  Object? playbackError;
  Timer? _playbackTimer;
  DateTime? _lastTick;
  bool _seeking = false;
  int _activeEffectPreviewCount = 0;
  int? _queuedSeekPositionUs;
  bool _queuedSeekLoadOnly = false;
  Completer<void>? _queuedSeekCompleter;

  bool get _effectPreviewOwnsVisualPlayback => _activeEffectPreviewCount > 0;
  bool get _usesNativeVideoPreview => Platform.isAndroid || Platform.isIOS;

  Future<void> attachEffectPreview() async {
    _activeEffectPreviewCount++;
    if (_activeEffectPreviewCount != 1) return;
    final video = _activeController;
    if (video?.value.isInitialized == true) {
      // The native effect preview decodes the same source with the GPU effect
      // stack. Keep this decoder paused so the device does not render it twice.
      await video!.pause();
    }
  }

  Future<void> detachEffectPreview() async {
    if (_activeEffectPreviewCount == 0) return;
    _activeEffectPreviewCount--;
    if (_effectPreviewOwnsVisualPlayback) return;
    final clip = clipAt(playheadUs);
    final video = _activeController;
    if (clip?.type != ClipType.video ||
        video?.value.isInitialized != true ||
        _activeClipId != clip?.id) {
      return;
    }
    try {
      await video!.seekTo(
        Duration(microseconds: clip!.sourcePositionUs(playheadUs)),
      );
      await video.setPlaybackSpeed(clip.speed);
      await video.setVolume(clip.volume.clamp(0, 1).toDouble());
      if (isPlaying && !_effectPreviewOwnsVisualPlayback) {
        await video.play();
      }
    } catch (error) {
      playbackError = error;
      notifyListeners();
    }
  }

  void updateClips(List<Clip> updatedClips) {
    clips = List<Clip>.unmodifiable(updatedClips);
    notifyListeners();
  }

  Future<void> applyClipPlaybackSettings(Clip clip) async {
    try {
      final video = _activeController;
      if (_activeClipId == clip.id && video?.value.isInitialized == true) {
        await video!.setPlaybackSpeed(clip.speed);
        await video.setVolume(clip.volume.clamp(0, 1).toDouble());
      }
      final audio = _audioPlayers[clip.id];
      if (audio?.value.isInitialized == true) {
        await audio!.setPlaybackSpeed(clip.speed);
        await audio.setVolume(clip.volume.clamp(0, 1).toDouble());
      }
    } catch (error) {
      playbackError = error;
      notifyListeners();
    }
  }

  void updateMedia(List<MediaAsset> updatedMedia) {
    media = List<MediaAsset>.unmodifiable(updatedMedia);
    notifyListeners();
  }

  void updateSequence(Sequence updatedSequence) {
    sequence = updatedSequence;
    playheadUs = playheadUs.clamp(0, sequence.durationUs).toInt();
    notifyListeners();
  }

  Future<void> updateTracks(List<Track> updatedTracks) async {
    tracks = List<Track>.unmodifiable(updatedTracks);
    final wasPlaying = isPlaying;
    final previewClip = clipAt(playheadUs);
    final previewAsset = previewClip?.type == ClipType.video
        ? assetForClip(previewClip!)
        : null;
    final activeVideoReady =
        previewClip?.type == ClipType.video &&
        _activeClipId == previewClip!.id &&
        _activeAssetId == previewAsset?.id &&
        (_usesNativeVideoPreview ||
            _activeController?.value.isInitialized == true);
    if (previewClip?.id != _activeClipId ||
        (previewClip?.type == ClipType.video && !activeVideoReady) ||
        (previewClip?.type != ClipType.video && _activeController != null)) {
      await seek(playheadUs, loadOnly: true);
      if (wasPlaying &&
          previewClip?.type == ClipType.video &&
          !_effectPreviewOwnsVisualPlayback) {
        await _activeController?.play();
      }
    } else {
      _scheduleAudioSync(playheadUs, forceSeek: true);
      notifyListeners();
    }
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
    // Keep a video as the preview's base whenever one is active. PNG image
    // layers above it are composited separately by VideoPreview.
    final trackById = {for (final track in tracks) track.id: track};
    final activeVisuals = clips.where((clip) {
      if (clip.type != ClipType.video && clip.type != ClipType.image) {
        return false;
      }
      final track = trackById[clip.trackId];
      return track != null &&
          track.type == TrackType.video &&
          track.isVisible &&
          clip.containsTimelinePosition(positionUs);
    }).toList();
    activeVisuals.sort((first, second) {
      final firstOrder = trackById[first.trackId]!.order;
      final secondOrder = trackById[second.trackId]!.order;
      final trackOrder = secondOrder.compareTo(firstOrder);
      if (trackOrder != 0) return trackOrder;
      return second.timelineStartUs.compareTo(first.timelineStartUs);
    });
    final activeVideos = activeVisuals
        .where((clip) => clip.type == ClipType.video)
        .toList(growable: false);
    if (activeVideos.isNotEmpty) return activeVideos.first;
    return activeVisuals.lastOrNull;
  }

  Clip? topVisualClipAt(int positionUs) {
    final trackById = {for (final track in tracks) track.id: track};
    final activeVisuals = clips.where((clip) {
      if ((clip.type != ClipType.video && clip.type != ClipType.image) ||
          !clip.containsTimelinePosition(positionUs)) {
        return false;
      }
      final track = trackById[clip.trackId];
      return track != null && track.type == TrackType.video && track.isVisible;
    }).toList();
    activeVisuals.sort((first, second) {
      final trackOrder = trackById[second.trackId]!.order.compareTo(
        trackById[first.trackId]!.order,
      );
      if (trackOrder != 0) return trackOrder;
      return second.timelineStartUs.compareTo(first.timelineStartUs);
    });
    return activeVisuals.firstOrNull;
  }

  List<Clip> imageOverlayClipsAt(int positionUs, Clip? baseClip) {
    if (baseClip == null) return const [];
    final trackById = {for (final track in tracks) track.id: track};
    final baseOrder = trackById[baseClip.trackId]?.order ?? -1;
    final overlays = clips.where((clip) {
      if (clip.type != ClipType.image ||
          !clip.containsTimelinePosition(positionUs)) {
        return false;
      }
      final track = trackById[clip.trackId];
      return track != null &&
          track.type == TrackType.video &&
          track.isVisible &&
          (clip.id != baseClip.id && track.order > baseOrder);
    }).toList();
    overlays.sort((first, second) {
      final trackOrder = trackById[first.trackId]!.order.compareTo(
        trackById[second.trackId]!.order,
      );
      if (trackOrder != 0) return trackOrder;
      return first.timelineStartUs.compareTo(second.timelineStartUs);
    });
    return overlays;
  }

  Future<void> play() async {
    if (playheadUs >= sequence.durationUs) {
      await seek(0);
    }
    final visualClip = clipAt(playheadUs);
    if (visualClip?.id != _activeClipId) {
      await seek(playheadUs, loadOnly: true);
    }
    isPlaying = true;
    _lastTick = DateTime.now();
    _scheduleAudioSync(playheadUs, forceSeek: true);
    if (!_effectPreviewOwnsVisualPlayback) {
      await _activeController?.play();
    }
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
    if (_effectPreviewOwnsVisualPlayback && clip?.type == ClipType.video) {
      // Keep the edit timeline as the playback clock. Waiting for an async
      // position response from the native effect surface can freeze the
      // playhead if that response is delayed or repeated. The preview is
      // synchronized to this clock by EffectVideoPreview.sync().
      playheadUs += (elapsed * clip!.speed).round();
    } else if (clip != null &&
        clip.type == ClipType.video &&
        _activeClipId == clip.id &&
        _activeController?.value.isInitialized == true) {
      if (_activeController!.value.isCompleted) {
        playheadUs = clip.timelineEndUs;
      } else {
        playheadUs =
            clip.timelineStartUs +
            ((_activeController!.value.position.inMicroseconds -
                        clip.sourceInUs) /
                    clip.speed)
                .clamp(0, clip.timelineDurationUs)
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
    _scheduleAudioSync(playheadUs);
    if (nextClip?.type == ClipType.video && _activeClipId != nextClip!.id) {
      await seek(playheadUs, loadOnly: true);
      if (isPlaying) await _activeController?.play();
    } else if (nextClip?.type != ClipType.video && _activeController != null) {
      await _disposeActiveVideo();
    }
    notifyListeners();
  }

  Future<void> pause() async {
    await _activeController?.pause();
    for (final player in _audioPlayers.values) {
      await player.pause();
    }
    isPlaying = false;
    _playbackTimer?.cancel();
    _playbackTimer = null;
    _lastTick = null;
    notifyListeners();
  }

  Future<void> seek(int positionUs, {bool loadOnly = false}) async {
    if (_seeking) {
      _queuedSeekPositionUs = positionUs;
      _queuedSeekLoadOnly = loadOnly;
      return (_queuedSeekCompleter ??= Completer<void>()).future;
    }
    _seeking = true;
    try {
      final clamped = positionUs.clamp(0, sequence.durationUs).toInt();
      playheadUs = clamped;
      seekRevision++;
      _scheduleAudioSync(clamped, forceSeek: true);
      final clip = clipAt(clamped);
      if (clip == null || clip.type != ClipType.video) {
        await _disposeActiveVideo();
        notifyListeners();
        return;
      }
      final asset = assetForClip(clip);
      if (asset == null || !await File(asset.path).exists()) {
        await _disposeActiveVideo();
        playbackError = 'Media file is missing.';
        notifyListeners();
        return;
      }
      if (_usesNativeVideoPreview) {
        if (_activeClipId != clip.id ||
            _activeAssetId != asset.id ||
            _activeController != null) {
          await _disposeActiveVideo();
          _activeClipId = clip.id;
          _activeAssetId = asset.id;
        }
        isBuffering = false;
        playbackError = null;
        notifyListeners();
        return;
      }
      if (_activeClipId != clip.id ||
          _activeAssetId != asset.id ||
          _activeController?.value.isInitialized != true) {
        await _disposeActiveVideo();
        final controller = VideoPlayerController.file(
          File(asset.path),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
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
          await _disposeActiveVideo();
          notifyListeners();
          return;
        }
      }
      final sourceUs = clip.sourcePositionUs(clamped);
      await _activeController!.seekTo(Duration(microseconds: sourceUs));
      await _activeController!.setVolume(clip.volume.clamp(0, 1).toDouble());
      await _activeController!.setPlaybackSpeed(clip.speed);
      isBuffering = false;
      playbackError = null;
      if (isPlaying && !loadOnly && !_effectPreviewOwnsVisualPlayback) {
        await _activeController!.play();
      }
      notifyListeners();
    } finally {
      _seeking = false;
      final queuedPositionUs = _queuedSeekPositionUs;
      if (queuedPositionUs != null) {
        final queuedLoadOnly = _queuedSeekLoadOnly;
        final completer = _queuedSeekCompleter;
        _queuedSeekPositionUs = null;
        _queuedSeekCompleter = null;
        try {
          await seek(queuedPositionUs, loadOnly: queuedLoadOnly);
          completer?.complete();
        } catch (error, stackTrace) {
          completer?.completeError(error, stackTrace);
        }
      }
    }
  }

  void _scheduleAudioSync(int positionUs, {bool forceSeek = false}) {
    if (_syncingAudio) {
      _pendingAudioPositionUs = positionUs;
      _pendingAudioForceSeek = _pendingAudioForceSeek || forceSeek;
      return;
    }
    unawaited(_syncAudioAt(positionUs, forceSeek: forceSeek));
  }

  Future<void> _syncAudioAt(int positionUs, {bool forceSeek = false}) async {
    if (_syncingAudio) return;
    final activeClips = clips.where((clip) {
      if (clip.type != ClipType.audio ||
          !clip.containsTimelinePosition(positionUs)) {
        return false;
      }
      final track = tracks.where((item) => item.id == clip.trackId).firstOrNull;
      return track != null && !track.isMuted;
    }).toList();
    final activeIds = activeClips.map((clip) => clip.id).toSet();
    final idsChanged =
        !_activeAudioIds.containsAll(activeIds) ||
        !activeIds.containsAll(_activeAudioIds);
    final needsResync =
        DateTime.now().difference(_lastAudioSync) > const Duration(seconds: 1);
    if (!forceSeek && !idsChanged && !needsResync) return;
    _syncingAudio = true;
    _lastAudioSync = DateTime.now();
    try {
      for (final staleId
          in _audioPlayers.keys
              .where((id) => !activeIds.contains(id))
              .toList()) {
        final stale = _audioPlayers.remove(staleId)!;
        await stale.dispose();
      }
      _activeAudioIds = activeIds;
      for (final clip in activeClips) {
        VideoPlayerController? player;
        try {
          final asset = assetForClip(clip);
          if (asset == null || !await File(asset.path).exists()) continue;
          player = _audioPlayers[clip.id];
          if (player == null) {
            player = VideoPlayerController.file(
              File(asset.path),
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
            );
            _audioPlayers[clip.id] = player;
            await player.initialize();
          }
          await player.setVolume(
            (clip.volume / activeClips.length).clamp(0, 1).toDouble(),
          );
          await player.setPlaybackSpeed(clip.speed);
          if (forceSeek || idsChanged) {
            await player.seekTo(
              Duration(microseconds: clip.sourcePositionUs(positionUs)),
            );
          }
          if (isPlaying) {
            await player.play();
          } else {
            await player.pause();
          }
        } catch (error) {
          playbackError = error;
          if (player != null && !player.value.isInitialized) {
            _audioPlayers.remove(clip.id);
            await player.dispose();
          }
        }
      }
    } catch (error) {
      playbackError = error;
    } finally {
      _syncingAudio = false;
      final pendingPositionUs = _pendingAudioPositionUs;
      if (pendingPositionUs != null) {
        final pendingForceSeek = _pendingAudioForceSeek;
        _pendingAudioPositionUs = null;
        _pendingAudioForceSeek = false;
        _scheduleAudioSync(pendingPositionUs, forceSeek: pendingForceSeek);
      }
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

  Future<void> _disposeActiveVideo() async {
    final controller = _activeController;
    _activeController = null;
    _activeAssetId = null;
    _activeClipId = null;
    isBuffering = false;
    if (controller != null) {
      controller.removeListener(_onControllerChanged);
      await controller.dispose();
    }
  }

  Future<void> _disposeAllPlayers() async {
    await _disposeActiveVideo();
    _activeAudioIds = {};
    final audioPlayers = _audioPlayers.values.toList();
    _audioPlayers.clear();
    await Future.wait(audioPlayers.map((player) => player.dispose()));
  }

  @override
  void dispose() {
    _playbackTimer?.cancel();
    unawaited(_disposeAllPlayers());
    super.dispose();
  }
}
