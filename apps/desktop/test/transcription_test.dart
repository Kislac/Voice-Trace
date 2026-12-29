import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:voice_trace/archive_library.dart';
import 'package:voice_trace/live_transcription.dart';
import 'package:voice_trace/openai_transcription.dart';
import 'package:voice_trace/runtime_manager.dart';
import 'package:voice_trace/transcription.dart';
import 'package:voice_trace/transcription_settings.dart';
import 'package:voice_trace/transcript_segment.dart';
import 'package:voice_trace/whisper_models.dart';
import 'package:voice_trace/whisper_server.dart';

void main() {
  test('OpenAI verification belongs only to the saved key', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final credentials = OpenAiCredentials();
    expect(await credentials.verified, isFalse);
    await credentials.replaceKey('first-secret');
    expect(await credentials.verified, isFalse);
    await expectLater(credentials.markVerified('other-secret'), throwsStateError);
    await credentials.markVerified('first-secret');
    expect(await credentials.verified, isTrue);
    await credentials.replaceKey('second-secret');
    expect(await credentials.verified, isFalse);
    await credentials.replaceKey('');
    expect(await credentials.readKey(), isNull);
    expect(await credentials.verified, isFalse);
  });

  test('OpenAI check verifies the model without uploading audio', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final requests = <String>[];
    server.listen((request) async {
      requests.add('${request.method} ${request.uri.path}');
      expect(request.headers.value('authorization'), 'Bearer test-secret');
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"id":"gpt-transcribe"}');
      await request.response.close();
    });
    final client = OpenAiTranscription(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/v1/'),
    );
    addTearDown(client.close);
    await client.checkConnection('test-secret');
    expect(requests, ['GET /v1/models/gpt-transcribe']);
  });

  test('OpenAI file transcription streams the recording and reads usage', () async {
    final directory = await Directory.systemTemp.createTemp('openai_test_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/recording.wav');
    await file.writeAsBytes(Uint8List(48));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/v1/audio/transcriptions');
      final body = await utf8.decoder.bind(request).join();
      expect(body, contains('name="model"'));
      expect(body, contains('gpt-transcribe'));
      expect(body, contains('name="file"; filename="recording.wav"'));
      expect(body, contains('content-type: audio/wav'));
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        '{"text":"hello","languages":[{"code":"en"}],'
        '"usage":{"type":"duration","seconds":12}}',
      );
      await request.response.close();
    });
    final client = OpenAiTranscription(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/v1/'),
    );
    addTearDown(client.close);
    final result = await client.transcribe(
      audioPath: file.path,
      key: 'test-secret',
      language: 'en',
    );
    expect(result.text, 'hello');
    expect(result.detectedLanguage, 'en');
    expect(OpenAiTranscription.estimatedCost(result.billedSeconds!), 0.0009);
    expect(await file.length(), 48);
  });

  test('OpenAI errors do not include credentials or server response', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      request.response.statusCode = 401;
      request.response.write('test-secret');
      await request.response.close();
    });
    final client = OpenAiTranscription(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/v1/'),
    );
    addTearDown(client.close);
    await expectLater(
      client.checkConnection('test-secret'),
      throwsA(predicate((error) =>
          error is OpenAiRequestException &&
          !error.toString().contains('test-secret'))),
    );
  });

  test('OpenAI rejects oversized audio before any upload', () async {
    final directory = await Directory.systemTemp.createTemp('openai_large_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/recording.wav');
    final handle = await file.open(mode: FileMode.write);
    await handle.truncate(OpenAiTranscription.maxFileBytes + 1);
    await handle.close();
    final client = OpenAiTranscription();
    addTearDown(client.close);
    await expectLater(
      client.transcribe(audioPath: file.path, key: 'test-secret'),
      throwsStateError,
    );
    expect(await file.length(), OpenAiTranscription.maxFileBytes + 1);
  });

  test(
    'live window writes a temporary WAV and deletes it on failure',
    () async {
      final pcm = Uint8List.fromList([0, 64, 0, 32]);
      late String temporaryPath;
      final engine = _WindowEngine((path) async {
        temporaryPath = path;
        final bytes = await File(path).readAsBytes();
        expect(bytes.length, 44 + pcm.length);
        expect(bytes.sublist(44), pcm);
        throw StateError('preview failed');
      });
      await expectLater(
        transcribePcmWindow(
          pcm,
          engine: engine,
          modelPath: 'tiny.bin',
          language: 'hu',
        ),
        throwsStateError,
      );
      expect(await File(temporaryPath).exists(), isFalse);
    },
  );

  test(
    'live preview bounds backlog and isolates transcription failure',
    () async {
      final first = Completer<String>();
      final second = Completer<String>();
      var calls = 0;
      final previews = <LiveTranscriptPreview>[];
      final session = LiveTranscriptionSession(
        windowBytes: 4,
        transcribe: (pcm) {
          calls++;
          expect(pcm.length, 4);
          return calls == 1 ? first.future : second.future;
        },
        onUpdate: previews.add,
      );
      session.add(Uint8List(4));
      session.add(Uint8List(8));
      expect(calls, 1);
      expect(previews.last.skippedAudio, isTrue);
      expect(previews.last.backlog.inMicroseconds, lessThan(1000));
      first.complete('partial text');
      await Future<void>.delayed(Duration.zero);
      expect(calls, 2);
      second.completeError(StateError('model failed'));
      await Future<void>.delayed(Duration.zero);
      expect(previews.last.text, 'partial text');
      expect(previews.last.error, isA<StateError>());
      session.add(Uint8List(4));
      expect(calls, 2);
      session.close();
    },
  );

  test('reads segments and the likeliest language from Whisper server', () {
    final response = WhisperServerEngine.parseResponse(
      jsonEncode({
        'text': ' Szia.\n Helló.\n',
        'segments': [
          {'text': ' Szia.', 'start': 0.29, 'end': 1.4000000000000001},
        ],
        'language_probabilities': {'en': 0.1, 'hu': 0.8, 'de': 0.05},
      }),
    );
    expect(response.detectedLanguage, 'hu');
    expect(response.result.text, 'Szia.\nHelló.\n');
    expect(response.result.segments.single.startMs, 290);
    expect(response.result.segments.single.endMs, 1400);
    expect(
      () => WhisperServerEngine.parseResponse('{"error":"failed"}'),
      throwsFormatException,
    );
  });

  test('reads progress from Whisper server log lines', () {
    expect(
      WhisperServerEngine.parseProgress(
        'whisper_print_progress_callback: progress =  45%',
      ),
      0.45,
    );
    expect(WhisperServerEngine.parseProgress('whisper_model_load: done'), null);
  });

  test('uses the installed GPU runtime unless disabled or replaced', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_gpu_');
    addTearDown(() => directory.delete(recursive: true));
    Future<String> fake(String id, String name) async {
      final file = File('${directory.path}/runtimes/$id/$name');
      await file.create(recursive: true);
      return file.path;
    }

    await fake(whisperRuntimePackage.id, 'whisper-cli.exe');
    await fake(ffmpegRuntimePackage.id, 'ffmpeg.exe');
    await fake(vadModelPackage.id, vadModelPackage.executable);
    final manager = RuntimeManager(directory);
    Future<RuntimePaths> paths() => manager.ensureInstalled((_, _) {});

    expect((await paths()).vadModel, endsWith(vadModelPackage.executable));
    expect((await paths()).whisperServer, isNull);
    final gpu = File(
      await fake(whisperGpuRuntimePackage.id, 'whisper-cli.exe'),
    );
    // Unrecorded or modified files are not used.
    expect((await paths()).whisperServer, isNull);
    final empty = sha256.convert(const []).toString();
    await File('${gpu.parent.path}/verified.json').writeAsString(
      jsonEncode({
        'files': {
          'whisper-cli.exe': {'sha256': empty},
        },
      }),
    );
    await gpu.writeAsString('tampered');
    expect(await manager.verifyGpuRuntime(), isFalse);
    await gpu.writeAsString('');
    var selected = await paths();
    expect(selected.whisper, contains(whisperGpuRuntimePackage.id));
    expect(selected.whisperServer, endsWith('whisper-server.exe'));

    await TranscriptionSettingsStore(directory).save(
      const TranscriptionSettings(useGpu: false),
    );
    selected = await paths();
    expect(selected.whisper, contains(whisperRuntimePackage.id));
    expect(selected.whisperServer, isNull);

    await TranscriptionSettingsStore(directory).save(
      const TranscriptionSettings(),
    );
    final custom = await fake('custom', 'whisper-cli.exe');
    await manager.saveOverrides(RuntimeOverrides(whisper: custom));
    selected = await paths();
    expect(selected.whisper, custom);
    expect(selected.whisperServer, isNull);
    expect(selected.vadModel, isNull);
  });

  test('passes the configured thread count to the Whisper CLI', () {
    final args = WhisperCppEngine(executable: 'whisper', threads: 7)
        .argumentsFor(
          modelPath: 'model',
          wav: 'audio',
          language: 'hu',
          output: 'output',
        );
    expect(
      args,
      containsAllInOrder([
        '-m',
        'model',
        '-f',
        'audio',
        '-l',
        'hu',
        '-t',
        '7',
        '-otxt',
      ]),
    );
    expect(
      WhisperCppEngine(executable: 'whisper').argumentsFor(
        modelPath: 'model',
        wav: 'audio',
        language: 'auto',
        output: 'output',
      ),
      isNot(contains('-t')),
    );
  });

  test(
    'live preview flushes a short segment and ignores late results',
    () async {
      final pending = Completer<String>();
      final previews = <LiveTranscriptPreview>[];
      final session = LiveTranscriptionSession(
        windowBytes: 8,
        transcribe: (pcm) {
          expect(pcm.length, 4);
          return pending.future;
        },
        onUpdate: previews.add,
      );
      session.add(Uint8List(4));
      expect(previews.last.processing, isFalse);
      session.endSegment();
      expect(previews.last.processing, isTrue);
      session.close();
      final before = previews.length;
      pending.complete('late result');
      await Future<void>.delayed(Duration.zero);
      expect(previews, hasLength(before));
    },
  );
  test(
    'transcribes local sample with real managed tools and stores timestamps',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_real_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final engine = WhisperCppEngine(
        executable: Platform.environment['VOICE_TRACE_TEST_WHISPER']!,
        ffmpeg: Platform.environment['VOICE_TRACE_TEST_FFMPEG']!,
      );
      final sample = Platform.environment['VOICE_TRACE_TEST_SAMPLE']!;
      final result = await engine.transcribe(
        audioPath: sample,
        modelPath: Platform.environment['VOICE_TRACE_TEST_MODEL']!,
        language: 'en',
      );
      expect(result.text.trim(), isNotEmpty);
      expect(result.segments, isNotEmpty);
      expect(result.segments.first.startMs, greaterThanOrEqualTo(0));
      expect(result.segments.last.endMs, greaterThan(0));
      final archive = await ArchiveLibrary.open(directory);
      try {
        await archive.saveTranscript(
          audioPath: sample,
          engine: engine.id,
          model: 'tiny',
          text: result.text,
          segments: result.segments,
        );
        final saved = (await archive.loadTranscriptsFor(sample)).single;
        final segments = saved['segments'] as List<TranscriptSegment>;
        expect(segments.length, result.segments.length);
        expect(segments.first.startMs, result.segments.first.startMs);
        expect(segments.last.endMs, result.segments.last.endMs);
        expect(segments.last.text, result.segments.last.text);
      } finally {
        await archive.close();
      }
    },
    skip: [
      'VOICE_TRACE_TEST_WHISPER',
      'VOICE_TRACE_TEST_FFMPEG',
      'VOICE_TRACE_TEST_SAMPLE',
      'VOICE_TRACE_TEST_MODEL',
    ].any((name) => Platform.environment[name] == null),
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'parses millisecond segment offsets and rejects malformed timestamps',
    () {
      final segments = WhisperCppEngine.segmentsFromJson('''
      {"transcription":[
        {"offsets":{"from":0,"to":1570},"text":" First"},
        {"offsets":{"from":1570,"to":3100},"text":" Second"}
      ]}
    ''');
      expect(segments, hasLength(2));
      expect(segments[0].startMs, 0);
      expect(segments[0].endMs, 1570);
      expect(segments[1].text, ' Second');
      for (final json in [
        '{}',
        '{"transcription":[{"text":"x"}]}',
        '{"transcription":[{"text":"x","offsets":{"from":-1,"to":2}}]}',
        '{"transcription":[{"text":"x","offsets":{"from":5,"to":4}}]}',
        '{"transcription":[{"text":"x","offsets":{"from":0.5,"to":4}}]}',
      ]) {
        expect(
          () => WhisperCppEngine.segmentsFromJson(json),
          throwsFormatException,
        );
      }
      expect(
        WhisperCppEngine.segmentsFromJson('{"transcription":[]}'),
        isEmpty,
      );
    },
  );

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
          segments: const [
            TranscriptSegment(startMs: 120, endMs: 1450, text: 'second'),
          ],
        );
        final transcripts = await store.loadFor(source.path);
        expect(transcripts, hasLength(2));
        expect(transcripts.last['model'], 'base');
        expect(transcripts.last['segments'], isEmpty);
        final segments =
            transcripts.first['segments'] as List<TranscriptSegment>;
        expect(segments.single.startMs, 120);
        expect(segments.single.endMs, 1450);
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
      expect(text.text.trim(), isNotEmpty);
      expect(text.segments, isNotEmpty);
      expect(detected, 'en');
      final manual = await engine.transcribe(
        audioPath: '$runtimeRoot/samples/jfk.wav',
        modelPath: store.fileFor(model).path,
        language: 'en',
      );
      expect(manual.text.trim(), isNotEmpty);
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
      expect(text.text.trim(), isNotEmpty);
      expect(progress, isNotEmpty);
    },
    skip:
        Platform.environment['VOICE_TRACE_RUNTIME_INTEGRATION'] != '1' ||
        Platform.environment['WHISPER_TEST_ROOT'] == null,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}

class _WindowEngine implements TranscriptionEngine {
  _WindowEngine(this.onFile);

  final Future<TranscriptionResult> Function(String path) onFile;

  @override
  String get id => 'test';

  @override
  Future<TranscriptionResult> transcribe({
    required String audioPath,
    required String modelPath,
    String language = 'auto',
    void Function(String)? onDetectedLanguage,
    void Function(double)? onProgress,
    TranscriptionCancellation? cancellation,
  }) => onFile(audioPath);
}
