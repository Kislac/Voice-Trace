import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:voice_trace/archive_library.dart';
import 'package:voice_trace/transcript_export.dart';
import 'package:voice_trace/transcript_segment.dart';

void main() {
  const timed = ExportTranscript(
    id: 7,
    sourceName: 'felvétel.wav',
    engine: 'whisper.cpp',
    model: 'tiny',
    createdAt: '2026-11-22T10:00:00Z',
    text: 'Teljes szöveg.',
    selectedLanguage: 'auto',
    detectedLanguage: 'hu',
    segments: [
      TranscriptSegment(startMs: 1200, endMs: 3450, text: ' Első mondat.'),
      TranscriptSegment(startMs: 3600123, endMs: 3602456, text: 'Második.'),
    ],
  );
  const legacy = ExportTranscript(
    id: 8,
    sourceName: 'legacy.wav',
    engine: 'test',
    model: 'test',
    createdAt: '2026-11-22T10:00:00Z',
    text: 'legacy text',
    segments: [],
  );

  test('renders exact text and versioned JSON without absolute paths', () {
    expect(
      renderTranscript(timed, TranscriptExportFormat.txt),
      'Teljes szöveg.',
    );
    final json = jsonDecode(
      renderTranscript(timed, TranscriptExportFormat.json),
    ) as Map<String, dynamic>;
    expect(json['schema_version'], 1);
    expect(json['transcript_id'], 7);
    expect(json['source_name'], 'felvétel.wav');
    expect(json['selected_language'], 'auto');
    expect(json['detected_language'], 'hu');
    expect(json['text'], 'Teljes szöveg.');
    expect(json['segments'], [
      {'start_ms': 1200, 'end_ms': 3450, 'text': ' Első mondat.'},
      {'start_ms': 3600123, 'end_ms': 3602456, 'text': 'Második.'},
    ]);
    final old = jsonDecode(
      renderTranscript(legacy, TranscriptExportFormat.json),
    ) as Map<String, dynamic>;
    expect(old['segments'], isEmpty);
    expect(old['detected_language'], isNull);
  });

  test('renders SRT and VTT with exact millisecond timestamps', () {
    expect(
      renderTranscript(timed, TranscriptExportFormat.srt),
      '1\n00:00:01,200 --> 00:00:03,450\nElső mondat.\n\n'
      '2\n01:00:00,123 --> 01:00:02,456\nMásodik.\n\n',
    );
    expect(
      renderTranscript(timed, TranscriptExportFormat.vtt),
      'WEBVTT\n\n00:00:01.200 --> 00:00:03.450\nElső mondat.\n\n'
      '01:00:00.123 --> 01:00:02.456\nMásodik.\n\n',
    );
  });

  test('does not fabricate missing timing or export zero duration cues', () {
    for (final format in [
      TranscriptExportFormat.srt,
      TranscriptExportFormat.vtt,
    ]) {
      expect(() => renderTranscript(legacy, format), throwsStateError);
      const invalid = ExportTranscript(
        id: 9,
        sourceName: 'a.wav',
        engine: 'e',
        model: 'm',
        createdAt: 'date',
        text: 'x',
        segments: [TranscriptSegment(startMs: 1, endMs: 1, text: 'x')],
      );
      expect(() => renderTranscript(invalid, format), throwsFormatException);
      const empty = ExportTranscript(
        id: 10,
        sourceName: 'a.wav',
        engine: 'e',
        model: 'm',
        createdAt: 'date',
        text: 'x',
        segments: [TranscriptSegment(startMs: 1, endMs: 2, text: ' \n ')],
      );
      expect(() => renderTranscript(empty, format), throwsFormatException);
    }
  });

  test('escapes VTT markup and keeps blank lines from splitting cues', () {
    const transcript = ExportTranscript(
      id: 1,
      sourceName: 'a.wav',
      engine: 'test',
      model: 'test',
      createdAt: 'date',
      text: 'a',
      segments: [
        TranscriptSegment(
          startMs: 0,
          endMs: 1,
          text: ' A < B & C --> D\n\nnext',
        ),
      ],
    );
    expect(
      renderTranscript(transcript, TranscriptExportFormat.vtt),
      'WEBVTT\n\n00:00:00.000 --> 00:00:00.001\n'
      'A &lt; B &amp; C --&gt; D\nnext\n\n',
    );
  });

  test(
    'refuses accidental overwrite and replaces only on explicit request',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_export_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = p.join(directory.path, 'result.txt');
      await writeNewTranscriptFile(path, 'first');
      await expectLater(
        writeNewTranscriptFile(path, 'second'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await File(path).readAsString(), 'first');
      await replaceTranscriptFile(path, 'második');
      expect(await File(path).readAsString(), 'második');
      expect(await directory.list().length, 1);
    },
  );

  test(
    'live and final transcripts use separate files without overwrites',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_recording_transcripts_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = Directory(p.join(directory.path, 'read_only_source'));
      await source.create();
      final audio = p.join(source.path, 'take.wav');
      await File(audio).writeAsString('audio stays intact');
      final live = await writeLiveTranscriptFile(
        directory,
        audio,
        'interim words',
      );
      final finalFile = await writeFinalTranscriptFile(
        directory,
        audio,
        7,
        'final words',
      );
      expect(await live.readAsString(), 'interim words');
      expect(await finalFile.readAsString(), 'final words');
      expect(live.parent.path, directory.path);
      expect(finalFile.parent.path, directory.path);
      expect(live.path, isNot(finalFile.path));
      expect(await File(audio).readAsString(), 'audio stays intact');
      final nextLive = await writeLiveTranscriptFile(
        directory,
        audio,
        'other words',
      );
      expect(nextLive.path, isNot(live.path));
      expect(await live.readAsString(), 'interim words');
    },
  );

  test('saved live text reopens as its own transcript version', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_live_version_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final archive = await ArchiveLibrary.open(directory);
    addTearDown(archive.close);
    final audioPath = p.join(directory.path, 'take.wav');
    await saveLiveRecordingTranscript(
      archive,
      audioPath: audioPath,
      model: 'tiny',
      language: 'hu',
      text: 'Interim words',
    );
    await archive.saveTranscript(
      audioPath: audioPath,
      engine: 'whisper.cpp',
      model: 'tiny',
      text: 'Final words',
    );
    final versions = await archive.loadTranscriptsFor(audioPath);
    expect(versions, hasLength(2));
    expect(
      versions.where((version) => version['engine'] == 'live').single['text'],
      'Interim words',
    );
    expect(
      versions
          .where((version) => version['engine'] == 'whisper.cpp')
          .single['text'],
      'Final words',
    );
    final files = await directory
        .list()
        .where((entry) => entry.path.endsWith('.txt'))
        .toList();
    expect(files, hasLength(1));
    expect(await File(files.single.path).readAsString(), 'Interim words');
    final reopened = await ArchiveLibrary.open(directory);
    addTearDown(reopened.close);
    expect(await reopened.loadTranscriptsFor(audioPath), hasLength(2));
  });

  test('existing live text file can be linked to its recording', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_import_live_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final archive = await ArchiveLibrary.open(directory);
    addTearDown(archive.close);
    final audioPath = p.join(directory.path, 'take.wav');
    final existing = await writeLiveTranscriptFile(
      directory,
      audioPath,
      'Previously saved live words',
    );
    await importLiveRecordingTranscript(
      archive,
      audioPath: audioPath,
      file: existing,
    );
    final versions = await archive.loadTranscriptsFor(audioPath);
    expect(versions.single['engine'], 'live');
    expect(versions.single['text'], 'Previously saved live words');
    expect(await existing.readAsString(), 'Previously saved live words');
  });
}
