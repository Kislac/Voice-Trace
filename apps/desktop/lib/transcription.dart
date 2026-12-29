import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'transcript_segment.dart';

class TranscriptionCancelledException implements Exception {
  const TranscriptionCancelledException();
}

class TranscriptionCancellation {
  final _completer = Completer<void>();

  bool get isCancelled => _completer.isCompleted;
  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (!isCancelled) _completer.complete();
  }

  void throwIfCancelled() {
    if (isCancelled) throw const TranscriptionCancelledException();
  }
}

Future<Process> _startCancellable(
  String program,
  List<String> arguments,
  TranscriptionCancellation? cancellation,
) async {
  cancellation?.throwIfCancelled();
  final process = await Process.start(program, arguments);
  if (cancellation != null) {
    unawaited(cancellation.whenCancelled.then((_) => process.kill()));
  }
  return process;
}

/// Converts any supported recording to the 16 kHz mono WAV that Whisper reads.
Future<void> convertToWhisperWav(
  String ffmpeg,
  String audioPath,
  String wav,
  TranscriptionCancellation? cancellation,
) async {
  final conversion = await _startCancellable(ffmpeg, [
    '-nostdin',
    '-v',
    'error',
    '-i',
    audioPath,
    '-ar',
    '16000',
    '-ac',
    '1',
    '-c:a',
    'pcm_s16le',
    wav,
  ], cancellation);
  final error = conversion.stderr.transform(systemEncoding.decoder).join();
  final output = conversion.stdout.drain<void>();
  final exitCode = await conversion.exitCode;
  final message = await error;
  await output;
  if (exitCode != 0) {
    throw StateError('Audio conversion failed: $message');
  }
}

abstract class TranscriptionEngine {
  String get id;
  Future<TranscriptionResult> transcribe({
    required String audioPath,
    required String modelPath,
    String language = 'auto',
    void Function(String)? onDetectedLanguage,
    void Function(double)? onProgress,
    TranscriptionCancellation? cancellation,
  });
}

class WhisperCppEngine implements TranscriptionEngine {
  WhisperCppEngine({
    required this.executable,
    this.ffmpeg = 'ffmpeg',
    this.threads,
    this.vadModel,
  }) : assert(threads == null || threads > 0);

  final String executable;
  final String ffmpeg;
  final int? threads;

  /// Skips non-speech audio, where Whisper tends to invent text.
  final String? vadModel;

  List<String> argumentsFor({
    required String modelPath,
    required String wav,
    required String language,
    required String output,
  }) => [
    '-m', modelPath, '-f', wav, '-l', language,
    if (threads != null) ...['-t', '$threads'],
    if (vadModel != null) ...['--vad', '--vad-model', vadModel!],
    '-otxt', '-oj', '-of', output, '-pp',
  ];

  @override
  String get id => 'whisper.cpp';

  static String? detectedLanguageFromLog(String line) =>
      RegExp(r'auto-detected language:\s*([a-z]{2,3})\b')
          .firstMatch(line)
          ?.group(1);

  static List<TranscriptSegment> segmentsFromJson(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! Map<String, dynamic> || decoded['transcription'] is! List) {
      throw const FormatException('Missing Whisper transcription segments');
    }
    final segments = <TranscriptSegment>[];
    for (final entry in decoded['transcription'] as List) {
      if (entry is! Map<String, dynamic> ||
          entry['offsets'] is! Map<String, dynamic> ||
          entry['text'] is! String) {
        throw const FormatException('Invalid Whisper transcription segment');
      }
      final offsets = entry['offsets'] as Map<String, dynamic>;
      final start = offsets['from'];
      final end = offsets['to'];
      if (start is! int || end is! int || start < 0 || end < start) {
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
    return segments;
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
    final temporary = await Directory.systemTemp.createTemp(
      'voice_trace_transcription_',
    );
    try {
      final wav = '${temporary.path}/input.wav';
      final output = '${temporary.path}/transcript';
      await convertToWhisperWav(ffmpeg, audioPath, wav, cancellation);
      final process = await _startCancellable(executable, argumentsFor(
        modelPath: modelPath, wav: wav, language: language, output: output,
      ), cancellation);
      final errors = StringBuffer();
      final stderrDone = process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach((line) {
            final detectedLanguage = detectedLanguageFromLog(line);
            if (language == 'auto' && detectedLanguage != null) {
              onDetectedLanguage?.call(detectedLanguage);
            }
            final match = RegExp(r'progress\s*=\s*(\d{1,3})%').firstMatch(line);
            if (match != null) {
              onProgress?.call((int.parse(match.group(1)!) / 100).clamp(0, 1));
            } else {
              errors.writeln(line);
            }
          });
      final stdoutDone = process.stdout.drain<void>();
      final exitCode = await process.exitCode;
      await Future.wait([stderrDone, stdoutDone]);
      if (exitCode != 0) {
        throw StateError('Whisper failed: $errors');
      }
      final text = await File('$output.txt').readAsString();
      final segments = segmentsFromJson(
        await File('$output.json').readAsString(),
      );
      if (segments.isEmpty && text.trim().isNotEmpty) {
        throw const FormatException(
          'Whisper returned text without timestamped segments',
        );
      }
      return TranscriptionResult(text: text, segments: segments);
    } finally {
      await temporary.delete(recursive: true);
    }
  }
}
