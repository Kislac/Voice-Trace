import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import 'l10n/app_localizations.dart';
import 'local_recording.dart';

class RecordingSetupDialog extends StatefulWidget {
  const RecordingSetupDialog({
    super.key,
    required this.initialProfile,
    required this.defaultDirectory,
    this.loadInputDevices,
    this.voiceActivated = false,
  });

  final RecordingProfile initialProfile;
  final Directory defaultDirectory;
  final Future<List<InputDevice>> Function()? loadInputDevices;
  final bool voiceActivated;

  @override
  State<RecordingSetupDialog> createState() => _RecordingSetupDialogState();
}

class _RecordingSetupDialogState extends State<RecordingSetupDialog> {
  late String _directory = widget.initialProfile.directory;
  late final TextEditingController _nameController = TextEditingController(
    text: widget.initialProfile.namePattern,
  );
  late String? _microphoneId = widget.initialProfile.microphoneId;
  late double _threshold = widget.initialProfile is VarProfile
      ? (widget.initialProfile as VarProfile).threshold
      : 0.15;
  late int _prebufferSeconds = widget.initialProfile is VarProfile
      ? (widget.initialProfile as VarProfile).prebufferSeconds
      : 2;
  late int _silenceSeconds = widget.initialProfile is VarProfile
      ? (widget.initialProfile as VarProfile).silenceSeconds
      : 3;
  List<InputDevice> _devices = [];
  bool _loadingDevices = true;
  Object? _deviceError;
  Object? _previewError;
  bool _previewBusy = false;
  AudioRecorder? _previewRecorder;
  StreamSubscription<Uint8List>? _previewSubscription;
  double _previewLevel = 0;
  DateTime _lastLevelUpdate = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    await _stopPreview();
    setState(() {
      _loadingDevices = true;
      _deviceError = null;
    });
    try {
      final devices =
          await (widget.loadInputDevices?.call() ?? _enumerateDevices());
      if (mounted) setState(() => _devices = devices);
    } catch (error) {
      if (mounted) setState(() => _deviceError = error);
    } finally {
      if (mounted) setState(() => _loadingDevices = false);
    }
  }

  Future<List<InputDevice>> _enumerateDevices() async {
    final recorder = AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        throw StateError('Microphone permission is unavailable.');
      }
      return await recorder.listInputDevices();
    } finally {
      await recorder.dispose();
    }
  }

  InputDevice? get _selectedDevice {
    for (final device in _devices) {
      if (device.id == _microphoneId) return device;
    }
    return null;
  }

  Future<void> _stopPreview() async {
    final recorder = _previewRecorder;
    _previewRecorder = null;
    await _previewSubscription?.cancel();
    _previewSubscription = null;
    if (recorder != null) {
      try {
        await recorder.stop();
      } catch (error) {
        if (mounted) setState(() => _previewError = error);
      } finally {
        await recorder.dispose();
      }
    }
    if (mounted) setState(() => _previewLevel = 0);
  }

  Future<void> _togglePreview() async {
    if (_previewBusy) return;
    if (_previewRecorder != null) {
      await _stopPreview();
      return;
    }
    setState(() => _previewBusy = true);
    final recorder = AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        throw StateError('Microphone permission is unavailable.');
      }
      final stream = await recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: WavRecording.sampleRate,
          numChannels: WavRecording.channels,
          device: _selectedDevice,
        ),
      );
      if (!mounted) {
        await recorder.stop();
        await recorder.dispose();
        return;
      }
      _previewRecorder = recorder;
      _previewError = null;
      _previewSubscription = stream.listen(
        (bytes) {
          final now = DateTime.now();
          if (now.difference(_lastLevelUpdate).inMilliseconds < 100) return;
          _lastLevelUpdate = now;
          if (mounted) {
            setState(() => _previewLevel = WavRecording.peakLevel(bytes));
          }
        },
        onError: (Object error) {
          if (mounted) setState(() => _previewError = error);
          unawaited(_stopPreview());
        },
      );
      setState(() {});
    } catch (error) {
      await recorder.dispose();
      if (mounted) setState(() => _previewError = error);
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  @override
  void dispose() {
    unawaited(_stopPreview());
    _nameController.dispose();
    super.dispose();
  }

  String? _preview() {
    try {
      return '${RecordingProfile(directory: _directory, namePattern: _nameController.text).fileName(DateTime.now(), 1)}.wav';
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final preview = _preview();
    final selectedDevice = _selectedDevice;
    final missingDevice = _microphoneId != null && selectedDevice == null;
    return AlertDialog(
      title: Text(
        widget.voiceActivated ? strings.varRecording : strings.normalRecording,
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(strings.recordingFolder),
              Text(_directory, maxLines: 2, overflow: TextOverflow.ellipsis),
              Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      final path = await getDirectoryPath();
                      if (path != null && mounted) {
                        setState(() => _directory = path);
                      }
                    },
                    icon: const Icon(Icons.folder_open),
                    label: Text(strings.chooseRecordingFolder),
                  ),
                  IconButton(
                    tooltip: strings.resetRecordingFolder,
                    onPressed: _directory == widget.defaultDirectory.path
                        ? null
                        : () => setState(
                            () => _directory = widget.defaultDirectory.path,
                          ),
                    icon: const Icon(Icons.restart_alt),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: strings.recordingNamePattern,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Text(strings.recordingNameTokens),
              if (preview == null)
                Text(
                  strings.invalidRecordingName,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else
                Text(strings.recordingNamePreview(preview)),
              const SizedBox(height: 12),
              Text(strings.recordingWavFormat),
              if (widget.voiceActivated) ...[
                const SizedBox(height: 12),
                Text(strings.varThreshold((_threshold * 100).round())),
                Slider(
                  value: _threshold.clamp(0.01, 1.0),
                  min: 0.01,
                  max: 1,
                  divisions: 99,
                  label: '${(_threshold * 100).round()}%',
                  onChanged: (value) => setState(() => _threshold = value),
                ),
                Text(strings.varPrebuffer(_prebufferSeconds)),
                Slider(
                  value: _prebufferSeconds.toDouble(),
                  min: 1,
                  max: 3,
                  divisions: 2,
                  onChanged: (value) =>
                      setState(() => _prebufferSeconds = value.round()),
                ),
                Text(strings.varSilence(_silenceSeconds)),
                Slider(
                  value: _silenceSeconds.clamp(1, 30).toDouble(),
                  min: 1,
                  max: 30,
                  divisions: 29,
                  onChanged: (value) =>
                      setState(() => _silenceSeconds = value.round()),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _microphoneId,
                isExpanded: true,
                decoration: InputDecoration(labelText: strings.microphoneInput),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(strings.defaultMicrophone),
                  ),
                  for (final device in _devices)
                    DropdownMenuItem<String?>(
                      value: device.id,
                      child: Text(
                        device.label,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (missingDevice)
                    DropdownMenuItem<String?>(
                      value: _microphoneId,
                      enabled: false,
                      child: Text(
                        strings.missingMicrophone(
                          widget.initialProfile.microphoneName ??
                              _microphoneId!,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _loadingDevices
                    ? null
                    : (value) async {
                        await _stopPreview();
                        if (mounted) setState(() => _microphoneId = value);
                      },
              ),
              if (_loadingDevices) const LinearProgressIndicator(),
              if (_deviceError != null)
                Text(
                  strings.microphoneLoadFailed('$_deviceError'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (!_loadingDevices && _deviceError == null && _devices.isEmpty)
                Text(strings.noMicrophones),
              if (missingDevice && !_loadingDevices)
                Text(
                  strings.missingMicrophone(
                    widget.initialProfile.microphoneName ?? _microphoneId!,
                  ),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: _loadingDevices ? null : _loadDevices,
                    icon: const Icon(Icons.refresh),
                    label: Text(strings.refreshMicrophones),
                  ),
                  TextButton.icon(
                    onPressed:
                        _loadingDevices ||
                            _previewBusy ||
                            _deviceError != null ||
                            _devices.isEmpty ||
                            missingDevice
                        ? null
                        : _togglePreview,
                    icon: Icon(
                      _previewRecorder == null ? Icons.play_arrow : Icons.stop,
                    ),
                    label: Text(
                      _previewRecorder == null
                          ? strings.testMicrophone
                          : strings.stopMicrophoneTest,
                    ),
                  ),
                ],
              ),
              Semantics(
                label: strings.microphoneLevel,
                value: '${(_previewLevel * 100).round()}%',
                child: LinearProgressIndicator(value: _previewLevel),
              ),
              if (_previewError != null)
                Text(
                  strings.microphoneTestFailed('$_previewError'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await _stopPreview();
            if (context.mounted) Navigator.pop(context);
          },
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed:
              preview == null ||
                  _directory.trim().isEmpty ||
                  _previewBusy ||
                  _loadingDevices ||
                  _deviceError != null ||
                  _devices.isEmpty ||
                  missingDevice
              ? null
              : () async {
                  await _stopPreview();
                  if (!context.mounted) return;
                  final profile = widget.voiceActivated
                      ? VarProfile(
                          directory: _directory,
                          namePattern: _nameController.text,
                          microphoneId: _microphoneId,
                          microphoneName: selectedDevice?.label,
                          threshold: _threshold,
                          prebufferSeconds: _prebufferSeconds,
                          silenceSeconds: _silenceSeconds,
                        )
                      : RecordingProfile(
                          directory: _directory,
                          namePattern: _nameController.text,
                          microphoneId: _microphoneId,
                          microphoneName: selectedDevice?.label,
                        );
                  Navigator.pop(context, profile);
                },
          child: Text(strings.startRecording),
        ),
      ],
    );
  }
}

class VarMonitoringDialog extends StatefulWidget {
  const VarMonitoringDialog({
    super.key,
    required this.profile,
    required this.level,
    required this.onThresholdChanged,
    required this.onSilenceChanged,
  });

  final VarProfile profile;
  final ValueListenable<double> level;
  final ValueChanged<double> onThresholdChanged;
  final ValueChanged<int> onSilenceChanged;

  @override
  State<VarMonitoringDialog> createState() => _VarMonitoringDialogState();
}

class _VarMonitoringDialogState extends State<VarMonitoringDialog> {
  late double _threshold = widget.profile.threshold;
  late int _silenceSeconds = widget.profile.silenceSeconds;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(strings.varRecording),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.microphoneLevel),
            ValueListenableBuilder<double>(
              valueListenable: widget.level,
              builder: (context, level, child) => Semantics(
                label: strings.microphoneLevel,
                value: '${(level * 100).round()}%',
                child: LayoutBuilder(
                  builder: (context, constraints) => SizedBox(
                    height: 12,
                    child: Stack(
                      children: [
                        Center(
                          child: LinearProgressIndicator(
                            value: level,
                            minHeight: 8,
                          ),
                        ),
                        Positioned(
                          left: constraints.maxWidth * _threshold - 1,
                          top: 0,
                          child: Container(
                            width: 2,
                            height: 12,
                            color: colors.error,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(strings.varThreshold((_threshold * 100).round())),
            Slider(
              value: _threshold.clamp(0.01, 1.0),
              min: 0.01,
              max: 1,
              divisions: 99,
              onChanged: (value) {
                widget.onThresholdChanged(value);
                setState(() => _threshold = value);
              },
            ),
            Text(strings.varSilence(_silenceSeconds)),
            Slider(
              value: _silenceSeconds.clamp(1, 30).toDouble(),
              min: 1,
              max: 30,
              divisions: 29,
              onChanged: (value) {
                final seconds = value.round();
                widget.onSilenceChanged(seconds);
                setState(() => _silenceSeconds = seconds);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(
            context,
            VarProfile(
              directory: widget.profile.directory,
              namePattern: widget.profile.namePattern,
              microphoneId: widget.profile.microphoneId,
              microphoneName: widget.profile.microphoneName,
              threshold: _threshold,
              prebufferSeconds: widget.profile.prebufferSeconds,
              silenceSeconds: _silenceSeconds,
            ),
          ),
          child: Text(strings.close),
        ),
      ],
    );
  }
}
