import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:path/path.dart' as p;

class OpenAiCredentials {
  OpenAiCredentials({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _keyName = 'openai_api_key';
  static const _verifiedName = 'openai_api_key_verified';
  final FlutterSecureStorage _storage;

  Future<String?> readKey() => _storage.read(key: _keyName);

  Future<bool> get verified async {
    final key = await readKey();
    return key != null &&
        key.isNotEmpty &&
        await _storage.read(key: _verifiedName) ==
            sha256.convert(utf8.encode(key)).toString();
  }

  Future<void> replaceKey(String key) async {
    await invalidate();
    if (key.trim().isEmpty) {
      await _storage.delete(key: _keyName);
    } else {
      await _storage.write(key: _keyName, value: key.trim());
    }
  }

  Future<void> invalidate() => _storage.delete(key: _verifiedName);

  Future<void> markVerified(String key) async {
    if (await readKey() != key || key.isEmpty) {
      throw StateError('OpenAI API key changed during verification.');
    }
    await _storage.write(
      key: _verifiedName,
      value: sha256.convert(utf8.encode(key)).toString(),
    );
  }
}

class OpenAiTranscription {
  OpenAiTranscription({http.Client? client, Uri? endpoint})
    : _client = client ?? http.Client(),
      _endpoint = endpoint ?? Uri.https('api.openai.com', '/v1/');

  static const model = 'gpt-transcribe';
  static const maxFileBytes = 25 * 1000 * 1000;
  static const estimatedUsdPerMinute = 0.0045;

  final http.Client _client;
  final Uri _endpoint;

  void close() => _client.close();

  Future<void> checkConnection(String key) async {
    final response = await _client.get(
      _endpoint.resolve('models/$model'),
      headers: {'Authorization': 'Bearer $key'},
    );
    if (response.statusCode != 200) {
      throw OpenAiRequestException(response.statusCode);
    }
    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic> || data['id'] != model) {
      throw const FormatException('Unexpected OpenAI model response.');
    }
  }

  Future<OpenAiTranscript> transcribe({
    required String audioPath,
    required String key,
    String language = 'auto',
  }) async {
    final file = File(audioPath);
    final size = await file.length();
    if (size == 0 || size > maxFileBytes) {
      throw StateError('Audio file must be between 1 byte and 25 MB.');
    }
    final extension = p.extension(audioPath).toLowerCase();
    if (!const {
      '.flac',
      '.mp3',
      '.mp4',
      '.mpeg',
      '.mpga',
      '.m4a',
      '.ogg',
      '.wav',
      '.webm',
    }.contains(extension)) {
      throw StateError('Unsupported OpenAI audio format.');
    }
    final request = http.MultipartRequest(
      'POST',
      _endpoint.resolve('audio/transcriptions'),
    );
    request.headers['Authorization'] = 'Bearer $key';
    request.fields['model'] = model;
    if (language != 'auto') request.fields['languages[]'] = language;
    final contentType = switch (extension) {
      '.wav' => MediaType('audio', 'wav'),
      '.mp3' || '.mpeg' || '.mpga' => MediaType('audio', 'mpeg'),
      '.m4a' || '.mp4' => MediaType('audio', 'mp4'),
      '.flac' => MediaType('audio', 'flac'),
      '.ogg' => MediaType('audio', 'ogg'),
      '.webm' => MediaType('audio', 'webm'),
      _ => MediaType('application', 'octet-stream'),
    };
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        audioPath,
        contentType: contentType,
      ),
    );
    final response = await http.Response.fromStream(
      await _client.send(request),
    );
    if (response.statusCode != 200) {
      throw OpenAiRequestException(response.statusCode);
    }
    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic> || data['text'] is! String) {
      throw const FormatException('Unexpected OpenAI transcription response.');
    }
    final languages = data['languages'];
    final detected =
        languages is List &&
            languages.isNotEmpty &&
            languages.first is Map<String, dynamic>
        ? (languages.first as Map<String, dynamic>)['code'] as String?
        : null;
    final usage = data['usage'];
    final seconds =
        usage is Map<String, dynamic> &&
            usage['type'] == 'duration' &&
            usage['seconds'] is num
        ? (usage['seconds'] as num).toDouble()
        : null;
    return OpenAiTranscript(
      text: data['text'] as String,
      detectedLanguage: detected,
      billedSeconds: seconds,
    );
  }

  static double estimatedCost(double seconds) =>
      seconds / 60 * estimatedUsdPerMinute;
}

class OpenAiTranscript {
  const OpenAiTranscript({
    required this.text,
    this.detectedLanguage,
    this.billedSeconds,
  });

  final String text;
  final String? detectedLanguage;
  final double? billedSeconds;
}

class OpenAiRequestException implements Exception {
  const OpenAiRequestException(this.statusCode);

  final int statusCode;

  @override
  String toString() => 'OpenAI request failed (HTTP $statusCode).';
}
