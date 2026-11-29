import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

class WaveformJob {
  Process? _process;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _process?.kill();
  }

  Future<List<double>> load(String executable, String audioPath) async {
    if (_cancelled) throw StateError('Waveform cancelled');
    final process = await Process.start(executable, [
      '-nostdin',
      '-v',
      'error',
      '-i',
      audioPath,
      '-vn',
      '-ac',
      '1',
      '-ar',
      '8000',
      '-f',
      's16le',
      'pipe:1',
    ]);
    _process = process;
    if (_cancelled) process.kill();
    final errors = StringBuffer();
    final stderrDone = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .forEach((text) {
          if (errors.length < 4096) {
            errors.write(
              text.substring(0, math.min(text.length, 4096 - errors.length)),
            );
          }
        });
    final peaks = <double>[];
    var window = 200;
    var count = 0;
    var peak = 0;
    int? lowByte;
    await for (final bytes in process.stdout) {
      for (final byte in bytes) {
        if (lowByte == null) {
          lowByte = byte;
        } else {
          var sample = lowByte | (byte << 8);
          if (sample >= 32768) sample -= 65536;
          lowByte = null;
          peak = math.max(peak, sample.abs());
          count++;
          if (count == window) {
            peaks.add(peak / 32768);
            peak = 0;
            count = 0;
            if (peaks.length == 2048) {
              for (var i = 0; i < 1024; i++) {
                peaks[i] = math.max(peaks[i * 2], peaks[i * 2 + 1]);
              }
              peaks.removeRange(1024, peaks.length);
              window *= 2;
            }
          }
        }
      }
    }
    final exitCode = await process.exitCode;
    await stderrDone;
    _process = null;
    if (_cancelled) throw StateError('Waveform cancelled');
    if (exitCode != 0) throw StateError('FFmpeg: $errors');
    if (lowByte != null) throw const FormatException('Incomplete audio sample');
    if (count > 0) peaks.add(peak / 32768);
    if (peaks.isEmpty) throw const FormatException('No audio samples');
    return peaks;
  }
}
