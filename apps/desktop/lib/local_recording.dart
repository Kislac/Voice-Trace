import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:record/record.dart';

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

class WavRecording {
  WavRecording(this.directory);

  static const sampleRate = 16000;
  static const channels = 1;

  final Directory directory;
  final AudioRecorder _recorder = AudioRecorder();
  RandomAccessFile? _output;
  WavFileWriter? _writer;
  StreamSubscription<Uint8List>? _subscription;
  File? _file;
  Object? _streamError;

  Future<File> start() async {
    if (_output != null) throw StateError('Recording is already active.');
    if (!await _recorder.hasPermission()) {
      throw StateError('Microphone access is not available.');
    }
    await directory.create(recursive: true);
    final timestamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    var index = 0;
    File file;
    do {
      final suffix = index == 0 ? '' : '-$index';
      index++;
      file = File(
        '${directory.path}${Platform.pathSeparator}Recording-$timestamp$suffix.wav',
      );
    } while (await file.exists());

    final output = await file.open(mode: FileMode.write);
    _file = file;
    _output = output;
    _writer = WavFileWriter(output);
    _streamError = null;
    _writer!.write(Uint8List(0));
    try {
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: channels,
        ),
      );
      _subscription = stream.listen((bytes) {
        try {
          _writer!.write(bytes);
        } catch (error) {
          _streamError = error;
        }
      }, onError: (Object error) => _streamError = error);
      return file;
    } catch (_) {
      await output.close();
      _output = null;
      _writer = null;
      _file = null;
      rethrow;
    }
  }

  Future<File?> stop() async {
    if (_output == null) return null;
    try {
      await _recorder.stop();
      if (_streamError != null) {
        throw StateError('Recording failed: $_streamError');
      }
      return _file;
    } finally {
      await _subscription?.cancel();
      await _output?.close();
      _output = null;
      _writer = null;
      _subscription = null;
      _file = null;
    }
  }

  Future<void> dispose() async {
    try {
      if (_output != null) await stop();
    } finally {
      await _recorder.dispose();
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
