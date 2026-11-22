import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_archive/whisper_models.dart';

void main() {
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
      'voice_archive_model_',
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
}
