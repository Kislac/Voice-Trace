import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import 'l10n/app_localizations.dart';
import 'live_transcription.dart';
import 'local_recording.dart';

class RecordingSetupDialog extends StatefulWidget {
  const RecordingSetupDialog({
    super.key,
    required this.initialProfile,
    required this.defaultDirectory,
    this.loadInputDevices,
    this.voiceActivated = false,
    this.offlineModelName,
    this.offlineModels,
    this.onlineAvailable = false,
  });

  final RecordingProfile initialProfile;
  final Directory defaultDirectory;
  final Future<List<InputDevice>> Function()? loadInputDevices;
  final bool voiceActivated;
  final String? offlineModelName;
  final List<String>? offlineModels;
  final bool onlineAvailable;

  @override
  State<RecordingSetupDialog> createState() => _RecordingSetupDialogState();
}

class _RecordingSetupDialogState extends State<RecordingSetupDialog> {
  late String _directory = widget.initialProfile.directory;
  late final TextEditingController _nameController = TextEditingController(
    text: widget.initialProfile.namePattern,
  );
  late String? _microphoneId = widget.initialProfile.microphoneId;
  late bool _autoTranscribe = widget.initialProfile.autoTranscribe;
  late bool _liveTranscribe = widget.initialProfile.liveTranscribe;
  late bool _onlineTranscribe = widget.initialProfile.onlineTranscribe;
  late final List<String> _offlineModels =
      widget.offlineModels ??
      [if (widget.offlineModelName != null) widget.offlineModelName!];
  late String? _offlineModelId =
      _offlineModels.contains(widget.initialProfile.offlineModelId)
      ? widget.initialProfile.offlineModelId
      : widget.initialProfile.offlineModelId == null &&
            _offlineModels.contains(widget.offlineModelName)
      ? widget.offlineModelName
      : null;
  late double _threshold = widget.initialProfile is VarProfile
      ? (widget.initialProfile as VarProfile).threshold
      : 0.15;
  late int _prebufferMilliseconds = widget.initialProfile is VarProfile
      ? (widget.initialProfile as VarProfile).prebufferMilliseconds
      : 1000;
  late int _silenceSeconds = widget.initialProfile is VarProfile
      ? (widget.initialProfile as VarProfile).silenceSeconds
      : 3;
  List<InputDevice> _devices = [];
  String? _replacedMicrophoneName;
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
      if (mounted) {
        setState(() {
          if (_microphoneId != null &&
              !devices.any((device) => device.id == _microphoneId)) {
            _replacedMicrophoneName =
                _selectedDevice?.label ??
                widget.initialProfile.microphoneName ??
                _microphoneId;
            _microphoneId = null;
          }
          _devices = devices;
        });
      }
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
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                key: ValueKey(_microphoneId),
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
                        if (mounted) {
                          setState(() {
                            _microphoneId = value;
                            _replacedMicrophoneName = null;
                          });
                        }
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
              if (_replacedMicrophoneName != null)
                Text(
                  strings.microphoneFallback(_replacedMicrophoneName!),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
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
              if (widget.voiceActivated)
                _VarThresholdControl(
                  level: _previewLevel,
                  threshold: _threshold,
                  onChanged: (value) => setState(() => _threshold = value),
                )
              else
                Semantics(
                  label: strings.microphoneLevel,
                  value: strings.inputLevelPercent(
                    (_previewLevel * 100).round(),
                  ),
                  child: LinearProgressIndicator(value: _previewLevel),
                ),
              if (widget.voiceActivated) ...[
                const SizedBox(height: 12),
                Text(strings.varPrebuffer(_prebufferMilliseconds)),
                Slider(
                  value: _prebufferMilliseconds.toDouble(),
                  min: 0,
                  max: 3000,
                  divisions: 30,
                  onChanged: (value) =>
                      setState(() => _prebufferMilliseconds = value.round()),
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
              if (_previewError != null)
                Text(
                  strings.microphoneTestFailed('$_previewError'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              DropdownButtonFormField<String>(
                initialValue: _offlineModelId,
                isExpanded: true,
                decoration: InputDecoration(labelText: strings.chooseModel),
                items: [
                  for (final model in _offlineModels)
                    DropdownMenuItem(
                      value: model,
                      child: Text(strings.whisperModel(model)),
                    ),
                ],
                onChanged: _offlineModels.isEmpty
                    ? null
                    : (value) => setState(() => _offlineModelId = value),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(strings.autoTranscribeRecording),
                subtitle: Text(
                  _offlineModelId == null
                      ? strings.autoTranscribeRequiresModel
                      : strings.autoTranscribeModel(_offlineModelId!),
                ),
                value: _autoTranscribe && _offlineModelId != null,
                onChanged: _offlineModelId == null
                    ? null
                    : (value) =>
                          setState(() => _autoTranscribe = value ?? false),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(strings.liveTranscribeRecording),
                value: _liveTranscribe && _offlineModelId != null,
                onChanged: _offlineModelId == null
                    ? null
                    : (value) =>
                          setState(() => _liveTranscribe = value ?? false),
              ),
                      CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(strings.onlineTranscribeRecording),
                      subtitle: Text(widget.onlineAvailable
                        ? strings.onlineTranscribeEstimate
                        : strings.openAiNeedsCheck),
                      value: _onlineTranscribe && widget.onlineAvailable,
                      onChanged: widget.onlineAvailable
                        ? (value) => setState(() => _onlineTranscribe = value ?? false)
                        : null,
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
                          autoTranscribe:
                              _autoTranscribe && _offlineModelId != null,
                          liveTranscribe:
                              _liveTranscribe && _offlineModelId != null,
                          offlineModelId: _offlineModelId,
                          onlineTranscribe: _onlineTranscribe && widget.onlineAvailable,
                          threshold: _threshold,
                          prebufferMilliseconds: _prebufferMilliseconds,
                          silenceSeconds: _silenceSeconds,
                        )
                      : RecordingProfile(
                          directory: _directory,
                          namePattern: _nameController.text,
                          microphoneId: _microphoneId,
                          microphoneName: selectedDevice?.label,
                          autoTranscribe:
                              _autoTranscribe && _offlineModelId != null,
                          liveTranscribe:
                              _liveTranscribe && _offlineModelId != null,
                          offlineModelId: _offlineModelId,
                          onlineTranscribe: _onlineTranscribe && widget.onlineAvailable,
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

class RecordingStatusColors extends ThemeExtension<RecordingStatusColors> {
  const RecordingStatusColors({required this.paused});

  final Color paused;

  static RecordingStatusColors forBrightness(Brightness brightness) =>
      RecordingStatusColors(
        paused: brightness == Brightness.light
            ? const Color(0xFF805900)
            : const Color(0xFFFFCC70),
      );

  static RecordingStatusColors of(BuildContext context) =>
      Theme.of(context).extension<RecordingStatusColors>() ??
      forBrightness(Theme.of(context).brightness);

  @override
  RecordingStatusColors copyWith({Color? paused}) =>
      RecordingStatusColors(paused: paused ?? this.paused);

  @override
  RecordingStatusColors lerp(
    ThemeExtension<RecordingStatusColors>? other,
    double t,
  ) => other is RecordingStatusColors
      ? RecordingStatusColors(paused: Color.lerp(paused, other.paused, t)!)
      : this;
}

class LiveRecordingDialog extends StatefulWidget {
  const LiveRecordingDialog({
    super.key,
    required this.waveform,
    required this.startedAt,
    required this.microphoneName,
    this.microphoneId,
    this.loadInputDevices,
    this.onMicrophoneChanged,
    required this.currentPath,
    required this.recordedDuration,
    required this.isPaused,
    required this.isBusy,
    required this.onStop,
    required this.onPause,
    this.onDiscard,
    this.normalRecording,
    this.varRecording,
    this.offlineTranscriptionModel,
    this.onlineTranscriptionModel,
    this.liveTranscriptionModel,
    this.liveTranscriptionEnabled,
    this.livePreview,
    this.threshold = 0.15,
    this.silenceSeconds = 3,
    this.onThresholdChanged,
    this.onSilenceChanged,
    this.onVarSettingsSaved,
  });

  final LiveRecordingWaveform waveform;
  final DateTime startedAt;
  final String? microphoneName;
  final String? microphoneId;
  final Future<List<InputDevice>> Function()? loadInputDevices;
  final Future<void> Function(InputDevice?)? onMicrophoneChanged;
  final String? Function() currentPath;
  final Duration Function() recordedDuration;
  final bool Function() isPaused;
  final bool Function() isBusy;
  final Future<bool> Function() onStop;
  final Future<void> Function() onPause;
  final Future<bool> Function()? onDiscard;
  final WavRecording? normalRecording;
  final VoiceActivatedRecording? varRecording;
  final String? offlineTranscriptionModel;
  final String? onlineTranscriptionModel;
  final String? liveTranscriptionModel;
  final bool? liveTranscriptionEnabled;
  final ValueListenable<LiveTranscriptPreview>? livePreview;
  final double threshold;
  final int silenceSeconds;
  final ValueChanged<double>? onThresholdChanged;
  final ValueChanged<int>? onSilenceChanged;
  final VoidCallback? onVarSettingsSaved;

  @override
  State<LiveRecordingDialog> createState() => _LiveRecordingDialogState();
}

class _LiveRecordingDialogState extends State<LiveRecordingDialog>
    with SingleTickerProviderStateMixin {
  late final Timer _ticker;
  final ScrollController _transcriptScroll = ScrollController();
  late final AnimationController _waveformMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 20),
  );
  String _lastTranscriptText = '';
  int _lastWaveformColumn = 0;
  int _waveformStep = 0;
  late double _threshold = widget.threshold;
  late int _silenceSeconds = widget.silenceSeconds;
  bool _busy = false;
  late String? _microphoneId = widget.microphoneId;
  late String? _microphoneName = widget.microphoneName;
  List<InputDevice> _devices = [];
  bool _loadingDevices = false;
  Object? _deviceError;
  Object? _switchError;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _lastWaveformColumn = widget.waveform.totalColumns;
    widget.waveform.addListener(_animateWaveform);
    widget.livePreview?.addListener(_followTranscript);
    if (widget.onMicrophoneChanged != null) _loadDevices();
  }

  @override
  void didUpdateWidget(LiveRecordingDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.livePreview != widget.livePreview) {
      oldWidget.livePreview?.removeListener(_followTranscript);
      widget.livePreview?.addListener(_followTranscript);
      _lastTranscriptText = '';
    }
    if (oldWidget.waveform != widget.waveform) {
      oldWidget.waveform.removeListener(_animateWaveform);
      widget.waveform.addListener(_animateWaveform);
      _lastWaveformColumn = widget.waveform.totalColumns;
      _waveformStep = 0;
    }
  }

  void _animateWaveform() {
    final column = widget.waveform.totalColumns;
    _waveformStep = (column - _lastWaveformColumn).clamp(0, 4);
    _lastWaveformColumn = column;
    if (_waveformStep > 0) {
      _waveformMotion.duration = Duration(milliseconds: 20 * _waveformStep);
      _waveformMotion.forward(from: 0);
    }
  }

  void _followTranscript() {
    final text = widget.livePreview?.value.text ?? '';
    if (text.isEmpty || text == _lastTranscriptText) return;
    _lastTranscriptText = text;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _transcriptScroll.hasClients) {
        _transcriptScroll.animateTo(
          _transcriptScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _loadDevices() async {
    setState(() {
      _loadingDevices = true;
      _deviceError = null;
      _switchError = null;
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
      return await recorder.listInputDevices();
    } finally {
      await recorder.dispose();
    }
  }

  Future<void> _switchMicrophone(String? id) async {
    if (_busy || widget.isBusy() || id == _microphoneId) return;
    final selected = _devices.where((device) => device.id == id);
    if (id != null && selected.isEmpty) return;
    setState(() {
      _busy = true;
      _switchError = null;
    });
    try {
      await widget.onMicrophoneChanged!(
        selected.isEmpty ? null : selected.first,
      );
      if (mounted) {
        setState(() {
          _microphoneId = id;
          _microphoneName = selected.isEmpty ? null : selected.first.label;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _switchError = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _ticker.cancel();
    widget.waveform.removeListener(_animateWaveform);
    _waveformMotion.dispose();
    widget.livePreview?.removeListener(_followTranscript);
    _transcriptScroll.dispose();
    super.dispose();
  }

  String _duration(Duration duration) =>
      '${duration.inHours.toString().padLeft(2, '0')}:${(duration.inMinutes % 60).toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || widget.isBusy()) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final liveEnabled =
        widget.liveTranscriptionEnabled ??
        widget.offlineTranscriptionModel != null;
    final active = widget.varRecording;
    final level = widget.normalRecording?.level ?? active!.level;
    final path = widget.currentPath();
    final isMonitoring = active != null && active.currentPath == null;
    final isPaused = active == null && widget.isPaused();
    final status = isMonitoring
        ? strings.varMonitoring
        : isPaused
        ? strings.recordingPaused
        : strings.recordingStatus;
    final statusColor = isMonitoring
        ? colors.onSurfaceVariant
        : isPaused
        ? RecordingStatusColors.of(context).paused
        : colors.error;
    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 720,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      active == null
                          ? strings.normalRecording
                          : strings.varRecordingShort,
                      style: Theme.of(context).textTheme.titleLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _LiveRecordingStateIcon(
                    recording: !isPaused && !isMonitoring,
                    paused: isPaused,
                    color: statusColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    status,
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: statusColor),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: widget.onlineTranscriptionModel != null
                        ? strings.onlineTranscribeRecording
                        : widget.offlineTranscriptionModel != null
                        ? strings.transcriptionModeOffline
                        : liveEnabled
                        ? strings.liveTranscribeRecording
                        : strings.transcriptionModeOff,
                    child: SizedBox.square(
                      dimension: 36,
                      child: Icon(
                        widget.onlineTranscriptionModel != null
                            ? Icons.cloud_upload_outlined
                            : widget.offlineTranscriptionModel != null
                            ? Icons.offline_bolt_outlined
                            : liveEnabled
                            ? Icons.subtitles_outlined
                            : Icons.subtitles_off_outlined,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Tooltip(
                    message:
                        (widget.offlineTranscriptionModel ??
                          widget.liveTranscriptionModel ??
                          widget.onlineTranscriptionModel) ==
                            null
                        ? strings.recordingModelNone
                        : strings.recordingModelName(
                            (widget.offlineTranscriptionModel ??
                              widget.liveTranscriptionModel ??
                              widget.onlineTranscriptionModel)!,
                          ),
                    child: SizedBox.square(
                      dimension: 36,
                      child: Icon(
                        Icons.memory_outlined,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: strings.minimizeRecording,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.minimize),
                  ),
                  IconButton(
                    tooltip: strings.close,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        path == null
                            ? active?.lastSegmentPath == null
                                  ? strings.varMonitoring
                                  : strings.varLastSegment(
                                      active!.lastSegmentPath!
                                          .split(Platform.pathSeparator)
                                          .last,
                                    )
                            : path.split(Platform.pathSeparator).last,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (widget.onMicrophoneChanged == null)
                        Text(widget.microphoneName ?? strings.defaultMicrophone)
                      else
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String?>(
                                key: ValueKey(_microphoneId),
                                initialValue: _microphoneId,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: strings.microphoneInput,
                                ),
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
                                  if (_microphoneId != null &&
                                      !_devices.any(
                                        (device) => device.id == _microphoneId,
                                      ))
                                    DropdownMenuItem<String?>(
                                      value: _microphoneId,
                                      enabled: false,
                                      child: Text(
                                        _microphoneName ?? _microphoneId!,
                                      ),
                                    ),
                                ],
                                onChanged:
                                    _loadingDevices ||
                                        _deviceError != null ||
                                        _busy ||
                                        widget.isBusy()
                                    ? null
                                    : _switchMicrophone,
                              ),
                            ),
                            IconButton(
                              tooltip: strings.refreshMicrophones,
                              onPressed: _loadingDevices || _busy
                                  ? null
                                  : _loadDevices,
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                      if (_loadingDevices) const LinearProgressIndicator(),
                      if (_deviceError != null)
                        Text(
                          strings.microphoneLoadFailed('$_deviceError'),
                          style: TextStyle(color: colors.error),
                        ),
                      if (_switchError != null)
                        Text(
                          strings.recordingFailed('$_switchError'),
                          style: TextStyle(color: colors.error),
                        ),
                      const SizedBox(height: 8),
                      ValueListenableBuilder<double>(
                        valueListenable: level,
                        builder: (context, value, child) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              strings.inputLevelPercent((value * 100).round()),
                            ),
                            Semantics(
                              label: strings.inputLevel,
                              value: strings.inputLevelPercent(
                                (value * 100).round(),
                              ),
                              child: LinearProgressIndicator(value: value),
                            ),
                          ],
                        ),
                      ),
                      AnimatedBuilder(
                        animation: Listenable.merge([
                          widget.waveform,
                          widget.waveform.segments,
                          _waveformMotion,
                        ]),
                        builder: (context, child) => RepaintBoundary(
                          key: const ValueKey('live-waveform'),
                          child: SizedBox(
                            height: 128,
                            child: CustomPaint(
                              size: const Size(double.infinity, 128),
                              painter: _LiveWaveformPainter(
                                widget.waveform.value,
                                widget.waveform.segments.value,
                                widget.waveform.totalColumns,
                                colors,
                                scrollShift:
                                    _waveformStep * (1 - _waveformMotion.value),
                                segmentLabel: strings.waveformSegment,
                                textDirection: Directionality.of(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      DecoratedBox(
                        key: const ValueKey('live-transcript-preview'),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHigh,
                          border: Border(
                            top: BorderSide(color: colors.outlineVariant),
                          ),
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 180),
                          child: SingleChildScrollView(
                            key: const ValueKey('live-transcript-scroll'),
                            controller: _transcriptScroll,
                            padding: const EdgeInsets.all(16),
                            child: !liveEnabled
                              ? Text(widget.onlineTranscriptionModel != null
                                ? strings.liveTranscriptFinalNote
                                : strings.transcriptionModeOff)
                                : widget.livePreview == null
                                ? Text(strings.liveTranscriptWaiting)
                                : ValueListenableBuilder<LiveTranscriptPreview>(
                                    valueListenable: widget.livePreview!,
                                    builder: (context, preview, child) =>
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (preview.text.isNotEmpty)
                                              SelectableText(preview.text)
                                            else if (preview.error != null)
                                              Text(
                                                strings.liveTranscriptError(
                                                  '${preview.error}',
                                                ),
                                                style: TextStyle(
                                                  color: colors.error,
                                                ),
                                              )
                                            else if (preview.backlog >
                                                Duration.zero)
                                              Text(
                                                strings.liveTranscriptDelay(
                                                  preview.backlog.inSeconds,
                                                ),
                                              )
                                            else
                                              Text(
                                                strings.liveTranscriptWaiting,
                                              ),
                                          ],
                                        ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 24,
                        children: [
                          Text(
                            strings.recordingElapsed(
                              _duration(
                                DateTime.now().difference(widget.startedAt),
                              ),
                            ),
                          ),
                          Text(
                            strings.recordedDuration(
                              _duration(widget.recordedDuration()),
                            ),
                          ),
                          if (active != null)
                            Text(strings.varSegmentsCount(active.segmentCount)),
                        ],
                      ),
                      if (active != null) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 16,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _WaveformLegend(
                              color: colors.tertiary,
                              label: strings.waveformSegmentStart,
                            ),
                            _WaveformLegend(
                              color: colors.error,
                              label: strings.waveformSegmentEnd,
                            ),
                          ],
                        ),
                        ValueListenableBuilder<double>(
                          valueListenable: level,
                          builder: (context, value, child) =>
                              _VarThresholdControl(
                                level: value,
                                threshold: _threshold,
                                showLevelLabel: false,
                                onChanged: (newValue) {
                                  widget.onThresholdChanged?.call(newValue);
                                  setState(() => _threshold = newValue);
                                },
                                onChangeEnd: (_) =>
                                    widget.onVarSettingsSaved?.call(),
                              ),
                        ),
                        Text(strings.varSilence(_silenceSeconds)),
                        Slider(
                          value: _silenceSeconds.clamp(1, 30).toDouble(),
                          min: 1,
                          max: 30,
                          divisions: 29,
                          onChanged: (value) {
                            final seconds = value.round();
                            widget.onSilenceChanged?.call(seconds);
                            setState(() => _silenceSeconds = seconds);
                          },
                          onChangeEnd: (_) => widget.onVarSettingsSaved?.call(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (active == null) ...[
                    OutlinedButton.icon(
                      onPressed: _busy || widget.isBusy()
                          ? null
                          : () => _run(widget.onPause),
                      icon: Icon(
                        widget.isPaused() ? Icons.play_arrow : Icons.pause,
                      ),
                      label: Text(
                        widget.isPaused()
                            ? strings.resumeRecording
                            : strings.pauseRecording,
                      ),
                    ),
                    if (widget.onDiscard != null)
                      TextButton.icon(
                        onPressed: _busy || widget.isBusy()
                            ? null
                            : () => _run(() async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: Text(strings.discardRecording),
                                    content: Text(
                                      strings.discardRecordingConfirm,
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: Text(strings.keepRecording),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: Text(strings.discardRecording),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed == true && mounted) {
                                  await widget.onDiscard!();
                                }
                              }),
                        icon: const Icon(Icons.delete_outline),
                        label: Text(strings.discardRecording),
                      ),
                  ],
                  FilledButton.icon(
                    onPressed: _busy || widget.isBusy()
                        ? null
                        : () => _run(() async {
                            await widget.onStop();
                          }),
                    icon: const Icon(Icons.stop),
                    label: Text(strings.stopRecording),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveRecordingStateIcon extends StatefulWidget {
  const _LiveRecordingStateIcon({
    required this.recording,
    required this.paused,
    required this.color,
  });

  final bool recording;
  final bool paused;
  final Color color;

  @override
  State<_LiveRecordingStateIcon> createState() =>
      _LiveRecordingStateIconState();
}

class _LiveRecordingStateIconState extends State<_LiveRecordingStateIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  late final Timer _pulseTimer;

  @override
  void initState() {
    super.initState();
    if (widget.recording) _pulse.forward();
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 1300), (_) {
      if (widget.recording) _pulse.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(_LiveRecordingStateIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recording == oldWidget.recording) return;
    if (widget.recording) {
      _pulse.forward(from: 0);
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulseTimer.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    key: const ValueKey('recording-state-icon'),
    dimension: 28,
    child: widget.recording
        ? AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) => Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 14 + 14 * _pulse.value,
                  height: 14 + 14 * _pulse.value,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: widget.color.withValues(alpha: 1 - _pulse.value),
                      width: 2,
                    ),
                  ),
                ),
                Icon(Icons.circle, size: 12, color: widget.color),
              ],
            ),
          )
        : Icon(
            widget.paused ? Icons.pause_circle_filled : Icons.mic_none_outlined,
            size: 22,
            color: widget.color,
          ),
  );
}

class RecordingStatusIndicator extends StatefulWidget {
  const RecordingStatusIndicator({super.key, required this.recording});

  final bool recording;

  @override
  State<RecordingStatusIndicator> createState() =>
      _RecordingStatusIndicatorState();
}

class _RecordingStatusIndicatorState extends State<RecordingStatusIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  @override
  void initState() {
    super.initState();
    if (widget.recording) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(RecordingStatusIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recording == oldWidget.recording) return;
    if (widget.recording) {
      _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FadeTransition(
      opacity: widget.recording
          ? Tween<double>(begin: 0.4, end: 1).animate(_pulse)
          : const AlwaysStoppedAnimation(1),
      child: Icon(
        widget.recording ? Icons.circle : Icons.circle_outlined,
        size: 18,
        color: widget.recording ? colors.error : colors.onSurfaceVariant,
      ),
    );
  }
}

class _WaveformLegend extends StatelessWidget {
  const _WaveformLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(width: 4, height: 16, child: ColoredBox(color: color)),
      const SizedBox(width: 6),
      Text(label),
    ],
  );
}

class _LiveWaveformPainter extends CustomPainter {
  _LiveWaveformPainter(
    this.peaks,
    this.segments,
    this.totalColumns,
    this.colors, {
    required this.scrollShift,
    required this.segmentLabel,
    required this.textDirection,
  });

  final List<double> peaks;
  final List<LiveWaveformSegment> segments;
  final int totalColumns;
  final ColorScheme colors;
  final double scrollShift;
  final String Function(int) segmentLabel;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = colors.primary
      ..strokeWidth = 1;
    const axisHeight = 20.0;
    const labelHeight = 24.0;
    final center = (size.height - axisHeight + labelHeight) / 2;
    final extent = (size.height - axisHeight - labelHeight) / 2;
    canvas.drawLine(
      Offset(0, center),
      Offset(size.width, center),
      Paint()..color = colors.outlineVariant,
    );
    final shift = scrollShift * size.width / LiveRecordingWaveform.maxColumns;
    final firstColumn = totalColumns - LiveRecordingWaveform.maxColumns;
    double columnX(double column) =>
        (column - firstColumn) * size.width / LiveRecordingWaveform.maxColumns +
        shift;
    if (peaks.isNotEmpty) {
      final shape = Path();
      final firstPeak = totalColumns - peaks.length + 1;
      for (var index = 0; index < peaks.length; index++) {
        final x = columnX((firstPeak + index).toDouble());
        if (index == 0) {
          shape.moveTo(x, center - peaks[index] * extent);
        } else {
          shape.lineTo(x, center - peaks[index] * extent);
        }
      }
      for (var index = peaks.length - 1; index >= 0; index--) {
        shape.lineTo(
          columnX((firstPeak + index).toDouble()),
          center + peaks[index] * extent,
        );
      }
      shape.close();
      canvas.drawPath(
        shape,
        Paint()..color = colors.primary.withValues(alpha: 0.28),
      );
      canvas.drawPath(shape, paint..style = PaintingStyle.stroke);
    }
    const columnsPerSecond = 50;
    const tickInterval = 5 * columnsPerSecond;
    final firstTick = (math.max(0, firstColumn) / tickInterval).ceil();
    for (
      var tick = firstTick * tickInterval;
      tick <= totalColumns;
      tick += tickInterval
    ) {
      final x = columnX(tick.toDouble());
      if (x < 0 || x > size.width) continue;
      canvas.drawLine(
        Offset(x, size.height - axisHeight),
        Offset(x, size.height - axisHeight + 4),
        Paint()..color = colors.outline,
      );
      final seconds = tick ~/ columnsPerSecond;
      final label = TextPainter(
        text: TextSpan(
          text: '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 10),
        ),
        textDirection: textDirection,
      )..layout();
      label.paint(
        canvas,
        Offset(
          (x - label.width / 2).clamp(0, size.width - label.width),
          size.height - 14,
        ),
      );
    }
    for (final segment in segments) {
      final startX = columnX(segment.start);
      final endX = segment.end == null ? size.width : columnX(segment.end!);
      if (endX < 0 || startX > size.width) continue;
      for (final (position, color) in [
        (startX, colors.tertiary),
        if (segment.end != null) (endX, colors.error),
      ]) {
        if (position < 0 || position > size.width) continue;
        final x = position.clamp(2.0, size.width - 2);
        canvas.drawLine(
          Offset(x, 0),
          Offset(x, size.height),
          Paint()
            ..color = color
            ..strokeWidth = 3,
        );
      }
      final label = TextPainter(
        text: TextSpan(
          text: segmentLabel(segment.number),
          style: TextStyle(color: colors.onSurface, fontSize: 11),
        ),
        textDirection: textDirection,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width);
      final centerX =
          (startX.clamp(0, size.width) + endX.clamp(0, size.width)) / 2;
      label.paint(
        canvas,
        Offset(
          (centerX - label.width / 2).clamp(0, size.width - label.width),
          2,
        ),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LiveWaveformPainter oldDelegate) =>
      oldDelegate.peaks != peaks ||
      oldDelegate.segments != segments ||
      oldDelegate.totalColumns != totalColumns ||
      oldDelegate.colors != colors ||
      oldDelegate.scrollShift != scrollShift ||
      oldDelegate.segmentLabel != segmentLabel ||
      oldDelegate.textDirection != textDirection;
}

class _VarThresholdControl extends StatelessWidget {
  const _VarThresholdControl({
    required this.level,
    required this.threshold,
    required this.onChanged,
    this.onChangeEnd,
    this.showLevelLabel = true,
  });

  final double level;
  final double threshold;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final bool showLevelLabel;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(strings.varThreshold((threshold * 100).round())),
        if (showLevelLabel)
          Text(strings.inputLevelPercent((level * 100).round())),
        Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: LinearProgressIndicator(
                value: level,
                minHeight: 4,
                color: colors.tertiary,
                backgroundColor: colors.outlineVariant,
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: colors.primary.withValues(alpha: 0),
                inactiveTrackColor: colors.primary.withValues(alpha: 0),
                thumbColor: colors.primary,
              ),
              child: Slider(
                value: threshold.clamp(0.01, 1),
                min: 0.01,
                max: 1,
                divisions: 99,
                onChanged: onChanged,
                onChangeEnd: onChangeEnd,
              ),
            ),
          ],
        ),
      ],
    );
  }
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
              autoTranscribe: widget.profile.autoTranscribe,
              threshold: _threshold,
              prebufferMilliseconds: widget.profile.prebufferMilliseconds,
              silenceSeconds: _silenceSeconds,
            ),
          ),
          child: Text(strings.close),
        ),
      ],
    );
  }
}
