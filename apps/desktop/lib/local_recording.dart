import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';

Directory recordingModeDirectory(
  Directory root, {
  required bool voiceActivated,
}) => Directory(p.join(root.path, voiceActivated ? 'VAR' : 'Normal'));

class RecordingProfile {
  const RecordingProfile({
    required this.directory,
    required this.namePattern,
    this.microphoneId,
    this.microphoneName,
    this.autoTranscribe = false,
    this.liveTranscribe = false,
    this.offlineModelId,
    this.onlineTranscribe = false,
  });

  static const defaultPattern = 'Recording-[YYYY-MM-DD]_[HH-MM-SS]';

  final String directory;
  final String namePattern;
  final String? microphoneId;
  final String? microphoneName;
  final bool autoTranscribe;
  final bool liveTranscribe;
  final String? offlineModelId;
  final bool onlineTranscribe;

  Map<String, Object?> toJson() => {
    'directory': directory,
    'namePattern': namePattern,
    if (microphoneId != null) 'microphoneId': microphoneId,
    if (microphoneName != null) 'microphoneName': microphoneName,
    'autoTranscribe': autoTranscribe,
    'liveTranscribe': liveTranscribe,
    if (offlineModelId != null) 'offlineModelId': offlineModelId,
    'onlineTranscribe': onlineTranscribe,
  };

  String encode() => jsonEncode(toJson());

  static RecordingProfile decode(String value) {
    final data = jsonDecode(value);
    if (data is! Map<String, dynamic> ||
        data['directory'] is! String ||
        (data['directory'] as String).trim().isEmpty ||
        data['namePattern'] is! String ||
        (data['microphoneId'] != null &&
            (data['microphoneId'] is! String ||
                (data['microphoneId'] as String).isEmpty)) ||
        (data['microphoneName'] != null && data['microphoneName'] is! String) ||
        (data['autoTranscribe'] != null && data['autoTranscribe'] is! bool) ||
        (data['liveTranscribe'] != null && data['liveTranscribe'] is! bool) ||
        (data['onlineTranscribe'] != null && data['onlineTranscribe'] is! bool) ||
        (data['offlineModelId'] != null &&
            (data['offlineModelId'] is! String ||
                (data['offlineModelId'] as String).isEmpty))) {
      throw const FormatException('Invalid recording profile.');
    }
    final profile = RecordingProfile(
      directory: data['directory'] as String,
      namePattern: data['namePattern'] as String,
      microphoneId: data['microphoneId'] as String?,
      microphoneName: data['microphoneName'] as String?,
      autoTranscribe: data['autoTranscribe'] as bool? ?? false,
      liveTranscribe:
          data['liveTranscribe'] as bool? ??
          (data['autoTranscribe'] as bool? ?? false),
      offlineModelId: data['offlineModelId'] as String?,
      onlineTranscribe: data['onlineTranscribe'] as bool? ?? false,
    );
    profile.fileName(DateTime.now(), 1);
    return profile;
  }

  String fileName(DateTime time, int counter) {
    final local = time.toLocal();
    final result = namePattern
        .replaceAll('[YYYY-MM-DD]', DateFormat('yyyy-MM-dd').format(local))
        .replaceAll('[HH-MM-SS]', DateFormat('HH-mm-ss').format(local))
        .replaceAll('[00001]', counter.toString().padLeft(5, '0'));
    if (result.isEmpty ||
        result == '.' ||
        result == '..' ||
        result.endsWith('.') ||
        result.endsWith(' ') ||
        RegExp(r'[<>:"/\\|?*\x00-\x1f\[\]]').hasMatch(result) ||
        RegExp(
          r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',
          caseSensitive: false,
        ).hasMatch(result)) {
      throw const FormatException('Invalid recording file name pattern.');
    }
    return result;
  }
}

