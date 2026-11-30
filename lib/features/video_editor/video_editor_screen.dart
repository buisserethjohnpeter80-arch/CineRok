import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/clip.dart' as timeline;
import '../../models/project.dart';
import '../../models/media_asset.dart';
import '../../models/sequence.dart';
import '../../models/track.dart';
import '../../models/video_effect.dart';
import '../media_selector/media_selector_service.dart';
import '../export_manager/export_manager.dart';
import '../../services/project_service.dart';
import '../../services/thumbnail_service.dart';
import '../../theme/app_theme.dart';
import '../playback/playback_controller.dart';
import '../playback/video_preview.dart';
import '../timeline/timeline_engine.dart';

enum _MediaPickerAction { importFile }

enum _ClipAction {
  cut,
  copy,
  paste,
  duplicate,
  split,
  delete,
  volume,
  speed,
  crop,
  opacity,
  rotation,
  reverse,
  effect,
  toggleSnapping,
}

class VideoEditorScreen extends StatefulWidget {
  const VideoEditorScreen({
    required this.project,
    required this.projectService,
    required this.mediaSelector,
    super.key,
  });

  final Project project;
  final ProjectService projectService;
  final MediaSelectorService mediaSelector;

  @override
  State<VideoEditorScreen> createState() => _VideoEditorScreenState();
}

