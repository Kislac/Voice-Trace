import 'dart:convert';
import 'dart:io';

abstract class TranscriptionEngine {
  String get id;
  Future<String> transcribe({
    required String audioPath,
    required String modelPath,
    String language = 'auto',
    void Function(String)? onDetectedLanguage,
    void Function(double)? onProgress,
  });
}

class WhisperCppEngine implements TranscriptionEngine {
  WhisperCppEngine({required this.executable, this.ffmpeg = 'ffmpeg'});

  final String executable;
  final String ffmpeg;

  @override
  String get id => 'whisper.cpp';

  static String? detectedLanguageFromLog(String line) =>
      RegExp(r'auto-detected language:\s*([a-z]{2,3})\b')
          .firstMatch(line)
          ?.group(1);

  @override
  Future<String> transcribe({
    required String audioPath,
    required String modelPath,
    String language = 'auto',
    void Function(String)? onDetectedLanguage,
    void Function(double)? onProgress,
  }) async {
    final temporary = await Directory.systemTemp.createTemp(
      'voice_trace_transcription_',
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
      final process = await Process.start(executable, [
        '-m',
        modelPath,
        '-f',
        wav,
        '-l',
        language,
        '-otxt',
        '-of',
        output,
        '-pp',
      ]);
      final errors = StringBuffer();
      final stderrDone = process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach((line) {
            final detectedLanguage = detectedLanguageFromLog(line);
            if (language == 'auto' && detectedLanguage != null) {
              onDetectedLanguage?.call(detectedLanguage);
            }
            final match = RegExp(r'progress\s*=\s*(\d{1,3})%').firstMatch(line);
            if (match != null) {
              onProgress?.call((int.parse(match.group(1)!) / 100).clamp(0, 1));
            } else {
              errors.writeln(line);
            }
          });
      final stdoutDone = process.stdout.drain<void>();
      final exitCode = await process.exitCode;
      await Future.wait([stderrDone, stdoutDone]);
      if (exitCode != 0) {
        throw StateError('Whisper failed: $errors');
      }
      return await File('$output.txt').readAsString();
    } finally {
      await temporary.delete(recursive: true);
    }
  }
}