class VarProfile extends RecordingProfile {
  const VarProfile({
    required super.directory,
    required super.namePattern,
    super.microphoneId,
    super.microphoneName,
    super.autoTranscribe,
    super.liveTranscribe,
    super.offlineModelId,
    super.onlineTranscribe,
    this.threshold = 0.15,
    this.prebufferMilliseconds = 1000,
    this.silenceSeconds = 3,
  });

  final double threshold;
  final int prebufferMilliseconds;
  final int silenceSeconds;

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'threshold': threshold,
    'prebufferMilliseconds': prebufferMilliseconds,
    'silenceSeconds': silenceSeconds,
  };

  static VarProfile decode(String value) {
    final base = RecordingProfile.decode(value);
    final data = jsonDecode(value) as Map<String, dynamic>;
    if (data['threshold'] is! num ||
        (data['prebufferMilliseconds'] is! int &&
            data['prebufferSeconds'] is! int) ||
        data['silenceSeconds'] is! int) {
      throw const FormatException('Invalid voice activation profile.');
    }
    final profile = VarProfile(
      directory: base.directory,
      namePattern: base.namePattern,
      microphoneId: base.microphoneId,
      microphoneName: base.microphoneName,
      autoTranscribe: base.autoTranscribe,
      liveTranscribe: base.liveTranscribe,
      offlineModelId: base.offlineModelId,
      onlineTranscribe: base.onlineTranscribe,
      threshold: (data['threshold'] as num).toDouble(),
      prebufferMilliseconds: data['prebufferMilliseconds'] is int
          ? data['prebufferMilliseconds'] as int
          : (data['prebufferSeconds'] as int) * 1000,
      silenceSeconds: data['silenceSeconds'] as int,
    );
    VarSegmenter(
      threshold: profile.threshold,
      prebufferMilliseconds: profile.prebufferMilliseconds,
      silenceSeconds: profile.silenceSeconds,
    );
    return profile;
  }
}

class RecordingDirectoryPreference {
  RecordingDirectoryPreference(this.settingsDirectory, this.defaultDirectory);

  final Directory settingsDirectory;
  final Directory defaultDirectory;

  File get _file => File(
    '${settingsDirectory.path}${Platform.pathSeparator}recording-directory.txt',
  );

  Future<Directory> load() async {
    if (!await _file.exists()) return defaultDirectory;
    final path = (await _file.readAsString()).trim();
    return path.isEmpty ? defaultDirectory : Directory(path);
  }

  Future<void> save(Directory? directory) async {
    await settingsDirectory.create(recursive: true);
    await _file.writeAsString(directory?.path ?? '', flush: true);
  }
}

File _reserveWavFile(Directory directory, String namePattern) {
  final profile = RecordingProfile(
    directory: directory.path,
    namePattern: namePattern,
  );
  final startedAt = DateTime.now();
  var index = 1;
  while (true) {
    final name = profile.fileName(startedAt, index);
    final suffix = index == 1 || namePattern.contains('[00001]')
        ? ''
        : '-$index';
    final file = File(
      '${directory.path}${Platform.pathSeparator}$name$suffix.wav',
    );
    index++;
    try {
      file.createSync(exclusive: true);
      return file;
    } on FileSystemException {
      if (!file.existsSync()) rethrow;
    }
  }
}

class VarSegmentChunk {
  const VarSegmentChunk({this.bytes, this.started = false, this.ended = false});

  final Uint8List? bytes;
  final bool started;
  final bool ended;
}

class VarSegmenter {
  VarSegmenter({
    required double threshold,
    required int prebufferMilliseconds,
    required int silenceSeconds,
  }) : _threshold = threshold,
       _silenceSeconds = silenceSeconds,
       _prebufferLimit =
           prebufferMilliseconds * WavRecording.sampleRate * 2 ~/ 1000 {
    if (threshold < 0.01 ||
        threshold > 1 ||
        prebufferMilliseconds < 0 ||
        prebufferMilliseconds > 3000 ||
        silenceSeconds < 1 ||
        silenceSeconds > 30) {
      throw RangeError('Invalid voice activation settings.');
    }
  }

