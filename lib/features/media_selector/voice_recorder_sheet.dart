import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../models/media_asset.dart';
import '../../theme/app_theme.dart';
import 'selected_media.dart';

class VoiceRecorderSheet extends StatefulWidget {
  const VoiceRecorderSheet({super.key});

  @override
  State<VoiceRecorderSheet> createState() => _VoiceRecorderSheetState();
}

class _VoiceRecorderSheetState extends State<VoiceRecorderSheet> {
  final AudioRecorder _recorder = AudioRecorder();
  Timer? _timer;
  DateTime? _recordingStartedAt;
  Duration _elapsed = Duration.zero;
  String? _recordingPath;
  String? _errorMessage;
  bool _isRecording = false;
  bool _isBusy = false;
  bool _accepted = false;

  Future<void> _startRecording() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      final hasPermission = await _recorder.hasPermission();
      if (!mounted) return;
      if (!hasPermission) {
        setState(() {
          _errorMessage =
              'Allow microphone access in Settings to record a voice note.';
          _isBusy = false;
        });
        return;
      }

      await _deleteRecording();
      final directory = await getTemporaryDirectory();
      final filename =
          'cinerok_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final outputPath = path.join(directory.path, filename);
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 44100,
          numChannels: 1,
          bitRate: 128000,
        ),
        path: outputPath,
      );
      if (!mounted) {
        await _recorder.cancel();
        final file = File(outputPath);
        if (await file.exists()) await file.delete();
        return;
      }
      setState(() {
        _recordingPath = outputPath;
        _recordingStartedAt = DateTime.now();
        _elapsed = Duration.zero;
        _isRecording = true;
        _isBusy = false;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        final startedAt = _recordingStartedAt;
        if (!mounted || startedAt == null) return;
        setState(() => _elapsed = DateTime.now().difference(startedAt));
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = 'Recording could not start. Check microphone access.';
      });
    }
  }

  Future<void> _stopRecording() async {
    _timer?.cancel();
    setState(() => _isBusy = true);
    try {
      final savedPath = await _recorder.stop();
      if (savedPath == null || !await File(savedPath).exists()) {
        throw const FileSystemException('No recording file was created.');
      }
      final recording = File(savedPath);
      if (await recording.length() == 0) {
        throw const FileSystemException('The recording is empty.');
      }
      if (!mounted) return;
      final startedAt = _recordingStartedAt;
      final elapsed = startedAt == null
          ? _elapsed
          : DateTime.now().difference(startedAt);
      setState(() {
        _recordingPath = savedPath;
        _elapsed = elapsed;
        _isRecording = false;
        _isBusy = false;
        _recordingStartedAt = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _isBusy = false;
        _recordingStartedAt = null;
        _errorMessage = 'The recording could not be saved. Please try again.';
      });
    }
  }

  Future<void> _useRecording() async {
    final recordingPath = _recordingPath;
    if (recordingPath == null) return;
    _accepted = true;
    Navigator.of(context).pop(
      SelectedMedia(
        sourcePath: recordingPath,
        name: path.basename(recordingPath),
        type: MediaType.audio,
        isTemporary: true,
        durationMs: _elapsed.inMilliseconds,
      ),
    );
  }

  Future<void> _cancel() async {
    _timer?.cancel();
    if (_isRecording) {
      try {
        await _recorder.cancel();
      } catch (_) {
        // Closing the sheet should remain available if recording has stopped.
      }
    }
    await _deleteRecording();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _deleteRecording() async {
    final recordingPath = _recordingPath;
    _recordingPath = null;
    if (recordingPath == null) return;
    try {
      final file = File(recordingPath);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // A temporary take may already have been removed by the platform.
    }
  }

  String get _timeLabel {
    final minutes = _elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_isRecording) unawaited(_recorder.cancel());
    unawaited(_recorder.dispose());
    if (!_accepted) unawaited(_deleteRecording());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_isRecording && _recordingPath != null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.mic_none, color: AppColors.primary),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Record voice',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: _isBusy ? null : _cancel,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _isRecording
                  ? _timeLabel
                  : ready
                  ? 'Recording ready'
                  : 'Record a voice note for this project.',
              style: TextStyle(
                color: _isRecording
                    ? AppColors.primary
                    : AppColors.secondaryText,
                fontSize: _isRecording ? 26 : 13,
                fontWeight: _isRecording ? FontWeight.w700 : FontWeight.w400,
                fontFeatures: _isRecording
                    ? const [FontFeature.tabularFigures()]
                    : null,
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.secondaryText),
              ),
            ],
            const SizedBox(height: 18),
            if (_isBusy)
              const Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (_isRecording)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _stopRecording,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Stop recording'),
                ),
              )
            else if (ready)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _startRecording,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Record again'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _useRecording,
                      icon: const Icon(Icons.check),
                      label: const Text('Use recording'),
                    ),
                  ),
                ],
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _startRecording,
                  icon: const Icon(Icons.fiber_manual_record),
                  label: const Text('Start recording'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