class _VideoEditorScreenState extends State<VideoEditorScreen>
    with WidgetsBindingObserver {
  Sequence? _sequence;
  List<Track> _tracks = const [];
  List<timeline.Clip> _clips = const [];
  List<MediaAsset> _mediaAssets = const [];
  Map<String, String> _effectsByClip = const {};
  CineRokPlaybackController? _playback;
  final TimelineEngine _timelineEngine = const TimelineEngine();
  final ThumbnailService _thumbnailService = ThumbnailService();
  final ExportManager _exportManager = const ExportManager();
  double _pixelsPerSecond = 180;
  bool _snappingEnabled = true;
  timeline.Clip? _selectedClip;
  timeline.Clip? _clipClipboard;
  Track? _selectedTrack;
  String _aspectRatio = 'original';
  bool _isLoading = true;
  bool _isExporting = false;
  DateTime _lastPlayheadSave = DateTime.fromMillisecondsSinceEpoch(0);
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _aspectRatio = widget.project.aspectRatio;
    _mediaAssets = widget.project.media;
    _loadTimeline();
  }

  Future<void> _loadTimeline() async {
    try {
      final repository = widget.projectService.timelineRepository;
      if (repository == null) {
        throw StateError('Timeline database unavailable.');
      }
      var data = await repository.load(widget.project.id);
      data ??= await repository.createInitial(widget.project);
      final effects = await repository.loadClipEffects(data.sequence.id);
      if (!mounted) return;
      setState(() {
        _sequence = data!.sequence;
        _tracks = data.tracks;
        _clips = data.clips;
        _effectsByClip = effects;
        _selectedTrack = _tracks.isNotEmpty ? _tracks.first : null;
        _aspectRatio = data.sequence.aspectRatio;
        _isLoading = false;
      });
      _playback = CineRokPlaybackController(
        sequence: data.sequence,
        clips: data.clips,
        tracks: data.tracks,
        media: _mediaAssets,
      );
      _playback!.addListener(_playbackChanged);
      await _playback!.initialize(widget.project.playheadUs);
      _playbackChanged();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _isLoading = false;
      });
    }
  }

  void _playbackChanged() {
    if (!mounted) return;
    setState(() {});
    final now = DateTime.now();
    if (_playback?.isPlaying == true &&
        now.difference(_lastPlayheadSave) >= const Duration(seconds: 1)) {
      _lastPlayheadSave = now;
      widget.projectService.timelineRepository?.savePlayhead(
        widget.project.id,
        _playback!.playheadUs,
      );
    }
  }

  void _togglePlayback() {
    final playback = _playback;
    if (playback == null) return;
    if (playback.isPlaying) {
      playback.pause();
    } else {
      playback.play();
    }
  }

  Future<void> _seek(int positionUs) async {
    await _playback?.seek(positionUs);
    if (_sequence != null) {
      await widget.projectService.timelineRepository?.savePlayhead(
        widget.project.id,
        positionUs,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      await _playback?.pause();
      await widget.projectService.timelineRepository?.savePlayhead(
        widget.project.id,
        _playback?.playheadUs ?? 0,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playback?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () async {
            final navigator = Navigator.of(context);
            await _playback?.pause();
            await widget.projectService.timelineRepository?.savePlayhead(
              widget.project.id,
              _playback?.playheadUs ?? 0,
            );
            if (!mounted) return;
            navigator.pop();
          },
          icon: const Icon(Icons.arrow_back, size: 21),
        ),
        title: Text(
          widget.project.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        actions: [
          _AspectRatioMenu(value: _aspectRatio, onChanged: _changeAspectRatio),
          IconButton(
            tooltip: 'Undo',
            onPressed: null,
            icon: const Icon(Icons.undo, size: 20),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: null,
            icon: const Icon(Icons.redo, size: 20),
          ),
          IconButton(
            tooltip: 'Export',
            onPressed: _isExporting ? null : _exportProject,
            icon: _isExporting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_outlined, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : _loadError != null
            ? Center(
                child: Text(
                  'Could not open editor: $_loadError',
                  style: const TextStyle(color: AppColors.secondaryText),
                ),
              )
            : Column(
                children: [
                  Expanded(
                    flex: 7,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: VideoPreview(
                        controller: _playback!,
                        projectAspectRatio: _aspectRatio,
                        projectClips: _clips,
                        media: _mediaAssets,
                        thumbnailService: _thumbnailService,
                        effectPreset:
                            _effectsByClip[_playback!
                                .clipAt(_playback!.playheadUs)
                                ?.id] ??
                            'none',
                      ),
                    ),
                  ),
                  _PlaybackControls(
                    playback: _playback!,
                    sequenceDurationUs: _sequence!.durationUs,
                    onPlayPause: _togglePlayback,
                    onSeek: _seek,
                    onPrevious: _playback!.previousClip,
                    onNext: _playback!.nextClip,
                    onFullscreen: _openFullscreen,
                  ),
                  Expanded(
                    flex: 6,
                    child: _TimelineArea(
                      sequence: _sequence!,
                      tracks: _tracks,
                      clips: _clips,
                      effectsByClip: _effectsByClip,
                      selectedClip: _selectedClip,
                      selectedTrack: _selectedTrack,
                      pixelsPerSecond: _pixelsPerSecond,
                      snappingEnabled: _snappingEnabled,
                      playheadUs: _playback!.playheadUs,
                      engine: _timelineEngine,
                      onSeek: _seek,
                      onSelectClip: (clip) {
                        setState(() {
                          _selectedClip = _selectedClip?.id == clip.id
                              ? null
                              : clip;
                          _selectedTrack = _tracks
                              .where((track) => track.id == clip.trackId)
                              .firstOrNull;
                        });
                      },
                      onSelectTrack: (track) => setState(() {
                        _selectedTrack = track;
                        _selectedClip = null;
                      }),
                      onTrackLongPress: _showTrackOptions,
                      onClearSelection: () =>
                          setState(() => _selectedClip = null),
                      onMoveClip: _moveClip,
                      onZoomChanged: (value) =>
                          setState(() => _pixelsPerSecond = value),
                      onAddTrack: _addTrack,
                      onAddMedia: _addMediaToTrack,
                      onClipAction: _handleClipAction,
                      canPaste: _clipClipboard != null,
                    ),
                  ),
                  _EditingToolbar(
                    selectedClip: _selectedClip,
                    selectedTrack: _selectedTrack,
                    onLockTrack: _toggleTrackLock,
                    onMuteTrack: _toggleTrackMute,
                    onRenameTrack: _renameTrack,
                    onDeleteTrack: _deleteTrack,
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _changeAspectRatio(String value) async {
    setState(() => _aspectRatio = value);
    if (_sequence != null) {
      await widget.projectService.timelineRepository?.saveAspectRatio(
        widget.project.id,
        _sequence!.id,
        value,
      );
      setState(() {
        _sequence = _sequence!.copyWith(aspectRatio: value);
      });
    }
  }

  Future<void> _moveClip(
    timeline.Clip clip,
    Track destination,
    int startUs,
  ) async {
    if (destination.isLocked) return;
    final trackClips = _clips
        .where((item) => item.trackId == destination.id)
        .toList();
    var snapped = startUs;
    if (_snappingEnabled) {
      snapped = _timelineEngine.snapTimeUs(
        startUs,
        _playback?.playheadUs ?? 0,
        trackClips,
        _pixelsPerSecond,
        true,
      );
    }
    if (!_timelineEngine.canMoveClip(
      clip: clip,
      destinationTrack: destination,
      newStartUs: snapped,
      trackClips: trackClips,
    )) {
      return;
    }
    final moved = clip.copyWith(
      trackId: destination.id,
      timelineStartUs: snapped,
    );
    final updatedClips = [
      for (final item in _clips)
        if (item.id == clip.id) moved else item,
    ];
    final durationUs = updatedClips.fold<int>(
      0,
      (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
    );
    final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
    setState(() {
      _clips = updatedClips;
      _sequence = updatedSequence;
      _selectedClip = moved;
    });
    _playback?.updateClips(updatedClips);
    _playback?.updateSequence(updatedSequence);
    await widget.projectService.timelineRepository?.saveMoves([moved]);
    await widget.projectService.timelineRepository?.saveDuration(
      updatedSequence.id,
      durationUs,
    );
  }

  Future<void> _handleClipAction(_ClipAction action) async {
    final clip = _selectedClip;
    switch (action) {
      case _ClipAction.cut:
        if (clip == null) return;
        if (_tracks.any(
          (track) => track.id == clip.trackId && track.isLocked,
        )) {
          _showActionMessage('Unlock the clip track before editing it.');
          return;
        }
        _clipClipboard = clip;
        await _deleteClip(clip);
      case _ClipAction.copy:
        if (clip == null) return;
        setState(() => _clipClipboard = clip);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clip copied. Choose Paste to add it.')),
        );
      case _ClipAction.paste:
        final copied = _clipClipboard;
        if (copied != null) await _pasteClip(copied);
      case _ClipAction.duplicate:
        if (clip != null) {
          await _pasteClip(clip, startUs: clip.timelineEndUs);
        }
      case _ClipAction.split:
        if (clip != null) await _splitClip(clip);
      case _ClipAction.delete:
        if (clip != null) await _deleteClip(clip);
      case _ClipAction.volume:
        if (clip != null) await _editClipSlider(clip, _ClipAction.volume);
      case _ClipAction.speed:
        if (clip != null) await _editClipSlider(clip, _ClipAction.speed);
      case _ClipAction.crop:
        if (clip != null) await _editClipSlider(clip, _ClipAction.crop);
      case _ClipAction.opacity:
        if (clip != null) await _editClipSlider(clip, _ClipAction.opacity);
      case _ClipAction.rotation:
        if (clip != null) await _editClipRotation(clip);
      case _ClipAction.reverse:
        _showActionMessage('Reverse playback is not available yet.');
      case _ClipAction.effect:
        if (clip != null) await _chooseClipEffect(clip);
      case _ClipAction.toggleSnapping:
        setState(() => _snappingEnabled = !_snappingEnabled);
    }
  }

  int _nextFreeStartUs(
    String trackId,
    int requestedStartUs,
    int durationUs, {
    String? excludingClipId,
  }) {
    final ordered =
        _clips
            .where(
              (item) => item.trackId == trackId && item.id != excludingClipId,
            )
            .toList()
          ..sort((a, b) => a.timelineStartUs.compareTo(b.timelineStartUs));
    var startUs = requestedStartUs < 0 ? 0 : requestedStartUs;
    for (final item in ordered) {
      if (item.timelineEndUs <= startUs) continue;
      if (startUs + durationUs <= item.timelineStartUs) return startUs;
      startUs = item.timelineEndUs;
    }
    return startUs;
  }

  Future<void> _pasteClip(timeline.Clip source, {int? startUs}) async {
    final repository = widget.projectService.timelineRepository;
    final track = _tracks
        .where((item) => item.id == source.trackId)
        .firstOrNull;
    if (repository == null || track == null || track.isLocked) {
      _showActionMessage('Unlock the clip track before editing it.');
      return;
    }
    final destinationStartUs = _nextFreeStartUs(
      track.id,
      startUs ?? (_playback?.playheadUs ?? 0),
      source.timelineDurationUs,
    );
    final pasted = source.copyWith(
      id: '${source.id}_copy_${DateTime.now().microsecondsSinceEpoch}',
      timelineStartUs: destinationStartUs,
    );
    try {
      await repository.insertClip(pasted);
      final effect = _effectsByClip[source.id];
      final effectTrack = _tracks
          .where((item) => item.type == TrackType.effects)
          .firstOrNull;
      if (effect != null && effectTrack != null) {
        await repository.saveClipEffect(
          clipId: pasted.id,
          effectTrackId: effectTrack.id,
          preset: effect,
        );
      }
      final updatedClips = [..._clips, pasted];
      final durationUs = updatedClips.fold<int>(
        0,
        (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
      );
      final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
      await repository.saveDuration(updatedSequence.id, durationUs);
      if (!mounted) return;
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = pasted;
        _selectedTrack = track;
        if (effect != null) {
          _effectsByClip = {..._effectsByClip, pasted.id: effect};
        }
      });
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
      await _seek(destinationStartUs);
    } catch (error) {
      _showActionMessage('Could not paste clip: $error');
    }
  }

  Future<void> _splitClip(timeline.Clip clip) async {
    final repository = widget.projectService.timelineRepository;
    final track = _tracks.where((item) => item.id == clip.trackId).firstOrNull;
    if (track?.isLocked ?? false) {
      _showActionMessage('Unlock the clip track before editing it.');
      return;
    }
    final playheadUs = _playback?.playheadUs ?? 0;
    if (repository == null ||
        playheadUs <= clip.timelineStartUs ||
        playheadUs >= clip.timelineEndUs) {
      _showActionMessage('Move the playhead inside the clip to split it.');
      return;
    }
    final splitSourceUs = clip
        .sourcePositionUs(playheadUs)
        .clamp(clip.sourceInUs + 1, clip.sourceOutUs - 1)
        .toInt();
    final firstHalf = clip.copyWith(sourceOutUs: splitSourceUs);
    final secondHalf = clip.copyWith(
      id: '${clip.id}_split_${DateTime.now().microsecondsSinceEpoch}',
      timelineStartUs: playheadUs,
      sourceInUs: splitSourceUs,
    );
    try {
      await repository.splitClip(firstHalf, secondHalf);
      final effect = _effectsByClip[clip.id];
      final effectTrack = _tracks
          .where((item) => item.type == TrackType.effects)
          .firstOrNull;
      if (effect != null && effectTrack != null) {
        await repository.saveClipEffect(
          clipId: secondHalf.id,
          effectTrackId: effectTrack.id,
          preset: effect,
        );
      }
      final updatedClips = [
        for (final item in _clips)
          if (item.id == clip.id) firstHalf else item,
        secondHalf,
      ];
      final durationUs = updatedClips.fold<int>(
        0,
        (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
      );
      final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
      await repository.saveDuration(updatedSequence.id, durationUs);
      if (!mounted) return;
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = secondHalf;
        if (effect != null) {
          _effectsByClip = {..._effectsByClip, secondHalf.id: effect};
        }
      });
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
    } catch (error) {
      _showActionMessage('Could not split clip: $error');
    }
  }

  Future<void> _deleteClip(timeline.Clip clip) async {
    final repository = widget.projectService.timelineRepository;
    if (repository == null) return;
    final track = _tracks.where((item) => item.id == clip.trackId).firstOrNull;
    if (track?.isLocked ?? false) {
      _showActionMessage('Unlock the clip track before editing it.');
      return;
    }
    try {
      await repository.deleteClip(clip.id);
      final updatedClips = _clips.where((item) => item.id != clip.id).toList();
      final durationUs = updatedClips.fold<int>(
        0,
        (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
      );
      final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
      await repository.saveDuration(updatedSequence.id, durationUs);
      if (!mounted) return;
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = null;
        _effectsByClip = Map.from(_effectsByClip)..remove(clip.id);
      });
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
      _showActionMessage('Clip deleted.');
    } catch (error) {
      _showActionMessage('Could not delete clip: $error');
    }
  }

  Future<void> _editClipSlider(timeline.Clip clip, _ClipAction property) async {
    final settings = switch (property) {
      _ClipAction.volume => (
        title: 'Volume',
        min: 0.0,
        max: 1.0,
        value: clip.volume,
      ),
      _ClipAction.speed => (
        title: 'Speed',
        min: 0.25,
        max: 4.0,
        value: clip.speed,
      ),
      _ClipAction.crop => (
        title: 'Crop / zoom',
        min: 1.0,
        max: 3.0,
        value: clip.cropScale,
      ),
      _ClipAction.opacity => (
        title: 'Opacity',
        min: 0.0,
        max: 1.0,
        value: clip.opacity,
      ),
      _ => throw ArgumentError.value(property, 'property'),
    };
    var value = settings.value.clamp(settings.min, settings.max).toDouble();
    final result = await showDialog<double>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(settings.title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Slider(
                value: value,
                min: settings.min,
                max: settings.max,
                onChanged: (next) => setDialogState(() => value = next),
              ),
              Text(_formatAdjustment(property, value)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, value),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final updated = switch (property) {
      _ClipAction.volume => clip.copyWith(volume: result),
      _ClipAction.speed => clip.copyWith(speed: result),
      _ClipAction.crop => clip.copyWith(cropScale: result),
      _ClipAction.opacity => clip.copyWith(opacity: result),
      _ => clip,
    };
    await _updateClipSettings(updated);
  }

  String _formatAdjustment(_ClipAction property, double value) =>
      switch (property) {
        _ClipAction.volume => '${(value * 100).round()}%',
        _ClipAction.speed => '${value.toStringAsFixed(2)}×',
        _ClipAction.crop => '${value.toStringAsFixed(1)}×',
        _ClipAction.opacity => '${(value * 100).round()}%',
        _ => value.toStringAsFixed(0),
      };

  Future<void> _editClipRotation(timeline.Clip clip) async {
    final degrees = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in [0, 90, 180, 270])
              ListTile(
                title: Text('$value°'),
                trailing: clip.rotationDegrees == value
                    ? const Icon(Icons.check, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.pop(context, value),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (degrees == null) return;
    await _updateClipSettings(clip.copyWith(rotationDegrees: degrees));
  }

  Future<void> _updateClipSettings(timeline.Clip updated) async {
    final repository = widget.projectService.timelineRepository;
    final track = _tracks
        .where((item) => item.id == updated.trackId)
        .firstOrNull;
    if (repository == null || track == null || track.isLocked) {
      _showActionMessage('Unlock the clip track before editing it.');
      return;
    }
    final orderedClips =
        _clips
            .where((item) => item.trackId == track.id && item.id != updated.id)
            .toList()
          ..sort((a, b) => a.timelineStartUs.compareTo(b.timelineStartUs));
    final shiftedById = <String, timeline.Clip>{};
    var cursorUs = updated.timelineEndUs;
    for (final item in orderedClips) {
      if (item.timelineStartUs < updated.timelineStartUs) {
        if (item.timelineEndUs > updated.timelineStartUs) {
          _showActionMessage('The clip overlaps existing media on its track.');
          return;
        }
        continue;
      }
      if (item.timelineStartUs < cursorUs) {
        final shifted = item.copyWith(timelineStartUs: cursorUs);
        shiftedById[item.id] = shifted;
        cursorUs = shifted.timelineEndUs;
      } else {
        cursorUs = item.timelineEndUs;
      }
    }
    try {
      final shiftedClips = shiftedById.values.toList();
      await repository.saveClipAndMoves(updated, shiftedClips);
      final updatedClips = [
        for (final item in _clips)
          shiftedById[item.id] ?? (item.id == updated.id ? updated : item),
      ];
      final durationUs = updatedClips.fold<int>(
        0,
        (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
      );
      final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
      await repository.saveDuration(updatedSequence.id, durationUs);
      if (!mounted) return;
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = updated;
      });
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
      await _playback?.seek(_playback!.playheadUs, loadOnly: true);
    } catch (error) {
      _showActionMessage('Could not apply clip changes: $error');
    }
  }

  Future<void> _chooseClipEffect(timeline.Clip clip) async {
    final effect = await showModalBottomSheet<CineRokEffect>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final effect in CineRokEffect.values)
              ListTile(
                title: Text(effect.label),
                trailing: _effectForClip(clip) == effect.name
                    ? const Icon(Icons.check, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.pop(context, effect),
              ),
          ],
        ),
      ),
    );
    if (effect != null) await _setClipEffect(clip, effect);
  }

  String _effectForClip(timeline.Clip clip) =>
      _effectsByClip[clip.id] ?? 'none';

  void _showActionMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _addTrack(TrackType type) async {
    final repository = widget.projectService.timelineRepository;
    if (repository == null || _sequence == null) return;
    final track = await repository.addTrack(_sequence!, type);
    final refreshed = await repository.load(widget.project.id);
    if (!mounted) return;
    setState(() {
      _tracks = refreshed?.tracks ?? [..._tracks, track];
      _selectedTrack =
          refreshed?.tracks.where((item) => item.id == track.id).firstOrNull ??
          track;
    });
  }

  Future<void> _addMediaToTrack(Track track, int startUs) async {
    if (track.isLocked ||
        (track.type != TrackType.video && track.type != TrackType.audio)) {
      return;
    }
    final compatibleMedia = _mediaAssets.where((asset) {
      return track.type == TrackType.video
          ? asset.type == MediaType.video || asset.type == MediaType.image
          : asset.type == MediaType.audio;
    }).toList();
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add media to ${track.name}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (compatibleMedia.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    track.type == TrackType.video
                        ? 'No video or photo in this project yet.'
                        : 'No audio in this project yet.',
                    style: const TextStyle(color: AppColors.secondaryText),
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: compatibleMedia.length,
                    itemBuilder: (context, index) {
                      final asset = compatibleMedia[index];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          asset.type == MediaType.audio
                              ? Icons.audiotrack
                              : asset.type == MediaType.image
                              ? Icons.image_outlined
                              : Icons.movie_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(
                          asset.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.pop(sheetContext, asset),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.pop(
                    sheetContext,
                    _MediaPickerAction.importFile,
                  ),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('Import from device'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;

    try {
      MediaAsset? asset;
      if (choice is MediaAsset) {
        asset = choice;
      } else if (choice == _MediaPickerAction.importFile) {
        final selection = await widget.mediaSelector.pickProjectMedia(
          allowMultiple: false,
        );
        if (selection == null || selection.isEmpty || !mounted) return;
        if (!_mediaMatchesTrack(selection.first.type, track.type)) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Choose media that fits the ${track.name} track.'),
            ),
          );
          return;
        }
        final currentProject = Project(
          id: widget.project.id,
          name: widget.project.name,
          createdAt: widget.project.createdAt,
          updatedAt: widget.project.updatedAt,
          media: _mediaAssets,
          durationMs: widget.project.durationMs,
          thumbnailPath: widget.project.thumbnailPath,
          aspectRatio: _aspectRatio,
          playheadUs: _playback?.playheadUs ?? widget.project.playheadUs,
        );
        final added = await widget.projectService.addMediaToProject(
          currentProject,
          selection,
        );
        if (added.isEmpty || !mounted) return;
        setState(() => _mediaAssets = [..._mediaAssets, ...added]);
        _playback?.updateMedia(_mediaAssets);
        asset = added.first;
      }
      if (asset != null) await _insertMediaClip(asset, track, startUs);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not add media: $error')));
      }
    }
  }

  Future<void> _insertMediaClip(
    MediaAsset asset,
    Track track,
    int startUs,
  ) async {
    final repository = widget.projectService.timelineRepository;
    if (repository == null || _sequence == null) return;
    final clipType = switch (asset.type) {
      MediaType.video => timeline.ClipType.video,
      MediaType.image => timeline.ClipType.image,
      MediaType.audio => timeline.ClipType.audio,
    };
    final compatible = _mediaMatchesTrack(asset.type, track.type);
    if (!compatible) return;
    final durationUs = asset.type == MediaType.image
        ? 3000000
        : (asset.durationMs ?? 0) * 1000;
    if (durationUs <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This media could not be read.')),
      );
      return;
    }

    final insertAtUs = startUs.clamp(0, _sequence!.durationUs).toInt();
    final shiftedClips = _clips
        .where(
          (clip) =>
              clip.trackId == track.id && clip.timelineStartUs >= insertAtUs,
        )
        .map(
          (clip) =>
              clip.copyWith(timelineStartUs: clip.timelineStartUs + durationUs),
        )
        .toList();
    final inserted = timeline.Clip(
      id: '${asset.id}_clip_${DateTime.now().microsecondsSinceEpoch}',
      trackId: track.id,
      mediaAssetId: asset.id,
      type: clipType,
      name: asset.name,
      timelineStartUs: insertAtUs,
      sourceInUs: 0,
      sourceOutUs: durationUs,
    );
    await repository.insertClipAndShift(inserted, shiftedClips);
    final shiftedById = {for (final clip in shiftedClips) clip.id: clip};
    final updatedClips = [
      for (final clip in _clips) shiftedById[clip.id] ?? clip,
      inserted,
    ];
    final duration = updatedClips.fold<int>(
      0,
      (end, clip) => clip.timelineEndUs > end ? clip.timelineEndUs : end,
    );
    final updatedSequence = _sequence!.copyWith(durationUs: duration);
    await repository.saveDuration(updatedSequence.id, duration);
    if (!mounted) return;
    setState(() {
      _clips = updatedClips;
      _sequence = updatedSequence;
      _selectedClip = inserted;
      _selectedTrack = track;
    });
    _playback?.updateClips(updatedClips);
    _playback?.updateSequence(updatedSequence);
    await _playback?.seek(insertAtUs);
  }

  bool _mediaMatchesTrack(MediaType mediaType, TrackType trackType) =>
      trackType == TrackType.video
      ? mediaType == MediaType.video || mediaType == MediaType.image
      : trackType == TrackType.audio && mediaType == MediaType.audio;

  Future<void> _toggleTrackLock(Track track) async {
    final updated = track.copyWith(isLocked: !track.isLocked);
    await widget.projectService.timelineRepository?.updateTrackLock(
      track,
      updated.isLocked,
    );
    if (!mounted) return;
    setState(() {
      _tracks = [
        for (final item in _tracks)
          if (item.id == track.id) updated else item,
      ];
      _selectedTrack = updated;
    });
  }

  Future<void> _toggleTrackMute(Track track) async {
    if (track.type != TrackType.audio) return;
    final updated = track.copyWith(isMuted: !track.isMuted);
    await widget.projectService.timelineRepository?.updateTrackMute(
      track,
      updated.isMuted,
    );
    final updatedTracks = [
      for (final item in _tracks)
        if (item.id == track.id) updated else item,
    ];
    await _playback?.updateTracks(updatedTracks);
    if (!mounted) return;
    setState(() {
      _tracks = updatedTracks;
      _selectedTrack = updated;
    });
  }

  Future<void> _toggleTrackVisibility(Track track) async {
    if (track.type != TrackType.video) return;
    final updated = track.copyWith(isVisible: !track.isVisible);
    await widget.projectService.timelineRepository?.updateTrackVisibility(
      track,
      updated.isVisible,
    );
    final updatedTracks = [
      for (final item in _tracks)
        if (item.id == track.id) updated else item,
    ];
    await _playback?.updateTracks(updatedTracks);
    if (!mounted) return;
    setState(() {
      _tracks = updatedTracks;
      _selectedTrack = updated;
    });
  }

  Future<void> _showTrackOptions(Track track) async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  track.name,
                  style: const TextStyle(
                    color: AppColors.primaryText,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.add, color: AppColors.primary),
                title: Text('Add ${_trackTypeLabel(track.type)} track'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _addTrack(track.type);
                },
              ),
              if (track.type == TrackType.audio)
                ListTile(
                  leading: Icon(
                    track.isMuted ? Icons.volume_up : Icons.volume_off,
                  ),
                  title: Text(track.isMuted ? 'Unmute track' : 'Mute track'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _toggleTrackMute(track);
                  },
                ),
              if (track.type == TrackType.video)
                ListTile(
                  leading: Icon(
                    track.isVisible ? Icons.visibility_off : Icons.visibility,
                  ),
                  title: Text(track.isVisible ? 'Hide track' : 'Show track'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _toggleTrackVisibility(track);
                  },
                ),
              ListTile(
                leading: Icon(track.isLocked ? Icons.lock_open : Icons.lock),
                title: Text(track.isLocked ? 'Unlock track' : 'Lock track'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _toggleTrackLock(track);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Colors.redAccent,
                ),
                title: const Text('Delete track'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _deleteTrack(track);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _trackTypeLabel(TrackType type) => switch (type) {
    TrackType.video => 'video',
    TrackType.audio => 'audio',
    TrackType.text => 'text',
    TrackType.effects => 'effects',
  };

  Future<void> _setClipEffect(timeline.Clip clip, CineRokEffect effect) async {
    final repository = widget.projectService.timelineRepository;
    final sequence = _sequence;
    if (repository == null || sequence == null) return;
    var effectTrack = _tracks
        .where((track) => track.type == TrackType.effects)
        .firstOrNull;
    if (effect != CineRokEffect.none && effectTrack == null) {
      effectTrack = await repository.addTrack(sequence, TrackType.effects);
      final refreshed = await repository.load(widget.project.id);
      if (!mounted) return;
      setState(() {
        _tracks = refreshed?.tracks ?? [..._tracks, effectTrack!];
      });
    }
    if (effectTrack != null) {
      await repository.saveClipEffect(
        clipId: clip.id,
        effectTrackId: effectTrack.id,
        preset: effect.name,
      );
    }
    if (!mounted) return;
    setState(() {
      final next = Map<String, String>.from(_effectsByClip);
      if (effect == CineRokEffect.none) {
        next.remove(clip.id);
      } else {
        next[clip.id] = effect.name;
      }
      _effectsByClip = next;
    });
  }

  Future<void> _exportProject() async {
    if (_sequence == null || _isExporting) return;
    if (!_exportManager.isAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Export is currently available on Android.'),
        ),
      );
      return;
    }
    setState(() => _isExporting = true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(strokeWidth: 2),
            SizedBox(width: 16),
            Expanded(child: Text('Rendering your videoâ€¦')),
          ],
        ),
      ),
    );
    try {
      await _playback?.pause();
      final outputPath = await _exportManager.exportTimeline(
        clips: _clips,
        tracks: _tracks,
        mediaPaths: {for (final asset in _mediaAssets) asset.id: asset.path},
        clipEffects: _effectsByClip,
      );
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Video exported: $outputPath')));
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Export failed: $error')));
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _renameTrack(Track track) async {
    final controller = TextEditingController(text: track.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename track'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    await widget.projectService.timelineRepository?.renameTrack(track, name);
    final updated = track.copyWith(name: name);
    if (!mounted) return;
    setState(() {
      _tracks = [
        for (final item in _tracks)
          if (item.id == track.id) updated else item,
      ];
      _selectedTrack = updated;
    });
  }

  Future<void> _deleteTrack(Track track) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete track?'),
        content: Text('Delete "${track.name}" and its clips?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.projectService.timelineRepository?.deleteTrack(track);
    if (!mounted) return;
    final remainingClips = _clips
        .where((item) => item.trackId != track.id)
        .toList();
    final remainingEffects = track.type == TrackType.effects
        ? <String, String>{}
        : <String, String>{
            for (final entry in _effectsByClip.entries)
              if (remainingClips.any((clip) => clip.id == entry.key))
                entry.key: entry.value,
          };
    final remainingDuration = remainingClips.fold<int>(
      0,
      (end, clip) => clip.timelineEndUs > end ? clip.timelineEndUs : end,
    );
    final updatedSequence = _sequence!.copyWith(durationUs: remainingDuration);
    final remainingTracks = _tracks
        .where((item) => item.id != track.id)
        .toList();
    setState(() {
      _tracks = remainingTracks;
      _clips = remainingClips;
      _effectsByClip = remainingEffects;
      _sequence = updatedSequence;
      if (_selectedTrack?.id == track.id) _selectedTrack = null;
      if (_selectedClip != null && _selectedClip!.trackId == track.id) {
        _selectedClip = null;
      }
    });
    _playback?.updateClips(remainingClips);
    _playback?.updateSequence(updatedSequence);
    await _playback?.updateTracks(remainingTracks);
    await widget.projectService.timelineRepository?.saveDuration(
      updatedSequence.id,
      remainingDuration,
    );
  }

  Future<void> _openFullscreen() async {
    final navigator = Navigator.of(context);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    try {
      if (!mounted) return;
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => _FullscreenPreviewPage(
            controller: _playback!,
            aspectRatio: _aspectRatio,
            clips: _clips,
            effectsByClip: _effectsByClip,
            media: _mediaAssets,
            thumbnailService: _thumbnailService,
            onMinimize: () => Navigator.of(context).pop(),
          ),
        ),
      );
    } finally {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }
}

