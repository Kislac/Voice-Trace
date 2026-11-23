import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trace/runtime_manager.dart';
import 'package:voice_trace/whisper_languages.dart';
import 'package:voice_trace/whisper_models.dart';

class _LocalModel extends WhisperModel {
  const _LocalModel(this.downloadUrl)
    : super('test', '3 B', 'unknown', 'a9993e364706816aba3e25717850c26c9cd0d89d');

  final Uri downloadUrl;

  @override
  Uri get url => downloadUrl;
}

void main() {
  test('persists and validates the default sepeech language', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_language_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final preference = SpeechLanguagePreference(directory);
    expect(await preference.load(), 'auto');
    await preference.save('hu');
    expect(await SpeechLanguagePreference(directory).load(), 'hu');
    await preference.save('auto');
    expect(await preference.load(), 'auto');
    await expectLater(preference.save('invalid'), throwsArgumentError);
    await File('${directory.path}/selected-speech-language.txt')
        .writeAsString('invalid');
    expect(await preference.load(), 'auto');
  });
  test('catalog declares the model-specific supported languages', () {
    expect(whisperLanguages, hasLength(100));
    expect(
      whisperLanguages.map((language) => language.code).toSet(),
      hasLength(100),
    );
    expect(whisperLanguageByCode('hu')?.label, 'Hungarian - Magyar');
    expect(whisperLanguageByCode('hu')?.matches('magyar'), isTrue);
    for (final model in whisperModels) {
      expect(model.supportsLanguage('hu'), isTrue);
      expect(model.supportsLanguage('en'), isTrue);
      expect(model.supportsLanguage('yue'), model.id == 'large-v3');
      expect(model.languages, hasLength(model.id == 'large-v3' ? 100 : 99));
    }
  });
  test('uses the platform model directory name', () {
    final appDataDirectory = Directory.systemTemp;
    final modelDirectory = WhisperModelStore.directoryForApplicationData(
      appDataDirectory,
    );
    expect(
      modelDirectory.path,
      '${appDataDirectory.path}${Platform.pathSeparator}'
      '${Platform.isWindows ? 'Models' : 'models'}',
    );
  });

  test('accepts only files matching the published model checksum', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_model_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final model = WhisperModel(
      'test',
      '3 B',
      'unknown',
      'a9993e364706816aba3e25717850c26c9cd0d89d',
    );
    final store = WhisperModelStore(directory);
    expect(await store.isValid(model), isFalse);
    await store.fileFor(model).writeAsString('abc');
    expect(await store.isValid(model), isTrue);
    await store.fileFor(model).writeAsString('corrupt');
    expect(await store.isValid(model), isFalse);
  });

  test('reuses persisted verification and rechecks changed models', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_cache_');
    addTearDown(() => directory.delete(recursive: true));
    const model = WhisperModel(
      'test', '3 B', 'unknown', 'a9993e364706816aba3e25717850c26c9cd0d89d',
    );
    final store = WhisperModelStore(directory);
    final file = store.fileFor(model);
    final marker = File('${file.path}.verified.json');
    await file.writeAsString('abc');
    expect(await store.isValid(model), isTrue);
    expect(await marker.exists(), isTrue);
    expect(await WhisperModelStore(directory).isValid(model), isTrue);

    await file.writeAsString('different content');
    expect(await WhisperModelStore(directory).isValid(model), isFalse);
    expect(await marker.exists(), isFalse);
    await file.writeAsString('abc');
    await marker.writeAsString('{invalid');
    expect(await store.isValid(model), isTrue);
    await store.delete(model);
    expect(await marker.exists(), isFalse);
  });

  test('matching verification metadata avoids reading model contents', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_cache_');
    addTearDown(() => directory.delete(recursive: true));
    const model = WhisperModel(
      'test', '3 B', 'unknown', 'a9993e364706816aba3e25717850c26c9cd0d89d',
    );
    final store = WhisperModelStore(directory);
    final file = store.fileFor(model);
    await file.writeAsString('not the expected content');
    final stat = await file.stat();
    final marker = File('${file.path}.verified.json');
    await marker.writeAsString(jsonEncode({
      'sha1': model.sha1,
      'size': stat.size,
      'modified': stat.modified.microsecondsSinceEpoch,
      'changed': stat.changed.microsecondsSinceEpoch,
    }));
    expect(await WhisperModelStore(directory).isValid(model), isTrue);
    await marker.delete();
    expect(await store.isValid(model), isFalse);
  });

  test('download records successful verification for future use', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_download_');
    addTearDown(() => directory.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response.write('abc');
      request.response.close();
    });
    final model = _LocalModel(Uri.parse('http://127.0.0.1:${server.port}/model'));
    final store = WhisperModelStore(directory);
    await store.download(model, (_) {});
    expect(await File('${store.fileFor(model).path}.verified.json').exists(), isTrue);
    expect(await WhisperModelStore(directory).isValid(model), isTrue);
  });

  test('deletes only the requested model', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_model_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final store = WhisperModelStore(directory);
    final model = whisperModels.first;
    final other = File('${directory.path}/recording.wav');
    await store.fileFor(model).writeAsString('model');
    await other.writeAsString('recording');
    await store.delete(model);
    await store.delete(model);
    expect(await store.fileFor(model).exists(), isFalse);
    expect(await other.readAsString(), 'recording');
  });

  test('preserves legacy runtime and saves independent overrides', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_runtime_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final executable = File('${directory.path}/custom.exe');
    await executable.writeAsString('custom');
    await File('${directory.path}/whisper-runtime.txt')
        .writeAsString(executable.path);
    final manager = RuntimeManager(directory);
    expect((await manager.loadOverrides()).whisper, executable.path);
    await manager.saveOverrides(RuntimeOverrides(ffmpeg: executable.path));
    final overrides = await manager.loadOverrides();
    expect(overrides.whisper, isNull);
    expect(overrides.ffmpeg, executable.path);
    expect(await executable.exists(), isTrue);
  });

  test(
    'verifies runtime archives before installation and reuses them',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_runtime_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final data = utf8.encode('test executable');
      final archive = Archive()
        ..addFile(ArchiveFile('bin/tool.exe', data.length, data));
      final bytes = ZipEncoder().encode(archive);
      server.listen((request) {
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        request.response.close();
      });
      final manager = RuntimeManager(directory);
      final port = server.port;
      RuntimePackage package(String digest) => RuntimePackage(
        id: 'test',
        url: 'http://127.0.0.1:$port/test.zip',
        sha256: digest,
        executable: 'tool.exe',
      );
      await expectLater(
        manager.install(package('invalid'), (_) {}),
        throwsFormatException,
      );
      final path = await manager.install(
        package(sha256.convert(bytes).toString()),
        (_) {},
      );
      expect(await File(path).readAsString(), 'test executable');
      await server.close(force: true);
      expect(
        await manager.install(
          package(sha256.convert(bytes).toString()),
          (_) {},
        ),
        path,
      );
    },
    skip: !Platform.isWindows,
  );
}
