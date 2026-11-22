import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_archive/archive_library.dart';
import 'package:voice_archive/transcription.dart';
import 'package:voice_archive/whisper_models.dart';

void main() {
  test(
    'stores separate transcript versions and preserves the source',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_archive_transcript_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/source.mp3');
      await source.writeAsString('original');
      final library = await ArchiveLibrary.open(
        Directory('${directory.path}/Voice Archive'),
      );
      try {
        final store = TranscriptStore(library);
        await store.save(
          audioPath: source.path,
          engine: 'whisper.cpp',
          model: 'base',
          text: 'first',
        );
        await store.save(
          audioPath: source.path,
          engine: 'whisper.cpp',
          model: 'small',
          text: 'second',
        );
        final transcripts = await store.loadFor(source.path);
        expect(transcripts, hasLength(2));
        expect(transcripts.last['model'], 'base');
        expect(await store.loadFor('other.mp3'), isEmpty);
        expect(await source.readAsString(), 'original');
      } finally {
        await library.close();
      }
    },
  );

  test(
    'downloads tiny and transcribes the public sample offline',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_archive_integration_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final runtimeRoot = Platform.environment['WHISPER_TEST_ROOT']!;
      final store = WhisperModelStore(directory);
      final model = whisperModels.first;
      await store.download(model, (_) {});
      expect(await store.isValid(model), isTrue);
      final engine = WhisperCppEngine(
        executable: '$runtimeRoot/build/bin/Release/whisper-cli.exe',
      );
      final text = await engine.transcribe(
        audioPath: '$runtimeRoot/samples/jfk.wav',
        modelPath: store.fileFor(model).path,
      );
      expect(text.trim(), isNotEmpty);
    },
    skip: Platform.environment['WHISPER_TEST_ROOT'] == null,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
