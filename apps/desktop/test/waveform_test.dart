import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:voice_trace/waveform.dart';

void main() {
  final ffmpeg = Platform.environment['VOICE_TRACE_TEST_FFMPEG'];
  test('cancelled jobs do not start a process', () async {
    final job = WaveformJob()..cancel();
    await expectLater(job.load('not-used', 'not-used'), throwsStateError);
  });
  test(
    'decodes actual audio into bounded peaks without changing the source',
    () async {
      final directory = await Directory.systemTemp.createTemp('waveform_test_');
      addTearDown(() => directory.delete(recursive: true));
      final file = File(p.join(directory.path, 'input.wav'));
      const rate = 8000;
      const samples = rate * 4;
      final bytes = ByteData(44 + samples * 2);
      void ascii(int offset, String value) {
        for (var i = 0; i < value.length; i++) {
          bytes.setUint8(offset + i, value.codeUnitAt(i));
        }
      }

      ascii(0, 'RIFF');
      bytes.setUint32(4, bytes.lengthInBytes - 8, Endian.little);
      ascii(8, 'WAVE');
      ascii(12, 'fmt ');
      bytes.setUint32(16, 16, Endian.little);
      bytes.setUint16(20, 1, Endian.little);
      bytes.setUint16(22, 1, Endian.little);
      bytes.setUint32(24, rate, Endian.little);
      bytes.setUint32(28, rate * 2, Endian.little);
      bytes.setUint16(32, 2, Endian.little);
      bytes.setUint16(34, 16, Endian.little);
      ascii(36, 'data');
      bytes.setUint32(40, samples * 2, Endian.little);
      for (var i = rate * 2; i < samples; i++) {
        bytes.setInt16(
          44 + i * 2,
          (16000 * math.sin(2 * math.pi * 100 * i / rate)).round(),
          Endian.little,
        );
      }
      await file.writeAsBytes(bytes.buffer.asUint8List());
      final before = await file.readAsBytes();
      final peaks = await WaveformJob().load(ffmpeg!, file.path);
      expect(peaks.length, inInclusiveRange(150, 161));
      expect(peaks.take(70).reduce(math.max), lessThan(0.01));
      expect(peaks.skip(90).reduce(math.max), greaterThan(0.3));
      expect(await file.readAsBytes(), before);
    },
    skip: ffmpeg == null
        ? 'Set VOICE_TRACE_TEST_FFMPEG to run real FFmpeg integration'
        : false,
  );
  test(
    'longer audio keeps waveform memory bounded',
    () async {
      final directory = await Directory.systemTemp.createTemp('waveform_long_');
      addTearDown(() => directory.delete(recursive: true));
      final path = p.join(directory.path, 'long.wav');
      final result = await Process.run(ffmpeg!, [
        '-v',
        'error',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=1000:duration=65',
        path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final peaks = await WaveformJob().load(ffmpeg, path);
      expect(peaks.length, inInclusiveRange(1000, 2048));
      expect(peaks.reduce(math.max), greaterThan(0.1));
    },
    skip: ffmpeg == null
        ? 'Set VOICE_TRACE_TEST_FFMPEG to run real FFmpeg integration'
        : false,
  );
}
