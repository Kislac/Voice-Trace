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
