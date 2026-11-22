import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';

class RuntimePaths {
  const RuntimePaths({required this.whisper, required this.ffmpeg});

  final String whisper;
  final String ffmpeg;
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
  });

  final String id;
  final String url;
  final String sha256;
  final String executable;
}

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
    final whisper = await _resolve(
      overrides.whisper,
      whisperRuntimePackage,
      onProgress,
    );
    final ffmpeg = await _resolve(
      overrides.ffmpeg,
      ffmpegRuntimePackage,
      onProgress,
    );
    return RuntimePaths(whisper: whisper, ffmpeg: ffmpeg);
  }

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
    if (existing != null) return existing;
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
      await Isolate.run(
        () => extractFileToDisk(
          archive.path,
          unpacked.path,
          verify: true,
          maxSize: 1024 * 1024 * 1024,
        ),
      );
      final executable = await _findExecutable(unpacked, package.executable);
      if (executable == null) {
        throw const FormatException('Runtime executable missing');
      }
      if (await target.exists()) await target.delete(recursive: true);
      final relative = executable.substring(unpacked.path.length);
      await unpacked.rename(target.path);
      return '${target.path}$relative';
    } finally {
      client.close(force: true);
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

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
