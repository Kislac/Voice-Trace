import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'child_process_guard.dart';
import 'transcript_segment.dart';
import 'transcription.dart';

/// Keeps a `whisper-server` process running so that the model is loaded only
/// once for many files. Model loading dominates the run time on a GPU.
///
/// Calls must not overlap: a model change restarts the server.
class WhisperServerEngine implements TranscriptionEngine {
  WhisperServerEngine({
    required this.executable,
    required this.fallback,
    this.ffmpeg = 'ffmpeg',
    this.threads,
    this.vadModel,
    this.onFallback,
  });

  final String executable;
  final String ffmpeg;
  final int? threads;
  final String? vadModel;

  /// Used for the current file when the server cannot deliver a result.
  final Future<WhisperCppEngine> Function() fallback;
  final void Function(Object error)? onFallback;

  Process? _process;
  String? _model;
  Uri? _address;
  bool _unavailable = false;
  void Function(double)? _onProgress;

  static final _progressPattern = RegExp(r'progress\s*=\s*(\d+)%');

  /// The progress reported by a server log line, between 0 and 1.
  static double? parseProgress(String line) {
    final match = _progressPattern.firstMatch(line);
    return match == null
        ? null
        : (int.parse(match.group(1)!) / 100).clamp(0, 1).toDouble();
  }

  @override
  String get id => 'whisper.cpp';