  final Queue<Uint8List> _prebuffer = Queue<Uint8List>();
  final int _prebufferLimit;
  double _threshold;
  int _silenceSeconds;
  int _bufferedBytes = 0;
  int _silentBytes = 0;
  bool active = false;

  int get bufferedBytes => _bufferedBytes;

  set threshold(double value) {
    if (value < 0.01 || value > 1) throw RangeError.value(value);
    _threshold = value;
  }

  set silenceSeconds(int value) {
    if (value < 1 || value > 30) throw RangeError.value(value);
    _silenceSeconds = value;
  }

  VarSegmentChunk process(Uint8List bytes) {
    if (bytes.length.isOdd) {
      throw const FormatException('Incomplete PCM sample.');
    }
    if (bytes.isEmpty) return const VarSegmentChunk();
    final loud = WavRecording.peakLevel(bytes) >= _threshold;
    if (!active) {
      if (!loud) {
        if (_prebufferLimit == 0) return const VarSegmentChunk();
        if (bytes.length >= _prebufferLimit) {
          _prebuffer
            ..clear()
            ..add(
              Uint8List.fromList(bytes.sublist(bytes.length - _prebufferLimit)),
            );
          _bufferedBytes = _prebufferLimit;
          return const VarSegmentChunk();
        }
        _prebuffer.add(Uint8List.fromList(bytes));
        _bufferedBytes += bytes.length;
        while (_bufferedBytes > _prebufferLimit) {
          final oldest = _prebuffer.removeFirst();
          final excess = _bufferedBytes - _prebufferLimit;
          if (oldest.length > excess) {
            _prebuffer.addFirst(Uint8List.fromList(oldest.sublist(excess)));
            _bufferedBytes -= excess;
          } else {
            _bufferedBytes -= oldest.length;
          }
        }
        return const VarSegmentChunk();
      }
      final result = Uint8List(_bufferedBytes + bytes.length);
      var offset = 0;
      for (final buffered in _prebuffer) {
        result.setRange(offset, offset + buffered.length, buffered);
        offset += buffered.length;
      }
      result.setRange(offset, result.length, bytes);
      _prebuffer.clear();
      _bufferedBytes = 0;
      _silentBytes = 0;
      active = true;
      return VarSegmentChunk(bytes: result, started: true);
    }
    _silentBytes = loud ? 0 : _silentBytes + bytes.length;
    final ended = _silentBytes >= _silenceSeconds * WavRecording.sampleRate * 2;
    if (ended) {
      active = false;
      _silentBytes = 0;
    }
    return VarSegmentChunk(bytes: bytes, ended: ended);
  }

  void reset() {
    _prebuffer.clear();
    _bufferedBytes = 0;
    _silentBytes = 0;
    active = false;
  }
}

class WavRecording {
  WavRecording(
    this.directory, {
    this.namePattern = RecordingProfile.defaultPattern,
    this.microphoneId,
    this.onUnexpectedStop,
    this.onPcm,
    AudioRecorder? recorder,
  }) : _recorder = recorder ?? AudioRecorder();

  static const sampleRate = 16000;
  static const channels = 1;

  static double peakLevel(Uint8List bytes) {
    final samples = ByteData.sublistView(bytes);
    var peak = 0;
    for (var offset = 0; offset + 1 < samples.lengthInBytes; offset += 2) {
      final value = samples.getInt16(offset, Endian.little).abs();
      if (value > peak) peak = value;
    }
    return peak / 32768;
  }

