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

class TranscriptStore {
  TranscriptStore(this.directory);

  final Directory directory;

  Future<List<Map<String, dynamic>>> loadFor(String audioPath) async {
    if (!await directory.exists()) return [];
    final transcripts = <Map<String, dynamic>>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! Directory) continue;
      try {
        final decoded = jsonDecode(
          await File('${entity.path}/transcript.json').readAsString(),
        );
        if (decoded is Map<String, dynamic> &&
            decoded['audioPath'] == audioPath &&
            decoded['text'] is String) {
          transcripts.add(decoded);
        }
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    transcripts.sort(
      (left, right) =>
          '${right['createdAt']}'.compareTo('${left['createdAt']}'),
    );
    return transcripts;
  }

  Future<File> save({
    required String audioPath,
    required String engine,
    required String model,
    required String text,
  }) async {
    await directory.create(recursive: true);
    final entry = await directory.createTemp('transcript_');
    final file = File('${entry.path}/transcript.json');
    await file.writeAsString(
      jsonEncode({
        'audioPath': audioPath,
        'engine': engine,
        'model': model,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'text': text,
      }),
      flush: true,
    );
    return file;
  }
}
