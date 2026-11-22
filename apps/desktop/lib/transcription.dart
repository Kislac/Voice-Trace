import 'dart:convert';
import 'dart:io';

abstract class TranscriptionEngine {
  String get id;
  Future<String> transcribe({
    required String audioPath,
    required String modelPath,
  });
}

class WhisperCppEngine implements TranscriptionEngine {
  WhisperCppEngine({required this.executable, this.ffmpeg = 'ffmpeg'});

  final String executable;
  final String ffmpeg;

  @override
  String get id => 'whisper.cpp';

  @override
  Future<String> transcribe({
    required String audioPath,
    required String modelPath,
  }) async {
    final temporary = await Directory.systemTemp.createTemp(
      'voice_archive_transcription_',
    );
    try {
      final wav = '${temporary.path}/input.wav';
      final output = '${temporary.path}/transcript';
      final conversion = await Process.run(ffmpeg, [
        '-nostdin',
        '-v',
        'error',
        '-i',
        audioPath,
        '-ar',
        '16000',
        '-ac',
        '1',
        '-c:a',
        'pcm_s16le',
        wav,
      ]);
      if (conversion.exitCode != 0) {
        throw StateError('Audio conversion failed: ${conversion.stderr}');
      }
      final result = await Process.run(
        executable,
        ['-m', modelPath, '-f', wav, '-l', 'auto', '-otxt', '-of', output],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) {
        throw StateError('Whisper failed: ${result.stderr}');
      }
      return await File('$output.txt').readAsString();
    } finally {
      await temporary.delete(recursive: true);
    }
  }
}