  final Directory directory;
  final String namePattern;
  final String? microphoneId;
  final void Function(RecordStop)? onUnexpectedStop;
  final void Function(Uint8List)? onPcm;
  final ValueNotifier<double> level = ValueNotifier<double>(0);
  final AudioRecorder _recorder;
  RandomAccessFile? _output;
  WavFileWriter? _writer;
  StreamSubscription<Uint8List>? _subscription;
  StreamSubscription<RecordStop>? _stopSubscription;
  File? _file;
  Object? _streamError;
  RecordStop? unexpectedStop;
  bool _stopping = false;
  bool _paused = false;
  InputDevice? _selectedDevice;
  DateTime? _lastLevelUpdate;

  void _reportStreamFailure(Object error, {RecordStop? stop}) {
    if (_streamError != null) return;
    _streamError = error;
    unexpectedStop =
        stop ?? RecordStop(reason: RecordStopReason.error, error: '$error');
    onUnexpectedStop?.call(unexpectedStop!);
  }

  Duration get recordedDuration => Duration(
    microseconds:
        (_writer?.audioBytes ?? 0) *
        Duration.microsecondsPerSecond ~/
        (sampleRate * channels * 2),
  );

  Future<File> start() async {
    if (_output != null) throw StateError('Recording is already active.');
    if (!await _recorder.hasPermission()) {
      throw StateError('Microphone access is not available.');
    }
    InputDevice? selectedDevice;
    if (microphoneId != null) {
      final devices = await _recorder.listInputDevices();
      for (final device in devices) {
        if (device.id == microphoneId) selectedDevice = device;
      }
      if (selectedDevice == null) {
        throw StateError('Selected microphone is unavailable.');
      }
    }
    await directory.create(recursive: true);
    final file = _reserveWavFile(directory, namePattern);
    final output = await file.open(mode: FileMode.write);
    _file = file;
    _output = output;
    _writer = WavFileWriter(output);
    _streamError = null;
    unexpectedStop = null;
    try {
      _writer!.write(Uint8List(0));
      _stopSubscription = _recorder.onStopped().listen((event) {
        if (event.reason == RecordStopReason.stop) return;
        _reportStreamFailure(
          StateError(event.error ?? event.reason.name),
          stop: event,
        );
      });
      await _startReplacementStream(selectedDevice);
      _selectedDevice = selectedDevice;
      return file;
    } catch (_) {
      await _stopSubscription?.cancel();
      _stopSubscription = null;
      await output.close();
      _output = null;
      _writer = null;
      _file = null;
      rethrow;
    }
  }

  Future<void> pause() async {
    if (_output == null) return;
    await _recorder.pause();
    _paused = true;
    level.value = 0;
  }

  Future<void> resume() async {
    if (_output == null) return;
    await _recorder.resume();
    _paused = false;
  }

  Future<void> switchMicrophone(InputDevice? device) async {
    if (_output == null || _streamError != null) {
      throw StateError('Recording is not active.');
    }
    if (device?.id == _selectedDevice?.id) return;
    if (device != null &&
        !(await _recorder.listInputDevices()).any(
          (input) => input.id == device.id,
        )) {
      throw StateError('Selected microphone is unavailable.');
    }
    final previous = _selectedDevice;
    _stopping = true;
    try {
      await _subscription?.cancel();
      _subscription = null;
      try {
        await _recorder.stop();
      } catch (error) {
        _reportStreamFailure(error);
        rethrow;
      }
      try {
        await _startReplacementStream(device);
        _selectedDevice = device;
      } catch (error) {
        try {
          await _startReplacementStream(previous);
        } catch (restoreError) {
          _reportStreamFailure(restoreError);
        }
        rethrow;
      }
    } finally {
      _stopping = false;
    }
  }

