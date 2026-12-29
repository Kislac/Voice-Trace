import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';

import 'transcription_settings.dart';

class RuntimePaths {
  const RuntimePaths({
    required this.whisper,
    required this.ffmpeg,
    this.whisperServer,
    this.vadModel,
    this.vadError,
  });

  final String whisper;
  final String ffmpeg;

  /// Set only when the managed GPU runtime is in use.
  final String? whisperServer;

  /// Voice activity detection model; not used with a custom Whisper executable.
  final String? vadModel;

  /// Why the VAD model could not be downloaded.
  final Object? vadError;
}

class RuntimeOverrides {
  const RuntimeOverrides({this.whisper, this.ffmpeg});

  final String? whisper;
  final String? ffmpeg;
}

class RuntimePackage {
  const RuntimePackage({
    required this.id,
    required this.url,
    required this.sha256,
    required this.executable,
    this.maxSize = 1024 * 1024 * 1024,
    this.verified = false,
  });

  /// Whether the unpacked files are recorded and checked before use.
  final bool verified;

  final String id;
  final String url;
  final String sha256;
  final String executable;

  /// Upper limit of the unpacked size.
  final int maxSize;
}

const whisperGpuRuntimePackage = RuntimePackage(
  id: 'whisper-b5454-cuda12-x64',
  url: 'https://github.com/ggml-org/whisper.cpp/releases/download/b5454/whisper-bin-win-cuda-12.4.0-x64.zip',
  sha256: 'afef0b881c500958921c3f5523b50e59ee2ec9b6f5cbd25b324c51ed308a957a',
  executable: 'whisper-cli.exe',
  maxSize: 2 * 1024 * 1024 * 1024,
  verified: true,
);

const _manifestName = 'verified.json';

Map<String, int> _metadata(FileStat stat) => {
  'size': stat.size,
  'modified': stat.modified.microsecondsSinceEpoch,
  'changed': stat.changed.microsecondsSinceEpoch,
};

Future<String> _fileSha256(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

/// Records the checksum of every file unpacked from a verified download.
Future<void> _writeManifest(String root) async {
  final files = <String, Object>{};
  await for (final entity in Directory(
    root,
  ).list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    files[entity.path.substring(root.length + 1)] = {
      'sha256': await _fileSha256(entity),
      ..._metadata(await entity.stat()),
    };
  }
  await File(
    '$root/$_manifestName',
  ).writeAsString(jsonEncode({'files': files}), flush: true);
}

/// Files are only hashed again when their metadata changed.
Future<bool> _verifyManifest(String root) async {
  final manifest = File('$root/$_manifestName');
  if (!await manifest.exists()) return false;
  final Object? data;
  try {
    data = jsonDecode(await manifest.readAsString());
  } on FormatException {
    return false;
  }
  if (data is! Map || data['files'] is! Map) return false;
  final files = data['files'] as Map;
  if (files.isEmpty) return false;
  var updated = false;
  for (final entry in files.entries) {
    final recorded = entry.value;
    if (recorded is! Map) return false;
    final file = File('$root/${entry.key}');
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) return false;
    final current = _metadata(stat);
    if (current.entries.every((e) => recorded[e.key] == e.value)) continue;
    if (await _fileSha256(file) != recorded['sha256']) return false;
    recorded.addAll(current);
    updated = true;
  }
  if (updated) await manifest.writeAsString(jsonEncode(data), flush: true);
  return true;
}

/// Silero VAD (MIT) converted for whisper.cpp; a single file, not an archive.
const vadModelPackage = RuntimePackage(
  id: 'silero-vad-v5.1.2',
  url: 'https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/ggml-silero-v5.1.2.bin',
  sha256: '29940d98d42b91fbd05ce489f3ecf7c72f0a42f027e4875919a28fb4c04ea2cf',
  executable: 'ggml-silero-v5.1.2.bin',
  maxSize: 16 * 1024 * 1024,
);

const whisperRuntimePackage = RuntimePackage(
  id: 'whisper-b5454-x64',
  url: 'https://github.com/ggml-org/whisper.cpp/releases/download/b5454/whisper-bin-x64.zip',
  sha256: '6ba69e3482d7826214f90a6a9c84ca07782aec1e1d0c6a7c30c994fd5d816ccb',
  executable: 'whisper-cli.exe',
);

