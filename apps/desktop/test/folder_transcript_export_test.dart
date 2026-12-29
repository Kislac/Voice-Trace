import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:voice_trace/folder_transcript_export.dart';
import 'package:voice_trace/transcript_export.dart';
import 'package:voice_trace/transcript_segment.dart';

void main() {
  const timed = ExportTranscript(
    id: 2,
    sourceName: 'a.wav',
    engine: 'test',
    model: 'test',
    createdAt: 'date',
    text: 'latest',
    segments: [TranscriptSegment(startMs: 100, endMs: 200, text: 'hello')],
  );
  const untimed = ExportTranscript(
    id: 3,
    sourceName: 'b.wav',
    engine: 'test',
    model: 'test',
    createdAt: 'date',
    text: 'old',
    segments: [],
  );

  test(
    'selected paths preserve common hierarchy and isolate different volumes',
    () {
      if (!Platform.isWindows) return;
      final paths = [
        r'C:\audio\one\a.wav',
        r'C:\audio\two\b.wav',
        r'D:\other\c.wav',
      ];
      final mapped = selectedExportRelativeParents(paths);
      final first = mapped.values.toList();
      expect(p.basename(first[0]), 'one');
      expect(p.basename(first[1]), 'two');
      expect(p.dirname(first[0]), p.dirname(first[1]));
      expect(first[2], isNot(p.dirname(first[0])));
      expect(
        first.every(
          (path) => !p.isAbsolute(path) && !p.split(path).contains('..'),
        ),
        isTrue,
      );
      final oneVolume = selectedExportRelativeParents(paths.take(2).toList());
      expect(oneVolume.values, ['one', 'two']);
    },
  );

  test(
    'selected export refuses unsafe paths and reports load errors per file',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'selected_export_',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final destination = await Directory(p.join(temporary.path, 'dest'))
          .create();
      final results = await exportFolderTranscripts(
        destinationFolder: destination.path,
        items: [
          FolderExportItem(
            audioPath: 'failed.wav',
            transcript: null,
            loadError: StateError('database error'),
          ),
          FolderExportItem(
            audioPath: 'unsafe.wav',
            transcript: timed,
            relativeParent: p.join('..', 'escape'),
          ),
          FolderExportItem(
            audioPath: 'good.wav',
            transcript: timed,
            relativeParent: 'nested',
          ),
        ],
        format: TranscriptExportFormat.txt,
        protectedDirectories: [],
        resolveConflict: (_) async => ExportConflictAction.skip,
      );
      expect(results.map((result) => result.status), [
        FolderExportStatus.failed,
        FolderExportStatus.failed,
        FolderExportStatus.saved,
      ]);
      expect(results.first.error.toString(), contains('database error'));
      expect(results.last.transcriptId, timed.id);
      expect(
        await File(p.join(temporary.path, 'escape', 'a.wav.v2.txt')).exists(),
        isFalse,
      );
    },
  );

  test(
    'preserves hierarchy, reports skips and continues after errors',
    () async {
      final temporary = await Directory.systemTemp.createTemp('folder_export_');
      addTearDown(() => temporary.delete(recursive: true));
      final source = await Directory(p.join(temporary.path, 'source')).create();
      final destination = await Directory(p.join(temporary.path, 'dest'))
          .create();
      final items = [
        FolderExportItem(
          audioPath: p.join(source.path, 'child', 'a.wav'),
          transcript: timed,
        ),
        FolderExportItem(
          audioPath: p.join(source.path, 'b.wav'),
          transcript: untimed,
        ),
        FolderExportItem(
          audioPath: p.join(source.path, 'c.wav'),
          transcript: null,
        ),
        FolderExportItem(
          audioPath: p.join(temporary.path, 'outside.wav'),
          transcript: timed,
        ),
      ];
      final results = await exportFolderTranscripts(
        sourceFolder: source.path,
        destinationFolder: destination.path,
        items: items,
        format: TranscriptExportFormat.srt,
        protectedDirectories: [],
        resolveConflict: (_) async => ExportConflictAction.skip,
      );
      expect(results.map((item) => item.status), [
        FolderExportStatus.saved,
        FolderExportStatus.noTiming,
        FolderExportStatus.noTranscript,
        FolderExportStatus.failed,
      ]);
      expect(
        await File(p.join(destination.path, 'child', 'a.wav.v2.srt'))
            .readAsString(),
        '1\n00:00:00,100 --> 00:00:00,200\nhello\n\n',
      );
    },
  );

  test('combines versions with audio metadata into the allowed folder', () async {
    final temporary = await Directory.systemTemp.createTemp('combined_export_');
    addTearDown(() => temporary.delete(recursive: true));
    final archive = await Directory(p.join(temporary.path, 'archive')).create();
    final exports = await Directory(p.join(archive.path, 'Exports')).create();
    final audio = File(p.join(temporary.path, 'a.wav'));
    await audio.writeAsString('audio');
    const secondVersion = ExportTranscript(
      id: 8,
      sourceName: 'a.wav',
      engine: 'test',
      model: 'test',
      createdAt: 'date',
      text: 'older version',
      segments: [],
    );
    Future<List<FolderExportResult>> run(Directory destination) =>
        exportFolderTranscripts(
          destinationFolder: destination.path,
          items: [
            for (final version in [timed, secondVersion])
              FolderExportItem(
                audioPath: audio.path,
                transcript: version,
                relativeParent: '.',
              ),
          ],
          format: TranscriptExportFormat.json,
          protectedDirectories: [archive],
          allowedDirectory: exports,
          combineVersions: true,
          audioMetadata: readAudioFileMetadata,
          resolveConflict: (_) async => ExportConflictAction.skip,
        );
    final first = (await run(exports)).single;
    expect(first.error, isNull);
    expect(first.status, FolderExportStatus.saved);
    final json =
        jsonDecode(
              await File(p.join(exports.path, 'a.wav.json')).readAsString(),
            )
            as Map<String, dynamic>;
    expect(json['audio']['size_bytes'], 5);
    expect((json['versions'] as List).map((v) => v['transcript_id']), [2, 8]);
    await expectLater(run(archive), throwsA(isA<FileSystemException>()));
  });

  test('reads the duration from FFmpeg output', () {
    expect(
      durationMsFromFfmpegLog('  Duration: 01:02:03.45, bitrate: 1 kb/s'),
      3723450,
    );
    expect(durationMsFromFfmpegLog('Duration: N/A'), isNull);
  });

  test('collision choices and protected directory are enforced', () async {
    final temporary = await Directory.systemTemp.createTemp('folder_export_');
    addTearDown(() => temporary.delete(recursive: true));
    final source = await Directory(p.join(temporary.path, 'source')).create();
    final destination = await Directory(p.join(temporary.path, 'dest'))
        .create();
    final target = File(p.join(destination.path, 'a.wav.v2.txt'));
    await target.writeAsString('existing');
    final items = [
      FolderExportItem(
        audioPath: p.join(source.path, 'a.wav'),
        transcript: timed,
      ),
    ];
    Future<List<FolderExportResult>> run(ExportConflictAction action) =>
        exportFolderTranscripts(
          sourceFolder: source.path,
          destinationFolder: destination.path,
          items: items,
          format: TranscriptExportFormat.txt,
          protectedDirectories: [],
          resolveConflict: (_) async => action,
        );
    expect(
      (await run(ExportConflictAction.skip)).single.status,
      FolderExportStatus.skipped,
    );
    expect(await target.readAsString(), 'existing');
    expect(
      (await run(ExportConflictAction.rename)).single.status,
      FolderExportStatus.saved,
    );
    expect(
      await File(p.join(destination.path, 'a.wav.v2 (1).txt')).readAsString(),
      'latest',
    );
    expect(
      (await run(ExportConflictAction.overwrite)).single.status,
      FolderExportStatus.saved,
    );
    expect(await target.readAsString(), 'latest');
    await expectLater(
      exportFolderTranscripts(
        sourceFolder: source.path,
        destinationFolder: destination.path,
        items: items,
        format: TranscriptExportFormat.txt,
        protectedDirectories: [destination],
        resolveConflict: (_) async => ExportConflictAction.overwrite,
      ),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('version-specific collision leaves other versions exportable', () async {
    final temporary = await Directory.systemTemp.createTemp('multi_version_');
    addTearDown(() => temporary.delete(recursive: true));
    final source = await Directory(p.join(temporary.path, 'source')).create();
    final destination = await Directory(p.join(temporary.path, 'dest'))
        .create();
    final existing = File(p.join(destination.path, 'a.wav.v2.txt'));
    await existing.writeAsString('keep');
    const secondVersion = ExportTranscript(
      id: 8,
      sourceName: 'a.wav',
      engine: 'test',
      model: 'test',
      createdAt: 'date',
      text: 'older version',
      segments: [],
    );
    final audio = p.join(source.path, 'a.wav');
    final results = await exportFolderTranscripts(
      sourceFolder: source.path,
      destinationFolder: destination.path,
      items: [
        FolderExportItem(audioPath: audio, transcript: timed),
        FolderExportItem(audioPath: audio, transcript: secondVersion),
      ],
      format: TranscriptExportFormat.txt,
      protectedDirectories: [],
      resolveConflict: (_) async => ExportConflictAction.skip,
    );
    expect(results.map((result) => result.status), [
      FolderExportStatus.skipped,
      FolderExportStatus.saved,
    ]);
    expect(results.map((result) => result.transcriptId), [2, 8]);
    expect(await existing.readAsString(), 'keep');
    expect(
      await File(p.join(destination.path, 'a.wav.v8.txt')).readAsString(),
      'older version',
    );
  });

  test(
    'does not traverse protected descendants or non-directory entries',
    () async {
      final temporary = await Directory.systemTemp.createTemp('folder_export_');
      addTearDown(() => temporary.delete(recursive: true));
      final source = await Directory(p.join(temporary.path, 'source')).create();
      final destination = await Directory(p.join(temporary.path, 'dest'))
          .create();
      final protected = await Directory(p.join(destination.path, 'protected'))
          .create();
      await File(p.join(destination.path, 'blocked')).writeAsString('keep');
      final results = await exportFolderTranscripts(
        sourceFolder: source.path,
        destinationFolder: destination.path,
        items: [
          FolderExportItem(
            audioPath: p.join(source.path, 'protected', 'a.wav'),
            transcript: timed,
          ),
          FolderExportItem(
            audioPath: p.join(source.path, 'blocked', 'a.wav'),
            transcript: timed,
          ),
          FolderExportItem(
            audioPath: p.join(source.path, 'valid', 'a.wav'),
            transcript: timed,
          ),
        ],
        format: TranscriptExportFormat.txt,
        protectedDirectories: [protected],
        resolveConflict: (_) async => ExportConflictAction.overwrite,
      );
      expect(results.map((item) => item.status), [
        FolderExportStatus.failed,
        FolderExportStatus.failed,
        FolderExportStatus.saved,
      ]);
      expect(await protected.list().isEmpty, isTrue);
      expect(
        await File(p.join(destination.path, 'blocked')).readAsString(),
        'keep',
      );
    },
  );
}