class _FullscreenPreviewPage extends StatelessWidget {
  const _FullscreenPreviewPage({
    required this.controller,
    required this.aspectRatio,
    required this.clips,
    required this.media,
    required this.thumbnailService,
    required this.effectsByClip,
    required this.onMinimize,
  });

  final CineRokPlaybackController controller;
  final String aspectRatio;
  final List<timeline.Clip> clips;
  final List<MediaAsset> media;
  final ThumbnailService thumbnailService;
  final Map<String, String> effectsByClip;
  final VoidCallback onMinimize;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: VideoPreview(
              controller: controller,
              projectAspectRatio: aspectRatio,
              projectClips: clips,
              media: media,
              thumbnailService: thumbnailService,
              effectPreset:
                  effectsByClip[controller.clipAt(controller.playheadUs)?.id] ??
                  'none',
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 10,
            right: 12,
            child: _FullscreenIconButton(
              icon: Icons.fullscreen_exit,
              label: 'Minimize preview',
              onPressed: onMinimize,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.paddingOf(context).bottom + 8,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 28, 12, 8),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
              child: Row(
                children: [
                  _FullscreenIconButton(
                    icon: Icons.skip_previous,
                    label: 'Previous clip',
                    onPressed: controller.previousClip,
                  ),
                  _FullscreenIconButton(
                    icon: controller.isPlaying ? Icons.pause : Icons.play_arrow,
                    label: controller.isPlaying ? 'Pause' : 'Play',
                    onPressed: () => controller.isPlaying
                        ? controller.pause()
                        : controller.play(),
                    color: AppColors.primary,
                  ),
                  _FullscreenIconButton(
                    icon: Icons.skip_next,
                    label: 'Next clip',
                    onPressed: controller.nextClip,
                  ),
                  Expanded(
                    child: Slider(
                      value: controller.playheadUs
                          .clamp(0, controller.sequence.durationUs)
                          .toDouble(),
                      min: 0,
                      max: controller.sequence.durationUs == 0
                          ? 1
                          : controller.sequence.durationUs.toDouble(),
                      activeColor: AppColors.primary,
                      onChanged: (_) {},
                      onChangeEnd: (value) => controller.seek(value.round()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _FullscreenIconButton extends StatelessWidget {
  const _FullscreenIconButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    color: color,
    icon: Icon(icon),
  );
}

class _AspectRatioMenu extends StatelessWidget {
  const _AspectRatioMenu({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const values = ['original', '16:9', '9:16', '1:1', '4:5', '4:3', '21:9'];
    return PopupMenuButton<String>(
      tooltip: 'Aspect ratio',
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final item in values)
          PopupMenuItem(
            value: item,
            child: Text(item == 'original' ? 'Original' : item),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Center(
          child: Text(
            value == 'original' ? 'Auto' : value,
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaybackControls extends StatefulWidget {
  const _PlaybackControls({
    required this.playback,
    required this.sequenceDurationUs,
    required this.onPlayPause,
    required this.onSeek,
    required this.onPrevious,
    required this.onNext,
    required this.onFullscreen,
  });

  final CineRokPlaybackController playback;
  final int sequenceDurationUs;
  final VoidCallback onPlayPause;
  final Future<void> Function(int) onSeek;
  final Future<void> Function() onPrevious;
  final Future<void> Function() onNext;
  final VoidCallback onFullscreen;

  @override
  State<_PlaybackControls> createState() => _PlaybackControlsState();
}

class _PlaybackControlsState extends State<_PlaybackControls> {
  double? _scrubbingUs;

  @override
  Widget build(BuildContext context) {
    final playback = widget.playback;
    final sequenceDurationUs = widget.sequenceDurationUs;
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Previous clip',
            onPressed: widget.onPrevious,
            icon: const Icon(Icons.skip_previous, size: 21),
          ),
          IconButton(
            tooltip: playback.isPlaying ? 'Pause' : 'Play',
            onPressed: widget.onPlayPause,
            icon: Icon(
              playback.isPlaying ? Icons.pause : Icons.play_arrow,
              color: AppColors.primary,
              size: 25,
            ),
          ),
          IconButton(
            tooltip: 'Next clip',
            onPressed: widget.onNext,
            icon: const Icon(Icons.skip_next, size: 21),
          ),
          Expanded(
            child: Slider(
              value: (_scrubbingUs ?? playback.playheadUs.toDouble())
                  .clamp(0, sequenceDurationUs)
                  .toDouble(),
              min: 0,
              max: sequenceDurationUs == 0 ? 1 : sequenceDurationUs.toDouble(),
              onChanged: (value) => setState(() => _scrubbingUs = value),
              onChangeEnd: (value) {
                setState(() => _scrubbingUs = null);
                widget.onSeek(value.round());
              },
              activeColor: AppColors.primary,
              inactiveColor: AppColors.divider,
            ),
          ),
          Text(
            '${_formatTime((_scrubbingUs ?? playback.playheadUs).round())} / '
            '${_formatTime(sequenceDurationUs)}',
            style: const TextStyle(
              color: AppColors.secondaryText,
              fontSize: 10,
            ),
          ),
          IconButton(
            tooltip: 'Fullscreen preview',
            onPressed: widget.onFullscreen,
            icon: const Icon(Icons.fullscreen, size: 21),
          ),
        ],
      ),
    );
  }

  String _formatTime(int microseconds) {
    final milliseconds = microseconds ~/ 1000;
    final minutes = milliseconds ~/ 60000;
    final seconds = (milliseconds ~/ 1000) % 60;
    final millis = milliseconds % 1000;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.'
        '${millis.toString().padLeft(3, '0')}';
  }
}

class _TimelineArea extends StatefulWidget {
  const _TimelineArea({
    required this.sequence,
    required this.tracks,
    required this.clips,
    required this.effectsByClip,
    required this.selectedClip,
    required this.selectedTrack,
    required this.pixelsPerSecond,
    required this.snappingEnabled,
    required this.playheadUs,
    required this.engine,
    required this.onSeek,
    required this.onSelectClip,
    required this.onSelectTrack,
    required this.onTrackLongPress,
    required this.onClearSelection,
    required this.onMoveClip,
    required this.onZoomChanged,
    required this.onAddTrack,
    required this.onAddMedia,
    required this.onClipAction,
    required this.canPaste,
  });

  final Sequence sequence;
  final List<Track> tracks;
  final List<timeline.Clip> clips;
  final Map<String, String> effectsByClip;
  final timeline.Clip? selectedClip;
  final Track? selectedTrack;
  final double pixelsPerSecond;
  final bool snappingEnabled;
  final int playheadUs;
  final TimelineEngine engine;
  final Future<void> Function(int) onSeek;
  final ValueChanged<timeline.Clip> onSelectClip;
  final ValueChanged<Track> onSelectTrack;
  final ValueChanged<Track> onTrackLongPress;
  final VoidCallback onClearSelection;
  final Future<void> Function(timeline.Clip, Track, int) onMoveClip;
  final ValueChanged<double> onZoomChanged;
  final Future<void> Function(TrackType) onAddTrack;
  final Future<void> Function(Track, int) onAddMedia;
  final Future<void> Function(_ClipAction) onClipAction;
  final bool canPaste;

  @override
  State<_TimelineArea> createState() => _TimelineAreaState();
}

class _TimelineAreaState extends State<_TimelineArea> {
  timeline.Clip? _dragging;
  Track? _dragDestination;
  int _dragStartUs = 0;
  final ScrollController _timelineScrollController = ScrollController();
  final GlobalKey _timelineViewportKey = GlobalKey();
  final Map<String, GlobalKey> _trackRowKeys = {};
  final Map<int, Offset> _activePointers = {};
  double _pinchStartDistance = 0;
  double _pinchStartPixelsPerSecond = 180;
  double _pinchAnchorTimeUs = 0;
  double _pinchFocalX = 0;
  bool _isPinching = false;

  Track? _trackAtGlobalPosition(Offset position) {
    for (final track in widget.tracks) {
      final box = _trackRowKeys[track.id]?.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached) {
        final bounds = box.localToGlobal(Offset.zero) & box.size;
        if (bounds.contains(position)) return track;
      }
    }
    return null;
  }

  bool _canDropOn(timeline.Clip clip, Track track, int startUs) {
    final targetClips = widget.clips
        .where((item) => item.trackId == track.id)
        .toList();
    return widget.engine.canMoveClip(
      clip: clip,
      destinationTrack: track,
      newStartUs: startUs,
      trackClips: targetClips,
    );
  }

  Offset _localPointerPosition(Offset globalPosition) {
    final renderObject = _timelineViewportKey.currentContext
        ?.findRenderObject();
    if (renderObject is RenderBox) {
      return renderObject.globalToLocal(globalPosition);
    }
    return globalPosition;
  }

  void _handlePointerDown(PointerDownEvent event) {
    _activePointers[event.pointer] = _localPointerPosition(event.position);
    if (_activePointers.length != 2) return;
    _startPinch();
  }

  void _startPinch() {
    final points = _activePointers.values.toList();
    _pinchStartDistance = (points[0] - points[1]).distance;
    if (_pinchStartDistance <= 0) return;
    _isPinching = true;
    _pinchStartPixelsPerSecond = widget.pixelsPerSecond;
    _pinchFocalX = (points[0].dx + points[1].dx) / 2;
    final scrollOffset = _timelineScrollController.hasClients
        ? _timelineScrollController.offset
        : 0.0;
    _pinchAnchorTimeUs =
        ((scrollOffset + _pinchFocalX - 52).clamp(0, double.infinity) /
            _pinchStartPixelsPerSecond) *
        1000000;
    setState(() {
      _dragging = null;
      _dragDelta = 0;
    });
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = _localPointerPosition(event.position);
    if (!_isPinching || _activePointers.length != 2) return;
    final points = _activePointers.values.toList();
    final distance = (points[0] - points[1]).distance;
    if (_pinchStartDistance <= 0) return;
    _pinchFocalX = (points[0].dx + points[1].dx) / 2;
    final nextScale =
        (_pinchStartPixelsPerSecond * distance / _pinchStartDistance)
            .clamp(70, 900)
            .toDouble();
    widget.onZoomChanged(nextScale);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_timelineScrollController.hasClients) return;
      final target =
          _pinchAnchorTimeUs / 1000000 * nextScale + 52 - _pinchFocalX;
      _timelineScrollController.jumpTo(
        target
            .clamp(0, _timelineScrollController.position.maxScrollExtent)
            .toDouble(),
      );
    });
  }

  void _handlePointerEnd(PointerEvent event) {
    _activePointers.remove(event.pointer);
    if (_activePointers.length == 2) {
      _startPinch();
    } else if (_isPinching) {
      setState(() => _isPinching = false);
    }
  }

  Future<void> _showClipActions() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  widget.selectedClip?.name ?? 'Timeline actions',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                if (widget.selectedClip != null) ...[
                  _actionSection(sheetContext, 'Edit', [
                    _ClipAction.cut,
                    _ClipAction.copy,
                    if (widget.canPaste) _ClipAction.paste,
                    _ClipAction.duplicate,
                    _ClipAction.split,
                    _ClipAction.delete,
                  ]),
                  _actionSection(sheetContext, 'Adjust', [
                    if (widget.selectedClip!.type != timeline.ClipType.image)
                      _ClipAction.volume,
                    _ClipAction.speed,
                    if (widget.selectedClip!.type == timeline.ClipType.video ||
                        widget.selectedClip!.type ==
                            timeline.ClipType.image) ...[
                      _ClipAction.crop,
                      _ClipAction.opacity,
                      _ClipAction.rotation,
                      _ClipAction.effect,
                    ],
                    _ClipAction.reverse,
                  ]),
                ] else
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Select a clip to see its editing tools.',
                      style: TextStyle(color: AppColors.secondaryText),
                    ),
                  ),
                if (widget.selectedClip == null && widget.canPaste)
                  _actionSection(sheetContext, 'Clipboard', [
                    _ClipAction.paste,
                  ]),
                const Divider(height: 24),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Snap to timeline'),
                  value: widget.snappingEnabled,
                  onChanged: (_) {
                    Navigator.pop(sheetContext);
                    widget.onClipAction(_ClipAction.toggleSnapping);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionSection(
    BuildContext sheetContext,
    String title,
    List<_ClipAction> actions,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 6),
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            color: AppColors.secondaryText,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final action in actions)
            _ClipActionChip(
              action: action,
              enabled:
                  action != _ClipAction.reverse &&
                  (action != _ClipAction.split ||
                      (widget.selectedClip != null &&
                          widget.playheadUs >
                              widget.selectedClip!.timelineStartUs &&
                          widget.playheadUs <
                              widget.selectedClip!.timelineEndUs)),
              onPressed: () {
                Navigator.pop(sheetContext);
                widget.onClipAction(action);
              },
            ),
        ],
      ),
    ],
  );

  @override
  void dispose() {
    _timelineScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final durationUs = widget.sequence.durationUs == 0
        ? 1000000
        : widget.sequence.durationUs;
    final contentWidth = (durationUs / 1000000 * widget.pixelsPerSecond).clamp(
      280,
      100000,
    );
    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          SizedBox(
            height: 76,
            child: Column(
              children: [
                SizedBox(
                  height: 38,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Clip actions',
                        onPressed: _showClipActions,
                        icon: const Icon(Icons.more_vert, size: 22),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Add video track',
                        onPressed: () => widget.onAddTrack(TrackType.video),
                        icon: const Icon(Icons.add_box_outlined, size: 20),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 38,
                  child: Row(
                    children: [
                      const SizedBox(width: 52),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Zoom out',
                        onPressed: () => widget.onZoomChanged(
                          (widget.pixelsPerSecond - 30)
                              .clamp(70, 900)
                              .toDouble(),
                        ),
                        icon: const Icon(Icons.zoom_out, size: 18),
                      ),
                      IconButton(
                        tooltip: 'Zoom in',
                        onPressed: () => widget.onZoomChanged(
                          (widget.pixelsPerSecond + 30)
                              .clamp(70, 900)
                              .toDouble(),
                        ),
                        icon: const Icon(Icons.zoom_in, size: 18),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final rulerWidth = contentWidth.toDouble() + 52;
                return Listener(
                  key: _timelineViewportKey,
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _handlePointerDown,
                  onPointerMove: _handlePointerMove,
                  onPointerUp: _handlePointerEnd,
                  onPointerCancel: _handlePointerEnd,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    controller: _timelineScrollController,
                    physics: _isPinching
                        ? const NeverScrollableScrollPhysics()
                        : const ClampingScrollPhysics(),
                    child: SizedBox(
                      width: rulerWidth,
                      child: Column(
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (details) {
                              final x = details.localPosition.dx - 52;
                              if (x < 0) return;
                              widget.onSeek(
                                widget.engine
                                    .pixelsToTime(x, widget.pixelsPerSecond)
                                    .clamp(0, durationUs)
                                    .toInt(),
                              );
                            },
                            child: SizedBox(
                              height: 24,
                              child: Row(
                                children: [
                                  const SizedBox(width: 52),
                                  SizedBox(
                                    width: contentWidth.toDouble(),
                                    child: CustomPaint(
                                      painter: _TimeRulerPainter(
                                        pixelsPerSecond: widget.pixelsPerSecond,
                                        durationUs: durationUs,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              itemCount: widget.tracks.length,
                              itemBuilder: (context, index) {
                                final track = widget.tracks[index];
                                final rowKey = _trackRowKeys.putIfAbsent(
                                  track.id,
                                  GlobalKey.new,
                                );
                                final isDragTarget =
                                    _dragging != null &&
                                    _dragDestination?.id == track.id;
                                final isValidDragTarget =
                                    isDragTarget &&
                                    _canDropOn(_dragging!, track, _dragStartUs);
                                return SizedBox(
                                  key: rowKey,
                                  height: 48,
                                  child: Row(
                                    children: [
                                      GestureDetector(
                                        onTap: () =>
                                            widget.onSelectTrack(track),
                                        onLongPress: () =>
                                            widget.onTrackLongPress(track),
                                        child: Container(
                                          width: 52,
                                          alignment: Alignment.center,
                                          decoration: const BoxDecoration(
                                            color: AppColors.surface,
                                            border: Border(
                                              bottom: BorderSide(
                                                color: AppColors.divider,
                                              ),
                                            ),
                                          ),
                                          child: Text(
                                            track.name,
                                            style: TextStyle(
                                              color: track.isLocked
                                                  ? AppColors.secondaryText
                                                  : widget.selectedTrack?.id ==
                                                        track.id
                                                  ? AppColors.primary
                                                  : AppColors.primaryText,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: widget.onClearSelection,
                                        child: SizedBox(
                                          width: contentWidth.toDouble(),
                                          child: Stack(
                                            clipBehavior: Clip.hardEdge,
                                            children: [
                                              Container(
                                                decoration: const BoxDecoration(
                                                  color: Color(0xFF17191D),
                                                  border: Border(
                                                    bottom: BorderSide(
                                                      color: AppColors.divider,
                                                    ),
                                                  ),
                                                ),
                                                foregroundDecoration:
                                                    isDragTarget
                                                    ? BoxDecoration(
                                                        color: isValidDragTarget
                                                            ? AppColors.primary
                                                                  .withValues(
                                                                    alpha: 0.08,
                                                                  )
                                                            : Colors.red
                                                                  .withValues(
                                                                    alpha: 0.08,
                                                                  ),
                                                        border: Border(
                                                          top: BorderSide(
                                                            color:
                                                                isValidDragTarget
                                                                ? AppColors
                                                                      .primary
                                                                : Colors
                                                                      .redAccent,
                                                            width: 1,
                                                          ),
                                                          bottom: BorderSide(
                                                            color:
                                                                isValidDragTarget
                                                                ? AppColors
                                                                      .primary
                                                                : Colors
                                                                      .redAccent,
                                                            width: 1,
                                                          ),
                                                        ),
                                                      )
                                                    : null,
                                              ),
                                              ..._buildEmptySlots(
                                                track,
                                                durationUs,
                                              ),
                                              for (final clip
                                                  in widget.clips.where(
                                                    (item) =>
                                                        item.trackId ==
                                                        track.id,
                                                  ))
                                                _buildClip(
                                                  clip,
                                                  track,
                                                  contentWidth.toDouble(),
                                                ),
                                              if (_dragging case final moving?)
                                                if (_dragDestination?.id ==
                                                        track.id &&
                                                    moving.trackId != track.id)
                                                  _buildClipDragPreview(
                                                    moving,
                                                    track,
                                                    contentWidth.toDouble(),
                                                    isValidDragTarget,
                                                  ),
                                              if (track.type ==
                                                      TrackType.effects &&
                                                  widget.tracks
                                                          .where(
                                                            (item) =>
                                                                item.type ==
                                                                TrackType
                                                                    .effects,
                                                          )
                                                          .firstOrNull
                                                          ?.id ==
                                                      track.id)
                                                for (final entry
                                                    in widget
                                                        .effectsByClip
                                                        .entries)
                                                  if (_clipForEffect(entry.key)
                                                      case final effectClip?)
                                                    _buildEffectBlock(
                                                      effectClip,
                                                      entry.value,
                                                      contentWidth.toDouble(),
                                                    ),
                                              Positioned(
                                                left: widget.engine
                                                    .timeToPixels(
                                                      widget.playheadUs,
                                                      widget.pixelsPerSecond,
                                                    ),
                                                top: 0,
                                                bottom: 0,
                                                width: 2,
                                                child: Container(
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildEmptySlots(Track track, int durationUs) {
    if (track.isLocked ||
        (track.type != TrackType.video && track.type != TrackType.audio)) {
      return const [];
    }
    final trackClips =
        widget.clips.where((clip) => clip.trackId == track.id).toList()
          ..sort((a, b) => a.timelineStartUs.compareTo(b.timelineStartUs));
    final gaps = <(int, int)>[];
    var cursorUs = 0;
    for (final clip in trackClips) {
      final startUs = clip.timelineStartUs.clamp(0, durationUs).toInt();
      if (startUs > cursorUs) gaps.add((cursorUs, startUs));
      cursorUs = clip.timelineEndUs.clamp(cursorUs, durationUs).toInt();
    }
    if (cursorUs < durationUs) gaps.add((cursorUs, durationUs));

    return [
      for (final (startUs, endUs) in gaps)
        if (widget.engine.timeToPixels(
              endUs - startUs,
              widget.pixelsPerSecond,
            ) >=
            52)
          Positioned(
            left: widget.engine
                .timeToPixels(startUs, widget.pixelsPerSecond)
                .toDouble(),
            width: widget.engine
                .timeToPixels(endUs - startUs, widget.pixelsPerSecond)
                .toDouble(),
            top: 0,
            bottom: 0,
            child: Center(
              child: SizedBox(
                height: 32,
                child:
                    widget.engine.timeToPixels(
                          endUs - startUs,
                          widget.pixelsPerSecond,
                        ) <
                        78
                    ? IconButton.filledTonal(
                        tooltip: 'Add media to ${track.name}',
                        onPressed: () => widget.onAddMedia(track, startUs),
                        icon: const Icon(Icons.add, size: 18),
                        color: AppColors.primaryText,
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.surface,
                          padding: EdgeInsets.zero,
                        ),
                      )
                    : SizedBox(
                        width:
                            (widget.engine.timeToPixels(
                                      endUs - startUs,
                                      widget.pixelsPerSecond,
                                    ) -
                                    8)
                                .clamp(72, 132)
                                .toDouble(),
                        child: OutlinedButton.icon(
                          onPressed: () => widget.onAddMedia(track, startUs),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add media'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primaryText,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            textStyle: const TextStyle(fontSize: 10),
                          ),
                        ),
                      ),
              ),
            ),
          ),
    ];
  }

  Widget _buildClip(timeline.Clip clip, Track track, double contentWidth) {
    final start = widget.engine
        .timeToPixels(clip.timelineStartUs, widget.pixelsPerSecond)
        .toDouble();
    final width = widget.engine
        .timeToPixels(clip.timelineDurationUs, widget.pixelsPerSecond)
        .clamp(18, contentWidth)
        .toDouble();
    final isSelected = widget.selectedClip?.id == clip.id;
    final isDragging = _dragging?.id == clip.id;
    final isDraggingOnSource = isDragging && _dragDestination?.id == track.id;
    return Positioned(
      left: isDraggingOnSource
          ? widget.engine
                .timeToPixels(_dragStartUs, widget.pixelsPerSecond)
                .toDouble()
          : start,
      top: 5,
      width: width,
      height: 38,
      child: GestureDetector(
        onTap: () => widget.onSelectClip(clip),
        onPanStart: (_) {
          if (_isPinching) return;
          if (widget.selectedClip?.id != clip.id) {
            widget.onSelectClip(clip);
          }
          setState(() {
            _dragging = clip;
            _dragDestination = track;
            _dragDelta = 0;
            _dragStartUs = clip.timelineStartUs;
          });
        },
        onPanUpdate: (details) {
          if (_isPinching || _dragging?.id != clip.id) return;
          final destination = _trackAtGlobalPosition(details.globalPosition);
          setState(() {
            _dragDelta += details.delta.dx;
            final rawStartUs = widget.engine.pixelsToTime(
              start + _dragDelta,
              widget.pixelsPerSecond,
            );
            final candidateUs = rawStartUs < 0 ? 0 : rawStartUs;
            if (destination != null) _dragDestination = destination;
            final target = _dragDestination ?? track;
            final targetClips = widget.clips
                .where((item) => item.trackId == target.id)
                .toList();
            _dragStartUs = widget.snappingEnabled
                ? widget.engine.snapTimeUs(
                    candidateUs,
                    widget.playheadUs,
                    targetClips,
                    widget.pixelsPerSecond,
                    true,
                  )
                : candidateUs;
          });
        },
        onPanEnd: (_) async {
          final moving = _dragging;
          final destination = _dragDestination;
          final startUs = _dragStartUs;
          setState(() {
            _dragging = null;
            _dragDelta = 0;
          });
          if (moving != null && destination != null) {
            await widget.onMoveClip(moving, destination, startUs);
          }
        },
        child: AnimatedContainer(
          duration: isDragging
              ? Duration.zero
              : const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(
              alpha: isDragging && !isDraggingOnSource ? 0.38 : 1,
            ),
            borderRadius: BorderRadius.circular(4),
            border: isSelected
                ? Border.all(color: Colors.white, width: 2)
                : null,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          alignment: Alignment.centerLeft,
          child: Text(
            clip.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.primaryText,
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildClipDragPreview(
    timeline.Clip clip,
    Track track,
    double contentWidth,
    bool isValid,
  ) {
    final left = widget.engine
        .timeToPixels(_dragStartUs, widget.pixelsPerSecond)
        .toDouble();
    final width = widget.engine
        .timeToPixels(clip.timelineDurationUs, widget.pixelsPerSecond)
        .clamp(18, contentWidth)
        .toDouble();
    return Positioned(
      left: left,
      top: 5,
      width: width,
      height: 38,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: isValid ? Colors.white : Colors.redAccent,
              width: 2,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          alignment: Alignment.centerLeft,
          child: Text(
            clip.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.primaryText,
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  timeline.Clip? _clipForEffect(String clipId) =>
      widget.clips.where((clip) => clip.id == clipId).firstOrNull;

  Widget _buildEffectBlock(
    timeline.Clip clip,
    String preset,
    double contentWidth,
  ) {
    final left = widget.engine
        .timeToPixels(clip.timelineStartUs, widget.pixelsPerSecond)
        .toDouble();
    final width = widget.engine
        .timeToPixels(clip.timelineDurationUs, widget.pixelsPerSecond)
        .clamp(18, contentWidth)
        .toDouble();
    final label = CineRokEffectDisplay.fromValue(preset).label;
    return Positioned(
      left: left,
      top: 5,
      width: width,
      height: 38,
      child: GestureDetector(
        onTap: () => widget.onSelectClip(clip),
        child: Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 5),
          decoration: BoxDecoration(
            color: const Color(0xFF653A83),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: widget.selectedClip?.id == clip.id
                  ? Colors.white
                  : Colors.transparent,
            ),
          ),
          child: Text(
            'FX $label',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.primaryText,
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  double _dragDelta = 0;
}

class _ClipActionChip extends StatelessWidget {
  const _ClipActionChip({
    required this.action,
    required this.enabled,
    required this.onPressed,
  });

  final _ClipAction action;
  final bool enabled;
  final VoidCallback onPressed;

  String get _label => switch (action) {
    _ClipAction.cut => 'Cut',
    _ClipAction.copy => 'Copy',
    _ClipAction.paste => 'Paste',
    _ClipAction.duplicate => 'Duplicate',
    _ClipAction.split => 'Split',
    _ClipAction.delete => 'Delete',
    _ClipAction.volume => 'Volume',
    _ClipAction.speed => 'Speed',
    _ClipAction.crop => 'Crop',
    _ClipAction.opacity => 'Opacity',
    _ClipAction.rotation => 'Rotate',
    _ClipAction.reverse => 'Reverse',
    _ClipAction.effect => 'Effects',
    _ClipAction.toggleSnapping => 'Snap',
  };

  IconData get _icon => switch (action) {
    _ClipAction.cut => Icons.content_cut,
    _ClipAction.copy => Icons.copy_outlined,
    _ClipAction.paste => Icons.content_paste,
    _ClipAction.duplicate => Icons.control_point_duplicate,
    _ClipAction.split => Icons.vertical_split,
    _ClipAction.delete => Icons.delete_outline,
    _ClipAction.volume => Icons.volume_up_outlined,
    _ClipAction.speed => Icons.speed,
    _ClipAction.crop => Icons.crop,
    _ClipAction.opacity => Icons.opacity,
    _ClipAction.rotation => Icons.rotate_90_degrees_cw_outlined,
    _ClipAction.reverse => Icons.fast_rewind,
    _ClipAction.effect => Icons.auto_awesome,
    _ClipAction.toggleSnapping => Icons.auto_fix_high,
  };

  @override
  Widget build(BuildContext context) => Tooltip(
    message: action == _ClipAction.reverse
        ? 'Reverse playback is not supported by the current renderer yet.'
        : '',
    child: SizedBox(
      width: 96,
      child: OutlinedButton.icon(
        onPressed: enabled ? onPressed : null,
        icon: Icon(_icon, size: 16),
        label: Text(_label, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          textStyle: const TextStyle(fontSize: 11),
          foregroundColor: action == _ClipAction.delete
              ? Colors.redAccent
              : null,
        ),
      ),
    ),
  );
}

class _TimeRulerPainter extends CustomPainter {
  const _TimeRulerPainter({
    required this.pixelsPerSecond,
    required this.durationUs,
  });

  final double pixelsPerSecond;
  final int durationUs;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = AppColors.secondaryText
      ..strokeWidth = 1;
    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    final intervalUs = pixelsPerSecond >= 500
        ? 100000
        : pixelsPerSecond >= 220
        ? 1000000
        : 10000000;
    final minorUs = pixelsPerSecond >= 500
        ? 100000
        : pixelsPerSecond >= 220
        ? 250000
        : 2000000;
    for (var time = 0; time <= durationUs; time += minorUs) {
      final x = time / 1000000 * pixelsPerSecond;
      final major = time % intervalUs == 0;
      canvas.drawLine(
        Offset(x, major ? 8 : 16),
        Offset(x, size.height),
        linePaint,
      );
      if (major) {
        final seconds = time / 1000000;
        textPainter.text = TextSpan(
          text: seconds >= 60
              ? '${seconds ~/ 60}:${(seconds % 60).round().toString().padLeft(2, '0')}'
              : '${seconds.toStringAsFixed(seconds % 1 == 0 ? 0 : 1)}s',
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 8),
        );
        textPainter.layout();
        textPainter.paint(canvas, Offset(x + 2, 0));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimeRulerPainter oldDelegate) =>
      oldDelegate.pixelsPerSecond != pixelsPerSecond ||
      oldDelegate.durationUs != durationUs;
}

class _EditingToolbar extends StatelessWidget {
  const _EditingToolbar({
    required this.selectedClip,
    required this.selectedTrack,
    required this.onLockTrack,
    required this.onMuteTrack,
    required this.onRenameTrack,
    required this.onDeleteTrack,
  });

  final timeline.Clip? selectedClip;
  final Track? selectedTrack;
  final Future<void> Function(Track) onLockTrack;
  final Future<void> Function(Track) onMuteTrack;
  final Future<void> Function(Track) onRenameTrack;
  final Future<void> Function(Track) onDeleteTrack;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      color: AppColors.surface,
      child: Row(
        children: [
          const SizedBox(width: 8),
          if (selectedClip != null)
            Expanded(
              child: Text(
                selectedClip!.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.primaryText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else if (selectedTrack != null)
            Expanded(
              child: Text(
                '${selectedTrack!.name} track',
                style: const TextStyle(
                  color: AppColors.secondaryText,
                  fontSize: 11,
                ),
              ),
            )
          else
            const Expanded(child: SizedBox()),
          if (selectedTrack != null) ...[
            if (selectedTrack!.type == TrackType.audio)
              IconButton(
                tooltip: selectedTrack!.isMuted ? 'Unmute track' : 'Mute track',
                onPressed: () => onMuteTrack(selectedTrack!),
                icon: Icon(
                  selectedTrack!.isMuted ? Icons.volume_off : Icons.volume_up,
                  size: 18,
                ),
              ),
            IconButton(
              tooltip: selectedTrack!.isLocked ? 'Unlock track' : 'Lock track',
              onPressed: () => onLockTrack(selectedTrack!),
              icon: Icon(
                selectedTrack!.isLocked ? Icons.lock : Icons.lock_open,
                size: 18,
              ),
            ),
            IconButton(
              tooltip: 'Rename track',
              onPressed: () => onRenameTrack(selectedTrack!),
              icon: const Icon(Icons.drive_file_rename_outline, size: 18),
            ),
            IconButton(
              tooltip: 'Delete track',
              onPressed: () => onDeleteTrack(selectedTrack!),
              icon: const Icon(Icons.delete_outline, size: 18),
            ),
          ],
        ],
      ),
    );
  }
}