const ffmpegRuntimePackage = RuntimePackage(
  id: 'ffmpeg-9.0.2-essentials',
  url: 'https://www.gyan.dev/ffmpeg/builds/packages/ffmpeg-9.0.2-essentials_build.zip',
  sha256: '60f467265b1e312373dbcd92200c2618a74850f98d3d078e94296bb3fa2047ba',
  executable: 'ffmpeg.exe',
);

class RuntimeManager {
  RuntimeManager(this.directory);

  final Directory directory;

  File get _settings => File('${directory.path}/runtime-settings.json');
  File get _legacy => File('${directory.path}/whisper-runtime.txt');

  Future<RuntimeOverrides> loadOverrides() async {
    if (await _settings.exists()) {
      final values =
          jsonDecode(await _settings.readAsString()) as Map<String, dynamic>;
      return RuntimeOverrides(
        whisper: values['whisper'] as String?,
        ffmpeg: values['ffmpeg'] as String?,
      );
    }
    if (await _legacy.exists()) {
      final path = (await _legacy.readAsString()).trim();
      if (path.isNotEmpty && await File(path).exists()) {
        return RuntimeOverrides(whisper: path);
      }
    }
    return const RuntimeOverrides();
  }

  Future<void> saveOverrides(RuntimeOverrides overrides) async {
    await directory.create(recursive: true);
    await _settings.writeAsString(
      jsonEncode({'whisper': overrides.whisper, 'ffmpeg': overrides.ffmpeg}),
      flush: true,
    );
  }

  Future<RuntimePaths> ensureInstalled(
    void Function(String, double?) onProgress,
  ) async {
    final overrides = await loadOverrides();
    final gpu = await gpuRuntime();
    final whisper =
        gpu ??
        await _resolve(overrides.whisper, whisperRuntimePackage, onProgress);
    final ffmpeg = await _resolve(
      overrides.ffmpeg,
      ffmpegRuntimePackage,
      onProgress,
    );
    String? vadModel;
    Object? vadError;
    final custom = overrides.whisper;
    // An older custom executable may not know the VAD options.
    if (gpu != null || custom == null || custom.isEmpty) {
      try {
        vadModel = await installVadModel(
          (progress) => onProgress(vadModelPackage.id, progress),
        );
      } catch (error) {
        vadError = error;
      }
    }
    return RuntimePaths(
      whisper: whisper,
      ffmpeg: ffmpeg,
      whisperServer: gpu == null
          ? null
          : '${File(gpu).parent.path}/whisper-server.exe',
      vadModel: vadModel,
      vadError: vadError,
    );
  }

