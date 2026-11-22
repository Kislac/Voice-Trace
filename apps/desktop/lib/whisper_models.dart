import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import 'whisper_languages.dart';

class WhisperModel {
  const WhisperModel(
    this.id,
    this.size,
    this.memory,
    this.sha1, {
    this.sizeBytes = 0,
    this.supportsCantonese = false,
  });

  final String id;
  final String size;
  final String memory;
  final String sha1;
  final int sizeBytes;
  final bool supportsCantonese;

  List<WhisperLanguage> get languages => whisperLanguages
      .where((language) => language.code != 'yue' || supportsCantonese)
      .toList(growable: false);

  bool supportsLanguage(String code) =>
      languages.any((language) => language.code == code);

  String get filename => 'ggml-$id.bin';
  Uri get url => Uri.parse(
    'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$filename',
  );
}

const whisperModels = [
  WhisperModel(
    'tiny',
    '75 MiB',
    '~273 MB',
    'bd577a113a864445d4c299885e0cb97d4ba92b5f',
    sizeBytes: 75 * 1024 * 1024,
  ),
  WhisperModel(
    'base',
    '142 MiB',
    '~388 MB',
    '465707469ff3a37a2b9b8d8f89f2f99de7299dac',
    sizeBytes: 142 * 1024 * 1024,
  ),
  WhisperModel(
    'small',
    '466 MiB',
    '~852 MB',
    '55356645c2b361a969dfd0ef2c5a50d530afd8d5',
    sizeBytes: 466 * 1024 * 1024,
  ),
  WhisperModel(
    'medium',
    '1.5 GiB',
    '~2.1 GB',
    'fd9727b6e1217c2f614f9b698455c4ffd82463b4',
    sizeBytes: 1610612736,
  ),
  WhisperModel(
    'large-v3',
    '2.9 GiB',
    '~3.9 GB',
    'ad82bf6a9043ceed055076d0fd39f5f186ff8062',
    sizeBytes: 3113851289,
    supportsCantonese: true,
  ),
];

class SpeechLanguagePreference {
  SpeechLanguagePreference(this.directory);

  final Directory directory;

  File get _file => File('${directory.path}/selected-speech-language.txt');

  Future<String> load() async {
    if (!await _file.exists()) return 'auto';
    final value = (await _file.readAsString()).trim();
    return value == 'auto' || whisperLanguageByCode(value) != null
        ? value
        : 'auto';
  }

  Future<void> save(String language) async {
    if (language != 'auto' && whisperLanguageByCode(language) == null) {
      throw ArgumentError.value(language, 'language');
    }
    await directory.create(recursive: true);
    await _file.writeAsString(language, flush: true);
  }
}

class WhisperModelStore {
  WhisperModelStore(this.directory);

  static Directory directoryForApplicationData(Directory directory) =>
      Directory(
        '${directory.path}${Platform.pathSeparator}'
        '${Platform.isWindows ? 'Models' : 'models'}',
      );

  final Directory directory;

  File fileFor(WhisperModel model) =>
      File('${directory.path}/${model.filename}');

  Future<bool> isValid(WhisperModel model) async {
    final file = fileFor(model);
    if (!await file.exists()) return false;
    return await _fileSha1(file.path) == model.sha1;
  }

  static Future<String> _fileSha1(String path) =>
      Isolate.run(() async => (await sha1.bind(File(path).openRead()).first).toString());

  Future<void> delete(WhisperModel model) async {
    final file = fileFor(model);
    if (await file.exists()) await file.delete();
  }

  Future<void> download(
    WhisperModel model,
    void Function(double?) onProgress,
  ) async {
    await directory.create(recursive: true);
    final target = fileFor(model);
    final partial = File('${target.path}.part');
    final client = HttpClient();
    try {
      final request = await client.getUrl(model.url);
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Download failed: HTTP ${response.statusCode}',
          uri: model.url,
        );
      }
      final output = await partial.open(mode: FileMode.write);
      var received = 0;
      try {
        await for (final chunk in response) {
          await output.writeFrom(chunk);
          received += chunk.length;
          onProgress(
            response.contentLength > 0
                ? received / response.contentLength
                : null,
          );
        }
        await output.flush();
      } finally {
        await output.close();
      }
      final digest = await _fileSha1(partial.path);
      if (digest != model.sha1) {
        throw const FormatException('Model checksum mismatch');
      }
      if (await target.exists()) await target.delete();
      await partial.rename(target.path);
    } finally {
      client.close(force: true);
      if (await partial.exists()) await partial.delete();
    }
  }
}
