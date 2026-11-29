import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:record/record.dart';

class RecordingProfile {
  const RecordingProfile({required this.directory, required this.namePattern});

  static const defaultPattern = 'Recording-[YYYY-MM-DD]_[HH-MM-SS]';

  final String directory;
  final String namePattern;

  String encode() =>
      jsonEncode({'directory': directory, 'namePattern': namePattern});

  static RecordingProfile decode(String value) {
    final data = jsonDecode(value);
    if (data is! Map<String, dynamic> ||
        data['directory'] is! String ||
        (data['directory'] as String).trim().isEmpty ||
        data['namePattern'] is! String) {
      throw const FormatException('Invalid recording profile.');
    }
    final profile = RecordingProfile(
      directory: data['directory'] as String,
      namePattern: data['namePattern'] as String,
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
  WavRecording(
    this.directory, {
    this.namePattern = RecordingProfile.defaultPattern,
  });

  static const sampleRate = 16000;
  static const channels = 1;

  final Directory directory;
  final String namePattern;
  final ValueNotifier<double> level = ValueNotifier<double>(0);
  final AudioRecorder _recorder = AudioRecorder();
  RandomAccessFile? _output;
  WavFileWriter? _writer;
  StreamSubscription<Uint8List>? _subscription;
  File? _file;
  Object? _streamError;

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
    await directory.create(recursive: true);
    final profile = RecordingProfile(
      directory: directory.path,
      namePattern: namePattern,
    );
    final startedAt = DateTime.now();
    var index = 1;
    File file;
    RandomAccessFile output;
    while (true) {
      final name = profile.fileName(startedAt, index);
      final suffix = index == 1 || namePattern.contains('[00001]')
          ? ''
          : '-$index';
      file = File('${directory.path}${Platform.pathSeparator}$name$suffix.wav');
      index++;
      try {
        await file.create(exclusive: true);
      } on FileSystemException {
        if (!await file.exists()) rethrow;
        continue;
      }
      output = await file.open(mode: FileMode.write);
      break;
    }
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
          final samples = ByteData.sublistView(bytes);
          var peak = 0;
          for (
            var offset = 0;
            offset + 1 < samples.lengthInBytes;
            offset += 2
          ) {
            final value = samples.getInt16(offset, Endian.little).abs();
            if (value > peak) peak = value;
          }
          level.value = peak / 32768;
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

  Future<void> pause() async {
    if (_output == null) return;
    await _recorder.pause();
    level.value = 0;
  }

  Future<void> resume() async {
    if (_output == null) return;
    await _recorder.resume();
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
      level.value = 0;
    }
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