  static ({TranscriptionResult result, String? detectedLanguage}) parseResponse(
    String body,
  ) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> ||
        decoded['text'] is! String ||
        decoded['segments'] is! List) {
      throw const FormatException('Invalid Whisper server response');
    }
    final segments = <TranscriptSegment>[];
    for (final entry in decoded['segments'] as List) {
      if (entry is! Map<String, dynamic> ||
          entry['text'] is! String ||
          entry['start'] is! num ||
          entry['end'] is! num) {
        throw const FormatException('Invalid Whisper server segment');
      }
      final start = ((entry['start'] as num) * 1000).round();
      final end = ((entry['end'] as num) * 1000).round();
      if (start < 0 || end < start) {
        throw const FormatException('Invalid Whisper segment timestamps');
      }
      segments.add(
        TranscriptSegment(
          startMs: start,
          endMs: end,
          text: entry['text'] as String,
        ),
      );
    }
    String? detected;
    final probabilities = decoded['language_probabilities'];
    if (probabilities is Map<String, dynamic> && probabilities.isNotEmpty) {
      detected = probabilities.entries
          .reduce((a, b) => (a.value as num) >= (b.value as num) ? a : b)
          .key;
    }
    return (
      result: TranscriptionResult(
        // Unlike whisper-cli, the server keeps the space before every line.
        text: (decoded['text'] as String).replaceAll(
          RegExp('^ ', multiLine: true),
          '',
        ),
        segments: segments,
      ),
      detectedLanguage: detected,
    );
  }

  @override
  Future<TranscriptionResult> transcribe({
    required String audioPath,
    required String modelPath,
    String language = 'auto',
    void Function(String)? onDetectedLanguage,
    void Function(double)? onProgress,
    TranscriptionCancellation? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    if (!_unavailable) {
      final temporary = await Directory.systemTemp.createTemp(
        'voice_trace_transcription_',
      );
      try {
        final wav = '${temporary.path}/input.wav';
        await convertToWhisperWav(ffmpeg, audioPath, wav, cancellation);
        try {
          await _ensureServer(modelPath, cancellation);
          final ({TranscriptionResult result, String? detectedLanguage})
          response;
          // Requests never overlap, so server progress belongs to this file.
          _onProgress = onProgress;
          try {
            response = await _infer(wav, language, cancellation);
          } finally {
            _onProgress = null;
          }
          final detected = response.detectedLanguage;
          if (language == 'auto' && detected != null) {
            onDetectedLanguage?.call(detected);
          }
          return response.result;
        } catch (error) {
          cancellation?.throwIfCancelled();
          await dispose();
          onFallback?.call(error);
        }
      } finally {
        await temporary.delete(recursive: true);
      }
    }
    final engine = await fallback();
    return engine.transcribe(
      audioPath: audioPath,
      modelPath: modelPath,
      language: language,
      onDetectedLanguage: onDetectedLanguage,
      onProgress: onProgress,
      cancellation: cancellation,
    );
  }

  Future<void> dispose() async {
    final process = _process;
    _process = null;
    _model = null;
    if (process == null) return;
    process.kill();
    await process.exitCode;
  }

  http.Client _client() =>
      IOClient(HttpClient()..findProxy = (_) => 'DIRECT');

  Future<void> _ensureServer(
    String modelPath,
    TranscriptionCancellation? cancellation,
  ) async {
    if (_process != null && _model == modelPath) return;
    await dispose();
    var started = false;
    try {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      cancellation?.throwIfCancelled();
      final process = await Process.start(executable, [
        '-m', modelPath,
        '--host', '127.0.0.1',
        '--port', '$port',
        '--print-progress',
        if (threads != null) ...['-t', '$threads'],
        if (vadModel != null) ...['--vad', '--vad-model', vadModel!],
      ]);
      ChildProcessGuard.bind(process.pid);
      _process = process;
      _model = modelPath;
      _address = Uri.parse('http://127.0.0.1:$port');

      final log = Queue<String>();
      for (final stream in [process.stdout, process.stderr]) {
        stream
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())
            .listen((line) {
              final progress = parseProgress(line);
              if (progress != null) {
                _onProgress?.call(progress);
                return;
              }
              log.add(line);
              if (log.length > 20) log.removeFirst();
            });
      }
      int? exitCode;
      unawaited(process.exitCode.then((code) => exitCode = code));

      // The very first GPU run may compile kernels, which takes a while.
      final deadline = DateTime.now().add(const Duration(minutes: 5));
      final client = _client();
      try {
        while (!started) {
          cancellation?.throwIfCancelled();
          if (exitCode != null) {
            throw StateError('Whisper server exited: ${log.join('\n')}');
          }
          if (DateTime.now().isAfter(deadline)) {
            throw StateError('Whisper server did not start');
          }
          try {
            final health = await client.get(_address!.resolve('/health'));
            started = health.statusCode == HttpStatus.ok;
          } on http.ClientException {
            // Not listening yet.
          }
          if (!started) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
      } finally {
        client.close();
      }
    } catch (_) {
      // A server that cannot start will not start for the next file either.
      if (!(cancellation?.isCancelled ?? false)) _unavailable = true;
      rethrow;
    }
  }

  Future<({TranscriptionResult result, String? detectedLanguage})> _infer(
    String wav,
    String language,
    TranscriptionCancellation? cancellation,
  ) async {
    final client = _client();
    var finished = false;
    if (cancellation != null) {
      unawaited(
        cancellation.whenCancelled.then((_) async {
          if (finished) return;
          client.close();
          await dispose();
        }),
      );
    }
    try {
      final request =
          http.MultipartRequest('POST', _address!.resolve('/inference'))
            ..fields.addAll({
              'language': language,
              'response_format': 'verbose_json',
              // Match the decoding defaults of whisper-cli.
              'beam_size': '5',
              'best_of': '5',
              // Otherwise segments are wrapped mid-word at 60 characters.
              'token_timestamps': 'false',
              // Costs an extra encoder pass; only needed to detect language.
              'no_language_probabilities': '${language != 'auto'}',
            })
            ..files.add(await http.MultipartFile.fromPath('file', wav));
      final response = await http.Response.fromStream(
        await client.send(request),
      );
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (response.statusCode != HttpStatus.ok) {
        throw StateError('Whisper server failed: $body');
      }
      return parseResponse(body);
    } finally {
      finished = true;
      client.close();
    }
  }
}
