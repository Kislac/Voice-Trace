import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trace/archive_library.dart';
import 'package:voice_trace/runtime_manager.dart';
import 'package:voice_trace/transcription.dart';
import 'package:voice_trace/whisper_models.dart';

void main() {
  test('reads the detected Whisper language without inventing a fallback', () {
    expect(
      WhisperCppEngine.detectedLanguageFromLog(
        'whisper_full_with_state: auto-detected language: hu (p = 0.900000)',
      ),
      'hu',
    );
    expect(
      WhisperCppEngine.detectedLanguageFromLog(
        'auto-detected language: yue (p = 0.3)',
      ),
      'yue',
    );
    expect(
      WhisperCppEngine.detectedLanguageFromLog('no language information'),
      isNull,
    );
  });
  test(
    'stores separate transcript versions and preserves the source',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_transcript_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/source.mp3');
      await source.writeAsString('original');
      final library = await ArchiveLibrary.open(
        Directory('${directory.path}/Voice Trace'),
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
        expect(await library.transcriptPaths(), contains(source.path));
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
        'voice_trace_integration_',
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
      String? detected;
      final text = await engine.transcribe(
        audioPath: '$runtimeRoot/samples/jfk.wav',
        modelPath: store.fileFor(model).path,
        onDetectedLanguage: (language) => detected = language,
      );
      expect(text.trim(), isNotEmpty);
      expect(detected, 'en');
      final manual = await engine.transcribe(
        audioPath: '$runtimeRoot/samples/jfk.wav',
        modelPath: store.fileFor(model).path,
        language: 'en',
      );
      expect(manual.trim(), isNotEmpty);
    },
    skip: Platform.environment['WHISPER_TEST_ROOT'] == null,
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test(
    'installs managed runtimes and transcribes a sample',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_managed_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final paths = await RuntimeManager(directory).ensureInstalled((_, _) {});
      expect((await Process.run(paths.ffmpeg, ['-version'])).exitCode, 0);
      final store = WhisperModelStore(Directory('${directory.path}/models'));
      await store.download(whisperModels.first, (_) {});
      final progress = <double>[];
      final text =
          await WhisperCppEngine(
            executable: paths.whisper,
            ffmpeg: paths.ffmpeg,
          ).transcribe(
            audioPath:
                '${Platform.environment['WHISPER_TEST_ROOT']}/samples/jfk.wav',
            modelPath: store.fileFor(whisperModels.first).path,
            onProgress: progress.add,
          );
      expect(text.trim(), isNotEmpty);
      expect(progress, isNotEmpty);
    },
    skip:
        Platform.environment['VOICE_TRACE_RUNTIME_INTEGRATION'] != '1' ||
        Platform.environment['WHISPER_TEST_ROOT'] == null,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