  Future<void> _startReplacementStream(InputDevice? device) async {
    final stream = await _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: channels,
        device: device,
        audioRouteChange: AudioRouteChangeMode.stop,
      ),
    );
    if (_paused) {
      try {
        await _recorder.pause();
      } catch (_) {
        await _recorder.stop();
        rethrow;
      }
    }
    _subscription = stream.listen(
      (bytes) {
        try {
          _writer!.write(bytes);
          onPcm?.call(bytes);
          final now = DateTime.now();
          if (_lastLevelUpdate == null ||
              now.difference(_lastLevelUpdate!).inMilliseconds >= 100) {
            _lastLevelUpdate = now;
            level.value = peakLevel(bytes);
          }
        } catch (error) {
          _reportStreamFailure(error);
        }
      },
      onError: (Object error) => _reportStreamFailure(error),
      onDone: () {
        if (!_stopping) {
          _reportStreamFailure(
            StateError('Microphone stream ended unexpectedly.'),
          );
        }
      },
    );
  }

  Future<File?> stop() async {
    if (_output == null) return null;
    _stopping = true;
    try {
      await _recorder.stop();
      if (_streamError != null) {
        throw StateError('Recording failed: $_streamError');
      }
      return _file;
    } finally {
      await _subscription?.cancel();
      await _stopSubscription?.cancel();
      await _output?.close();
      _output = null;
      _writer = null;
      _subscription = null;
      _stopSubscription = null;
      _file = null;
      _selectedDevice = null;
      _paused = false;
      level.value = 0;
      _stopping = false;
    }
  }

  Future<void> discard() async {
    final file = await stop();
    if (file != null) await file.delete();
  }

  Future<void> dispose() async {
    try {
      if (_output != null) await stop();
    } finally {
      await _recorder.dispose();
      level.dispose();
    }
  }
}

class LiveWaveformSegment {
  const LiveWaveformSegment({
    required this.number,
    required this.start,
    this.end,
  });

  final int number;
  final double start;
  final double? end;
}

class LiveRecordingWaveform extends ValueNotifier<List<double>> {
  LiveRecordingWaveform() : super(const []);

  static const samplesPerColumn = 320;
  static const maxColumns = 3000;
  final ValueNotifier<List<LiveWaveformSegment>> segments = ValueNotifier([]);
  int _samplesInColumn = 0;
  int _totalSamples = 0;
  double _sumSquares = 0;
  double _smoothedLevel = 0;
  int? _pendingByte;

  int get totalColumns => _totalSamples ~/ samplesPerColumn;

  void startSegment(int number) {
    segments.value = [
      ...segments.value.where(
        (segment) =>
            segment.end == null ||
            segment.end! >= _totalSamples / samplesPerColumn - maxColumns,
      ),
      LiveWaveformSegment(
        number: number,
        start: _totalSamples / samplesPerColumn,
      ),
    ];
  }

  void endSegment() {
    if (segments.value.isEmpty || segments.value.last.end != null) return;
    segments.value = [
      ...segments.value.take(segments.value.length - 1),
      LiveWaveformSegment(
        number: segments.value.last.number,
        start: segments.value.last.start,
        end: _totalSamples / samplesPerColumn,
      ),
    ];
  }

  void addPcm(Uint8List bytes) {
    for (final byte in bytes) {
      if (_pendingByte == null) {
        _pendingByte = byte;
        continue;
      }
      final sample = (_pendingByte! | (byte << 8)).toSigned(16).abs();
      _pendingByte = null;
      _totalSamples++;
      final level = sample / 32768;
      _sumSquares += level * level;
      if (++_samplesInColumn == samplesPerColumn) {
        final rms = math.sqrt(_sumSquares / samplesPerColumn);
        _smoothedLevel += (rms - _smoothedLevel) * 0.65;
        if (_smoothedLevel < 0.00001) _smoothedLevel = 0;
        value = [
          if (value.length == maxColumns) ...value.skip(1) else ...value,
          _smoothedLevel,
        ];
        _sumSquares = 0;
        _samplesInColumn = 0;
      }
    }
  }

  void reset() {
    _samplesInColumn = 0;
    _totalSamples = 0;
    _sumSquares = 0;
    _smoothedLevel = 0;
    _pendingByte = null;
    value = const [];
    segments.value = const [];
  }