  Future<String> installVadModel(void Function(double?) onProgress) async {
    final target = File(
      '${directory.path}/runtimes/${vadModelPackage.id}/'
      '${vadModelPackage.executable}',
    );
    if (await target.exists()) return target.path;
    await target.parent.create(recursive: true);
    final staging = await target.parent.createTemp('download-');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final response = await (await client.getUrl(
        Uri.parse(vadModelPackage.url),
      )).close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Download failed: HTTP ${response.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        bytes.addAll(chunk);
        if (bytes.length > vadModelPackage.maxSize) break;
        if (response.contentLength > 0) {
          onProgress(bytes.length / response.contentLength);
        }
      }
      if (sha256.convert(bytes).toString() != vadModelPackage.sha256) {
        throw const FormatException('Runtime checksum mismatch');
      }
      final part = File('${staging.path}/model.bin');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(target.path);
      return target.path;
    } finally {
      client.close(force: true);
      await staging.delete(recursive: true);
    }
  }

  /// Whether the driver of an NVIDIA GPU is present.
  static bool get hasNvidiaGpu =>
      Platform.isWindows &&
      File(
        '${Platform.environment['SystemRoot']}\\System32\\nvcuda.dll',
      ).existsSync();

  Directory get _gpuDirectory =>
      Directory('${directory.path}/runtimes/${whisperGpuRuntimePackage.id}');

  /// The GPU executable if the package is present, without checking it.
  Future<String?> installedGpuRuntime() => _findExecutable(
    _gpuDirectory,
    whisperGpuRuntimePackage.executable,
  );

  Future<bool> verifyGpuRuntime() => _verify(_gpuDirectory.path);

  Future<void> removeGpuRuntime() async {
    if (await _gpuDirectory.exists()) {
      await _gpuDirectory.delete(recursive: true);
    }
  }

  /// Whether the GPU package is installed, enabled and not replaced by a
  /// manually chosen executable.
  Future<bool> gpuSelected() async {
    final override = (await loadOverrides()).whisper;
    if (override != null && override.isNotEmpty) return false;
    if (!(await TranscriptionSettingsStore(directory).load()).useGpu) {
      return false;
    }
    return await installedGpuRuntime() != null;
  }

  /// The GPU executable to use. A package failing verification is not used.
  Future<String?> gpuRuntime() async =>
      await gpuSelected() && await verifyGpuRuntime()
      ? installedGpuRuntime()
      : null;

  Future<String?> existingFfmpeg() async {
    final override = (await loadOverrides()).ffmpeg;
    if (override != null && override.isNotEmpty) {
      if (!await File(override).exists()) {
        throw FileSystemException('Configured executable not found', override);
      }
      return override;
    }
    return _findExecutable(
      Directory('${directory.path}/runtimes/${ffmpegRuntimePackage.id}'),
      ffmpegRuntimePackage.executable,
    );
  }

  Future<String> _resolve(
    String? override,
    RuntimePackage package,
    void Function(String, double?) onProgress,
  ) async {
    if (override != null && override.isNotEmpty) {
      if (!await File(override).exists()) {
        throw FileSystemException('Configured executable not found', override);
      }
      return override;
    }
    return install(package, (progress) => onProgress(package.id, progress));
  }

  Future<String> install(
    RuntimePackage package,
    void Function(double?) onProgress,
  ) async {
    if (!Platform.isWindows ||
        (Platform.environment['PROCESSOR_ARCHITEW6432'] ??
                    Platform.environment['PROCESSOR_ARCHITECTURE'])
                ?.toUpperCase() !=
            'AMD64') {
      throw UnsupportedError('Automatic runtimes require Windows x64');
    }
    final runtimes = Directory('${directory.path}/runtimes');
    await runtimes.create(recursive: true);
    final target = Directory('${runtimes.path}/${package.id}');
    final existing = await _findExecutable(target, package.executable);
    if (existing != null &&
        (!package.verified || await _verify(target.path))) {
      return existing;
    }
    final staging = await runtimes.createTemp('${package.id}-');
    final archive = File('${staging.path}/download.zip');
    final unpacked = Directory('${staging.path}/unpacked');
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(Uri.parse(package.url)))
          .close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Download failed: HTTP ${response.statusCode}',
          uri: Uri.parse(package.url),
        );
      }
      final output = archive.openWrite();
      var received = 0;
      try {
        await for (final chunk in response) {
          output.add(chunk);
          received += chunk.length;
          onProgress(
            response.contentLength > 0
                ? received / response.contentLength
                : null,
          );
        }
      } finally {
        await output.close();
      }
      final digest = (await sha256.bind(archive.openRead()).first).toString();
      if (digest != package.sha256) {
        throw const FormatException('Runtime checksum mismatch');
      }
      onProgress(null);
      await _extract(archive.path, unpacked.path, package.maxSize);
      final executable = await _findExecutable(unpacked, package.executable);
      if (executable == null) {
        throw const FormatException('Runtime executable missing');
      }
      if (package.verified) await _record(unpacked.path);
      if (await target.exists()) await target.delete(recursive: true);
      final relative = executable.substring(unpacked.path.length);
      await unpacked.rename(target.path);
      return '${target.path}$relative';
    } finally {
      client.close(force: true);
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  // Static so that the isolate closures capture nothing but their arguments.
  static Future<bool> _verify(String root) =>
      Isolate.run(() => _verifyManifest(root));

  static Future<void> _record(String root) =>
      Isolate.run(() => _writeManifest(root));

  static Future<void> _extract(String archive, String target, int maxSize) =>
      Isolate.run(
        () => extractFileToDisk(
          archive,
          target,
          verify: true,
          maxSize: maxSize,
        ),
      );

  Future<String?> _findExecutable(Directory root, String name) async {
    if (!await root.exists()) return null;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File &&
          entity.uri.pathSegments.last.toLowerCase() == name) {
        return entity.path;
      }
    }
    return null;
  }
}
