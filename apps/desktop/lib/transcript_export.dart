import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'archive_library.dart';
import 'transcript_segment.dart';

enum TranscriptExportFormat { txt, json, srt, vtt }

class ExportTranscript {
  const ExportTranscript({
    required this.id,
    required this.sourceName,
    required this.engine,
    required this.model,
    required this.createdAt,
    required this.text,
    required this.segments,
    this.selectedLanguage,
    this.detectedLanguage,
  });

  factory ExportTranscript.fromArchive(
    String audioPath,
    Map<String, dynamic> row,
  ) => ExportTranscript(
    id: row['id'] as int,
    sourceName: p.basename(audioPath),
    engine: row['engine'] as String,
    model: row['model'] as String,
    createdAt: row['createdAt'] as String,
    text: row['text'] as String,
    segments: row['segments'] as List<TranscriptSegment>,
    selectedLanguage: row['selectedLanguage'] as String?,
    detectedLanguage: row['detectedLanguage'] as String?,
  );

  final int id;
  final String sourceName;
  final String engine;
  final String model;
  final String createdAt;
  final String text;
  final List<TranscriptSegment> segments;
  final String? selectedLanguage;
  final String? detectedLanguage;
}

bool exportRequiresTiming(TranscriptExportFormat format) =>
    format == TranscriptExportFormat.srt ||
    format == TranscriptExportFormat.vtt;

String _timestamp(int ms, String separator) {
  final duration = Duration(milliseconds: ms);
  final hours = duration.inHours.toString().padLeft(2, '0');
  final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  final millis = (ms % 1000).toString().padLeft(3, '0');
  return '$hours:$minutes:$seconds$separator$millis';
}

String renderTranscript(
  ExportTranscript transcript,
  TranscriptExportFormat format,
) {
  switch (format) {
    case TranscriptExportFormat.txt:
      return transcript.text;
    case TranscriptExportFormat.json:
      return '${const JsonEncoder.withIndent('  ').convert({
        'schema_version': 1,
        'transcript_id': transcript.id,
        'source_name': transcript.sourceName,
        'engine': transcript.engine,
        'model': transcript.model,
        'created_at': transcript.createdAt,
        'selected_language': transcript.selectedLanguage,
        'detected_language': transcript.detectedLanguage,
        'text': transcript.text,
        'segments': [
          for (final segment in transcript.segments) {'start_ms': segment.startMs, 'end_ms': segment.endMs, 'text': segment.text},
        ],
      })}\n';
    case TranscriptExportFormat.srt:
    case TranscriptExportFormat.vtt:
      if (transcript.segments.isEmpty) {
        throw StateError('Transcript has no timing');
      }
      final output = StringBuffer();
      if (format == TranscriptExportFormat.vtt) output.writeln('WEBVTT\n');
      for (var index = 0; index < transcript.segments.length; index++) {
        final segment = transcript.segments[index];
        segment.validate();
        if (segment.endMs == segment.startMs) {
          throw FormatException('Subtitle segment has zero duration');
        }
        if (format == TranscriptExportFormat.srt) output.writeln(index + 1);
        final separator = format == TranscriptExportFormat.srt ? ',' : '.';
        output.writeln(
          '${_timestamp(segment.startMs, separator)} --> ${_timestamp(segment.endMs, separator)}',
        );
        var text = segment.text
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n')
            .trim()
            .replaceAll(RegExp(r'\n[ \t]*\n+'), '\n');
        if (text.isEmpty) throw const FormatException('Empty subtitle segment');
        if (format == TranscriptExportFormat.vtt) {
          text = text
              .replaceAll('&', '&amp;')
              .replaceAll('<', '&lt;')
              .replaceAll('>', '&gt;');
        }
        output.writeln(text);
        output.writeln();
      }
      return output.toString();
  }
}

/// Creates a new file without overwriting an existing path.
Future<void> writeNewTranscriptFile(String path, String content) async {
  final file = File(path);
  await file.create(exclusive: true);
  try {
    await file.writeAsString(content, encoding: utf8, flush: true);
  } catch (_) {
    await file.delete();
    rethrow;
  }
}

Future<File> writeLiveTranscriptFile(
  Directory archiveDirectory,
  String audioPath,
  String text,
) async {
  final path = p.join(
    archiveDirectory.path,
    '${p.basename(audioPath)}.live-${DateTime.now().microsecondsSinceEpoch}.txt',
  );
  await writeNewTranscriptFile(path, text);
  return File(path);
}

Future<void> saveLiveRecordingTranscript(
  ArchiveLibrary archive, {
  required String audioPath,
  required String model,
  required String text,
  String? language,
}) async {
  await writeLiveTranscriptFile(archive.directory, audioPath, text);
  await archive.saveTranscript(
    audioPath: audioPath,
    engine: 'live',
    model: model,
    text: text,
    selectedLanguage: language,
  );
}

Future<void> importLiveRecordingTranscript(
  ArchiveLibrary archive, {
  required String audioPath,
  required File file,
}) async {
  final text = await file.readAsString(encoding: utf8);
  await archive.saveTranscript(
    audioPath: audioPath,
    engine: 'live',
    model: '',
    text: text,
  );
}

Future<File> writeFinalTranscriptFile(
  Directory archiveDirectory,
  String audioPath,
  int jobId,
  String text,
) async {
  final path = p.join(
    archiveDirectory.path,
    '${p.basename(audioPath)}.final-$jobId-${DateTime.now().microsecondsSinceEpoch}.txt',
  );
  await writeNewTranscriptFile(path, text);
  return File(path);
}

/// Replaces a file only after the new contents have been written successfully.
Future<void> replaceTranscriptFile(String path, String content) async {
  final target = File(path);
  final parent = target.parent;
  final staging = await parent.createTemp('.voice-trace-export-');
  try {
    final temporary = File(p.join(staging.path, 'export.tmp'));
    await temporary.writeAsString(content, encoding: utf8, flush: true);
    await temporary.rename(path);
  } finally {
    await staging.delete(recursive: true);
  }
}