  @override
  void dispose() {
    segments.dispose();
    super.dispose();
  }
}

class VoiceActivatedRecording {
  VoiceActivatedRecording(
    this.profile, {
    this.onSegmentChanged,
    this.onUnexpectedStop,
    this.onPcm,
    this.onRecordedPcm,
    AudioRecorder? recorder,
  }) : _recorder = recorder ?? AudioRecorder(),
       _segmenter = VarSegmenter(
         threshold: profile.threshold,
         prebufferMilliseconds: profile.prebufferMilliseconds,
         silenceSeconds: profile.silenceSeconds,
       );

  final VarProfile profile;
  final void Function()? onSegmentChanged;
  final void Function(RecordStop)? onUnexpectedStop;
  final void Function(Uint8List)? onPcm;
  final void Function(Uint8List)? onRecordedPcm;
  final AudioRecorder _recorder;
  final VarSegmenter _segmenter;
  final ValueNotifier<double> level = ValueNotifier<double>(0);
  StreamSubscription<Uint8List>? _subscription;
  StreamSubscription<RecordStop>? _stopSubscription;
  RandomAccessFile? _output;
  WavFileWriter? _writer;
  Object? _streamError;
  RecordStop? unexpectedStop;
  String? currentPath;
  String? lastSegmentPath;
  Duration lastSegmentDuration = Duration.zero;
  int segmentCount = 0;
  bool monitoring = false;
  bool _stopping = false;
  InputDevice? _selectedDevice;
  DateTime? _lastLevelUpdate;

  Duration get currentDuration => Duration(
    microseconds:
        (_writer?.audioBytes ?? 0) *
        Duration.microsecondsPerSecond ~/
        (WavRecording.sampleRate * WavRecording.channels * 2),
  );

  void setThreshold(double value) => _segmenter.threshold = value;

  void setSilenceSeconds(int value) => _segmenter.silenceSeconds = value;

  void _reportFailure(Object error, {RecordStop? stop}) {
    if (_streamError != null) return;
    _streamError = error;
    unexpectedStop =
        stop ?? RecordStop(reason: RecordStopReason.error, error: '$error');
    onUnexpectedStop?.call(unexpectedStop!);
  }

