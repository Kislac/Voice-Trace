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

class AudioFileMetadata {
  const AudioFileMetadata({
    required this.fileName,
    required this.sizeBytes,
    required this.modifiedAt,
    this.durationMs,
  });

  final String fileName;
  final int sizeBytes;
  final DateTime modifiedAt;
  final int? durationMs;

  Map<String, Object?> toJson() => {
    'file_name': fileName,
    'format': p.extension(fileName).replaceFirst('.', '').toLowerCase(),
    'size_bytes': sizeBytes,
    'duration_ms': durationMs,
    'modified_at': modifiedAt.toUtc().toIso8601String(),
  };
}

int? durationMsFromFfmpegLog(String log) {
  final match = RegExp(r'Duration:\s*(\d+):(\d{2}):(\d{2})(?:\.(\d+))?')
      .firstMatch(log);
  if (match == null) return null;
  return Duration(
    hours: int.parse(match.group(1)!),
    minutes: int.parse(match.group(2)!),
    seconds: int.parse(match.group(3)!),
    milliseconds: int.parse(
      (match.group(4) ?? '').padRight(3, '0').substring(0, 3),
    ),
  ).inMilliseconds;
}

/// Returns null if the audio file is gone; the duration needs FFmpeg.
Future<AudioFileMetadata?> readAudioFileMetadata(
  String path, {
  String? ffmpeg,
}) async {
  final stat = await FileStat.stat(path);
  if (stat.type != FileSystemEntityType.file) return null;
  int? durationMs;
  if (ffmpeg != null) {
    try {
      final result = await Process.run(ffmpeg, [
        '-nostdin',
        '-hide_banner',
        '-i',
        path,
      ]);
      durationMs = durationMsFromFfmpegLog('${result.stderr}');
    } on ProcessException {
      durationMs = null;
    }
  }
  return AudioFileMetadata(
    fileName: p.basename(path),
    sizeBytes: stat.size,
    modifiedAt: stat.modified,
    durationMs: durationMs,
  );
}

Map<String, Object?> _versionJson(ExportTranscript transcript) => {
  'engine': transcript.engine,
  'model': transcript.model,
  'created_at': transcript.createdAt,
  'selected_language': transcript.selectedLanguage,
  'detected_language': transcript.detectedLanguage,
  'text': transcript.text,
  'segments': [
    for (final segment in transcript.segments)
      {
        'start_ms': segment.startMs,
        'end_ms': segment.endMs,
        'text': segment.text,
      },
  ],
};

String _encodeJson(Map<String, Object?> value) =>
    '${const JsonEncoder.withIndent('  ').convert(value)}\n';

/// Renders all versions of one recording into a single JSON document.
String renderCombinedTranscripts(
  List<ExportTranscript> versions, {
  AudioFileMetadata? audio,
}) => _encodeJson({
  'schema_version': 1,
  'source_name': versions.first.sourceName,
  'audio': ?audio?.toJson(),
  'versions': [
    for (final version in versions)
      {'transcript_id': version.id, ..._versionJson(version)},
  ],
});

String renderTranscript(
  ExportTranscript transcript,
  TranscriptExportFormat format, {
  AudioFileMetadata? audio,
}) {
  switch (format) {
    case TranscriptExportFormat.txt:
      return transcript.text;
    case TranscriptExportFormat.json:
      return _encodeJson({
        'schema_version': 1,
        'transcript_id': transcript.id,
        'source_name': transcript.sourceName,
        'audio': ?audio?.toJson(),
        ..._versionJson(transcript),
      });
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
