import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trace/transcription_settings.dart';

void main() {
  test('automatic and explicit settings budget workers without oversubscription', () {
    const automatic = TranscriptionSettings();
    expect(automatic.threadBudget(1), 1);
    expect(automatic.threadBudget(16), 15);
    expect(automatic.workerCount(16), 1);
    const parallel = TranscriptionSettings(threads: 7, parallelFiles: 3);
    expect(parallel.workerCount(16), 3);
    expect(parallel.threadsPerWorker(16), 2);
    const constrained = TranscriptionSettings(threads: 2, parallelFiles: 4);
    expect(constrained.workerCount(16), 2);
    expect(constrained.threadsPerWorker(16), 1);
  });

  test('persists settings and reports malformed settings', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_settings_');
    addTearDown(() => directory.delete(recursive: true));
    final store = TranscriptionSettingsStore(directory);
    expect((await store.load()).threads, isNull);
    await store.save(const TranscriptionSettings(threads: 6, parallelFiles: 3));
    final settings = await TranscriptionSettingsStore(directory).load();
    expect(settings.threads, 6);
    expect(settings.parallelFiles, 3);
    await store.save(const TranscriptionSettings(parallelFiles: 2));
    expect((await store.load()).threads, isNull);
    expect((await store.load()).parallelFiles, 2);
    await expectLater(
      store.save(const TranscriptionSettings(threads: 0)),
      throwsArgumentError,
    );
    await File('${directory.path}/transcription-settings.json').writeAsString('{"parallelFiles":99}');
    await expectLater(store.load(), throwsFormatException);
  });
}