  Future<void> start() async {
    if (monitoring) throw StateError('Voice activation is already active.');
    if (!await _recorder.hasPermission()) {
      throw StateError('Microphone access is not available.');
    }
    InputDevice? selectedDevice;
    if (profile.microphoneId != null) {
      for (final device in await _recorder.listInputDevices()) {
        if (device.id == profile.microphoneId) selectedDevice = device;
      }
      if (selectedDevice == null) {
        throw StateError('Selected microphone is unavailable.');
      }
    }
    await Directory(profile.directory).create(recursive: true);
    _streamError = null;
    unexpectedStop = null;
    _segmenter.reset();
    try {
      _stopSubscription = _recorder.onStopped().listen((event) {
        if (event.reason != RecordStopReason.stop) {
          _reportFailure(
            StateError(event.error ?? event.reason.name),
            stop: event,
          );
        }
      });
      final stream = await _recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: WavRecording.sampleRate,
          numChannels: WavRecording.channels,
          device: selectedDevice,
          audioRouteChange: AudioRouteChangeMode.stop,
        ),
      );
      _selectedDevice = selectedDevice;
      monitoring = true;
      _listen(stream);
    } catch (_) {
      await _stopSubscription?.cancel();
      _stopSubscription = null;
      rethrow;
    }
  }

  void _receive(Uint8List bytes) {
    if (_streamError != null) return;
    try {
      final chunk = _segmenter.process(bytes);
      if (chunk.started) _openSegment();
      if (chunk.bytes != null) {
        _writer!.write(chunk.bytes!);
        onRecordedPcm?.call(chunk.bytes!);
      }
      onPcm?.call(bytes);
      if (chunk.ended) _closeSegment();
      final now = DateTime.now();
      if (_lastLevelUpdate == null ||
          now.difference(_lastLevelUpdate!).inMilliseconds >= 100) {
        _lastLevelUpdate = now;
        level.value = WavRecording.peakLevel(bytes);
      }
    } catch (error) {
      _reportFailure(error);
    }
  }

  void _listen(Stream<Uint8List> stream) {
    _subscription = stream.listen(
      _receive,
      onError: (Object error) => _reportFailure(error),
      onDone: () {
        if (!_stopping) {
          _reportFailure(StateError('Microphone stream ended unexpectedly.'));
        }
      },
    );
  }

  Future<void> switchMicrophone(InputDevice? device) async {
    if (!monitoring || _streamError != null) {
      throw StateError('Voice activation is not active.');
    }
    if (device?.id == _selectedDevice?.id) return;
    if (device != null &&
        !(await _recorder.listInputDevices()).any(
          (input) => input.id == device.id,
        )) {
      throw StateError('Selected microphone is unavailable.');
    }
    final previous = _selectedDevice;
    _stopping = true;
    try {
      await _subscription?.cancel();
      _subscription = null;
      try {
        await _recorder.stop();
      } catch (error) {
        _reportFailure(error);
        rethrow;
      }
      try {
        final stream = await _recorder.startStream(
          RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: WavRecording.sampleRate,
            numChannels: WavRecording.channels,
            device: device,
            audioRouteChange: AudioRouteChangeMode.stop,
          ),
        );
        _closeSegment();
        _segmenter.reset();
        _selectedDevice = device;
        level.value = 0;
        _listen(stream);
      } catch (error) {
        try {
          final stream = await _recorder.startStream(
            RecordConfig(
              encoder: AudioEncoder.pcm16bits,
              sampleRate: WavRecording.sampleRate,
              numChannels: WavRecording.channels,
              device: previous,
              audioRouteChange: AudioRouteChangeMode.stop,
            ),
          );
          _listen(stream);
        } catch (restoreError) {
          _reportFailure(restoreError);
        }
        rethrow;
      }
    } finally {
      _stopping = false;
    }
  }

  void _openSegment() {
    final file = _reserveWavFile(
      Directory(profile.directory),
      profile.namePattern,
    );
    final output = file.openSync(mode: FileMode.write);
    try {
      final writer = WavFileWriter(output);
      writer.write(Uint8List(0));
      _output = output;
      _writer = writer;
      currentPath = file.path;
      segmentCount++;
      onSegmentChanged?.call();
    } catch (_) {
      output.closeSync();
      rethrow;
    }
  }

  void _closeSegment() {
    final output = _output;
    if (output != null) {
      lastSegmentPath = currentPath;
      lastSegmentDuration = currentDuration;
      output.closeSync();
    }
    _output = null;
    _writer = null;
    currentPath = null;
    if (output != null) {
      onSegmentChanged?.call();
    }
  }

  Future<void> stop() async {
    if (!monitoring) return;
    _stopping = true;
    try {
      await _recorder.stop();
      if (_streamError != null) {
        throw StateError('Voice activation failed: $_streamError');
      }
    } finally {
      try {
        await _subscription?.cancel();
        await _stopSubscription?.cancel();
      } finally {
        _closeSegment();
        _segmenter.reset();
        _subscription = null;
        _stopSubscription = null;
        monitoring = false;
        _selectedDevice = null;
        _stopping = false;
        level.value = 0;
      }
    }
  }

  Future<void> dispose() async {
    try {
      if (monitoring) await stop();
    } finally {
      await _recorder.dispose();
      level.dispose();
    }
  }
}

class WavFileWriter {
  WavFileWriter(this.output);

  final RandomAccessFile output;
  int audioBytes = 0;

