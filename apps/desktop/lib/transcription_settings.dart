import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

class TranscriptionSettings {
  const TranscriptionSettings({
    this.threads,
    this.parallelFiles = 1,
    this.useGpu = true,
  });

  static const maxParallelFiles = 4;
  final int? threads;
  final int parallelFiles;

  /// Applies when the GPU runtime is installed.
  final bool useGpu;

  int threadBudget(int processors) =>
      threads ?? math.max(1, processors - 1);

  int workerCount(int processors) =>
      math.min(parallelFiles, threadBudget(processors));

  int threadsPerWorker(int processors) =>
      threadBudget(processors) ~/ workerCount(processors);
}

class TranscriptionSettingsStore {
  TranscriptionSettingsStore(this.directory);

  final Directory directory;
  File get _file => File('${directory.path}/transcription-settings.json');

  Future<TranscriptionSettings> load() async {
    if (!await _file.exists()) return const TranscriptionSettings();
    final data = jsonDecode(await _file.readAsString());
    if (data is! Map ||
        (data['threads'] != null &&
            (data['threads'] is! int || (data['threads'] as int) < 1)) ||
        data['parallelFiles'] is! int ||
        (data['parallelFiles'] as int) < 1 ||
        (data['parallelFiles'] as int) > TranscriptionSettings.maxParallelFiles ||
        (data['useGpu'] != null && data['useGpu'] is! bool)) {
      throw const FormatException('Invalid transcription settings');
    }
    return TranscriptionSettings(
      threads: data['threads'] as int?,
      parallelFiles: data['parallelFiles'] as int,
      useGpu: data['useGpu'] as bool? ?? true,
    );
  }

  Future<void> save(TranscriptionSettings settings) async {
    if ((settings.threads != null && settings.threads! < 1) ||
        settings.parallelFiles < 1 ||
        settings.parallelFiles > TranscriptionSettings.maxParallelFiles) {
      throw ArgumentError('Invalid transcription settings');
    }
    await directory.create(recursive: true);
    final temporary = File('${_file.path}.tmp');
    try {
      await temporary.writeAsString(
        jsonEncode({
          'threads': settings.threads,
          'parallelFiles': settings.parallelFiles,
          'useGpu': settings.useGpu,
        }),
        flush: true,
      );
      await temporary.rename(_file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}
