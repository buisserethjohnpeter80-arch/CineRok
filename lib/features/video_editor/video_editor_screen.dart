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
                      onClearSelection: () =>
                          setState(() => _selectedClip = null),
                      onMoveClip: _moveClip,
                      onZoomChanged: (value) =>
                          setState(() => _pixelsPerSecond = value),
                      onToggleSnapping: () =>
                          setState(() => _snappingEnabled = !_snappingEnabled),
                      onAddTrack: _addTrack,
                      onAddMedia: _addMediaToTrack,
                    ),
                  ),
                  _EditingToolbar(
                    selectedClip: _selectedClip,
                    selectedTrack: _selectedTrack,
                    onLockTrack: _toggleTrackLock,
                    onMuteTrack: _toggleTrackMute,
                    onRenameTrack: _renameTrack,
                    onDeleteTrack: _deleteTrack,
                    effectForClip: (clip) => _effectsByClip[clip.id] ?? 'none',
                    onEffectSelected: _setClipEffect,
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
    setState(() {
      _tracks = _tracks.where((item) => item.id != track.id).toList();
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
    required this.onClearSelection,
    required this.onMoveClip,
    required this.onZoomChanged,
    required this.onToggleSnapping,
    required this.onAddTrack,
    required this.onAddMedia,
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
  final VoidCallback onClearSelection;
  final Future<void> Function(timeline.Clip, Track, int) onMoveClip;
  final ValueChanged<double> onZoomChanged;
  final VoidCallback onToggleSnapping;
  final Future<void> Function(TrackType) onAddTrack;
  final Future<void> Function(Track, int) onAddMedia;

  @override
  State<_TimelineArea> createState() => _TimelineAreaState();
}

class _TimelineAreaState extends State<_TimelineArea> {
  timeline.Clip? _dragging;
  Track? _dragDestination;
  int _dragStartUs = 0;
  final ScrollController _timelineScrollController = ScrollController();
  final GlobalKey _timelineViewportKey = GlobalKey();
  final Map<int, Offset> _activePointers = {};
  double _pinchStartDistance = 0;
  double _pinchStartPixelsPerSecond = 180;
  double _pinchAnchorTimeUs = 0;
  double _pinchFocalX = 0;
  bool _isPinching = false;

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
                      for (final type in TrackType.values)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: ChoiceChip(
                            label: Text(_trackLabel(type)),
                            selected: _newTrackType == type,
                            onSelected: (_) =>
                                setState(() => _newTrackType = type),
                            visualDensity: VisualDensity.compact,
                            labelStyle: TextStyle(
                              color: _newTrackType == type
                                  ? AppColors.background
                                  : AppColors.primaryText,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                            selectedColor: AppColors.primary,
                            backgroundColor: AppColors.surface,
                            side: BorderSide.none,
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                          ),
                        ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Add ${_trackLabel(_newTrackType)} track',
                        onPressed: () => widget.onAddTrack(_newTrackType),
                        icon: const Icon(Icons.add_box_outlined, size: 20),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 38,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: widget.snappingEnabled
                            ? 'Disable snapping'
                            : 'Enable snapping',
                        onPressed: widget.onToggleSnapping,
                        icon: Icon(
                          Icons.auto_fix_high,
                          size: 18,
                          color: widget.snappingEnabled
                              ? AppColors.primary
                              : AppColors.secondaryText,
                        ),
                      ),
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
                                return SizedBox(
                                  height: 48,
                                  child: Row(
                                    children: [
                                      GestureDetector(
                                        onTap: () =>
                                            widget.onSelectTrack(track),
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
        .timeToPixels(clip.durationUs, widget.pixelsPerSecond)
        .clamp(18, contentWidth)
        .toDouble();
    final isSelected = widget.selectedClip?.id == clip.id;
    return Positioned(
      left: _dragging?.id == clip.id ? start + _dragDelta : start,
      top: 5,
      width: width,
      height: 38,
      child: GestureDetector(
        onTap: () => widget.onSelectClip(clip),
        onPanStart: (_) {
          if (_isPinching) return;
          setState(() {
            _dragging = clip;
            _dragDestination = track;
            _dragDelta = 0;
            _dragStartUs = clip.timelineStartUs;
          });
        },
        onPanUpdate: (details) {
          if (_isPinching || _dragging?.id != clip.id) return;
          setState(() {
            _dragDelta += details.delta.dx;
            final candidateUs = widget.engine.pixelsToTime(
              start + _dragDelta,
              widget.pixelsPerSecond,
            );
            _dragStartUs = candidateUs < 0 ? 0 : candidateUs;
            final box = context.findRenderObject();
            if (box is RenderBox) {
              final local = box.globalToLocal(details.globalPosition);
              final trackIndex = ((local.dy - 62) / 48)
                  .floor()
                  .clamp(0, widget.tracks.length - 1)
                  .toInt();
              _dragDestination = widget.tracks[trackIndex];
            }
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
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: AppColors.primary,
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
        .timeToPixels(clip.durationUs, widget.pixelsPerSecond)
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
  TrackType _newTrackType = TrackType.video;

  String _trackLabel(TrackType type) => switch (type) {
    TrackType.video => 'V',
    TrackType.audio => 'A',
    TrackType.text => 'T',
    TrackType.effects => 'FX',
  };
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
    required this.effectForClip,
    required this.onEffectSelected,
  });

  final timeline.Clip? selectedClip;
  final Track? selectedTrack;
  final Future<void> Function(Track) onLockTrack;
  final Future<void> Function(Track) onMuteTrack;
  final Future<void> Function(Track) onRenameTrack;
  final Future<void> Function(Track) onDeleteTrack;
  final String Function(timeline.Clip) effectForClip;
  final Future<void> Function(timeline.Clip, CineRokEffect) onEffectSelected;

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
          if (selectedClip != null &&
              (selectedClip!.type == timeline.ClipType.video ||
                  selectedClip!.type == timeline.ClipType.image))
            PopupMenuButton<CineRokEffect>(
              tooltip: 'Apply effect',
              initialValue: CineRokEffectDisplay.fromValue(
                effectForClip(selectedClip!),
              ),
              onSelected: (effect) => onEffectSelected(selectedClip!, effect),
              itemBuilder: (context) => [
                for (final effect in CineRokEffect.values)
                  PopupMenuItem(value: effect, child: Text(effect.label)),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.auto_awesome, color: AppColors.primary),
              ),
            ),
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