  void write(Uint8List bytes) {
    if (audioBytes + bytes.length > 0xFFFFFFFF - 36) {
      throw StateError('WAV file size limit reached.');
    }
    output.writeFromSync(bytes);
    audioBytes += bytes.length;
    final header = ByteData(44);
    void text(int offset, String value) {
      for (var index = 0; index < value.length; index++) {
        header.setUint8(offset + index, value.codeUnitAt(index));
      }
    }

    text(0, 'RIFF');
    header.setUint32(4, 36 + audioBytes, Endian.little);
    text(8, 'WAVE');
    text(12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, WavRecording.channels, Endian.little);
    header.setUint32(24, WavRecording.sampleRate, Endian.little);
    header.setUint32(
      28,
      WavRecording.sampleRate * WavRecording.channels * 2,
      Endian.little,
    );
    header.setUint16(32, WavRecording.channels * 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    text(36, 'data');
    header.setUint32(40, audioBytes, Endian.little);
    output.setPositionSync(0);
    output.writeFromSync(header.buffer.asUint8List());
    output.setPositionSync(44 + audioBytes);
    output.flushSync();
  }
}

Future<int?> _recoverableWavBytes(RandomAccessFile input) async {
  final header = await input.read(44);
  if (header.length != 44 ||
      String.fromCharCodes(header.sublist(0, 4)) != 'RIFF' ||
      String.fromCharCodes(header.sublist(8, 16)) != 'WAVEfmt ' ||
      String.fromCharCodes(header.sublist(36, 40)) != 'data') {
    throw const FormatException('Not a Voice Trace PCM WAV recording.');
  }
  final fields = ByteData.sublistView(header);
  if (fields.getUint32(16, Endian.little) != 16 ||
      fields.getUint16(20, Endian.little) != 1 ||
      fields.getUint16(22, Endian.little) != WavRecording.channels ||
      fields.getUint32(24, Endian.little) != WavRecording.sampleRate ||
      fields.getUint32(28, Endian.little) !=
          WavRecording.sampleRate * WavRecording.channels * 2 ||
      fields.getUint16(32, Endian.little) != WavRecording.channels * 2 ||
      fields.getUint16(34, Endian.little) != 16) {
    throw const FormatException('Unsupported WAV recording format.');
  }
  final fileBytes = await input.length();
  final audioBytes = (fileBytes - 44) & ~1;
  if (audioBytes == 0) {
    throw const FormatException('No complete audio samples to recover.');
  }
  if (audioBytes > 0xFFFFFFFF - 36) {
    throw const FormatException('WAV recording exceeds the format limit.');
  }
  if (audioBytes == fileBytes - 44 &&
      fields.getUint32(4, Endian.little) == 36 + audioBytes &&
      fields.getUint32(40, Endian.little) == audioBytes) {
    return null;
  }
  return audioBytes;
}

Future<bool> isRecoverableWavRecording(File source) async {
  final input = await source.open();
  try {
    return await _recoverableWavBytes(input) != null;
  } on FormatException {
    return false;
  } finally {
    await input.close();
  }
}

Future<File?> recoverWavRecording(File source) async {
  final input = await source.open();
  try {
    final audioBytes = await _recoverableWavBytes(input);
    if (audioBytes == null) return null;
    final recovered = _reserveWavFile(
      source.parent,
      '${p.basenameWithoutExtension(source.path)}-recovered',
    );
    final output = await recovered.open(mode: FileMode.write);
    try {
      final writer = WavFileWriter(output);
      output.writeFromSync(Uint8List(44));
      writer.write(Uint8List(0));
      await input.setPosition(44);
      var remaining = audioBytes;
      while (remaining > 0) {
        final bytes = await input.read(remaining < 65536 ? remaining : 65536);
        if (bytes.isEmpty) throw StateError('Recording ended during recovery.');
        writer.write(bytes);
        remaining -= bytes.length;
      }
    } finally {
      await output.close();
    }
    return recovered;
  } finally {
    await input.close();
  }
}
