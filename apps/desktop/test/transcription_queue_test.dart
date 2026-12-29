import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:voice_trace/archive_library.dart';
import 'package:voice_trace/transcription.dart';
import 'package:voice_trace/transcription_queue.dart';
import 'package:voice_trace/transcript_segment.dart';

void main() {
  test('removes only inactive jobs and retries failures without deleting transcripts', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_remove_job_');
    final archive = await ArchiveLibrary.open(directory);
    addTearDown(() async {
      await archive.close();
      await directory.delete(recursive: true);
    });
    final audio = File('${directory.path}/source.wav');
    await audio.writeAsString('source');
    await archive.enqueueTranscriptions(
      audioPaths: [audio.path, 'active', 'failed', 'completed'],
      model: 'tiny', language: 'auto',
    );
    final jobs = await archive.loadTranscriptionJobs();
    await archive.startTranscriptionJob(jobs[1].id);
    await archive.startTranscriptionJob(jobs[2].id);
    await archive.failTranscriptionJob(jobs[2].id, 'failure');
    await archive.startTranscriptionJob(jobs[3].id);
    await archive.completeTranscriptionJob(id: jobs[3].id, engine: 'test', text: 'result');
    await expectLater(archive.removeTranscriptionJob(jobs[1].id), throwsStateError);
    await expectLater(archive.retryTranscriptionJob(jobs[1].id), throwsStateError);
    await archive.removeTranscriptionJob(jobs[0].id);
    await archive.removeTranscriptionJob(jobs[3].id);
    await archive.retryTranscriptionJob(jobs[2].id);
    final remaining = await archive.loadTranscriptionJobs();
    expect(remaining.map((job) => job.status), [
      TranscriptionJobStatus.running, TranscriptionJobStatus.waiting,
    ]);
    expect(remaining.last.error, isNull);
    expect(await audio.readAsString(), 'source');
    expect(await archive.loadTranscriptsFor('completed'), hasLength(1));
    final reopened = await ArchiveLibrary.open(directory);
    expect((await reopened.loadTranscriptionJobs()).map((job) => job.id),
        [jobs[1].id, jobs[2].id]);
    await reopened.close();
  });

  test('clears finished jobs and keeps online cost keys apart', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_clear_');
    final archive = await ArchiveLibrary.open(directory);
    addTearDown(() async {
      await archive.close();
      await directory.delete(recursive: true);
    });
    await archive.enqueueTranscriptions(
      audioPaths: ['done', 'broken', 'pending'],
      model: 'tiny', language: 'auto',
    );
    var job = (await archive.claimNextTranscriptionJob())!;
    await archive.completeTranscriptionJob(
      id: job.id, engine: 'test', text: 'result', estimatedUsd: 1,
    );
    job = (await archive.claimNextTranscriptionJob())!;
    await archive.failTranscriptionJob(job.id, 'failure');
    await archive.removeCompletedTranscriptionJobs();
    expect(await archive.loadTranscriptionJobs(), hasLength(3));
    job = (await archive.claimNextTranscriptionJob())!;
    await archive.completeTranscriptionJob(
      id: job.id, engine: 'test', text: 'result',
    );
    await archive.removeCompletedTranscriptionJobs();
    expect(
      (await archive.loadTranscriptionJobs()).map((job) => job.audioPath),
      ['broken'],
    );
    await archive.removeFinishedTranscriptionJobs();
    expect(await archive.loadTranscriptionJobs(), isEmpty);
    await archive.addOnlineEstimate(2);
    await archive.addOnlineEstimate(3);
    expect(await archive.onlineEstimatedUsd(), 6);
    expect(await archive.loadTranscriptsFor('done'), hasLength(1));
  });

  test('cancellation stops claiming and leaves jobs for removal', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_cancel_');
    addTearDown(() => directory.delete(recursive: true));
    final archive = await ArchiveLibrary.open(directory);
    addTearDown(archive.close);
    await archive.enqueueTranscriptions(
      audioPaths: ['one', 'two'], model: 'tiny', language: 'hu',
    );
    final cancellation = TranscriptionCancellation();
    final started = Completer<void>();
    final task = TranscriptionQueue(
      archive: archive,
      shouldContinue: () => !cancellation.isCancelled,
      onChanged: () async {},
      transcribe: (job) async {
        started.complete();
        await cancellation.whenCancelled;
        throw const TranscriptionCancelledException();
      },
    ).run();
    await started.future.timeout(const Duration(seconds: 5));
    cancellation.cancel();
    await task;
    final jobs = await archive.loadTranscriptionJobs();
    expect(jobs.map((job) => job.status), [
      TranscriptionJobStatus.running, TranscriptionJobStatus.waiting,
    ]);
    await archive.removeUnfinishedTranscriptionJobs(jobs.map((job) => job.id));
    expect(await archive.loadTranscriptionJobs(), isEmpty);
  });

  test('runs at most the configured workers and pauses after active files', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_parallel_');
    addTearDown(() => directory.delete(recursive: true));
    final archive = await ArchiveLibrary.open(directory);
    addTearDown(archive.close);
    await archive.enqueueTranscriptions(
      audioPaths: ['one', 'two', 'three', 'four'], model: 'tiny', language: 'hu',
    );
    final started = Completer<void>();
    final release = Completer<void>();
    final visited = <int>[];
    var active = 0;
    var maximum = 0;
    var running = true;
    final task = TranscriptionQueue(
      archive: archive,
      concurrency: 2,
      shouldContinue: () => running,
      onChanged: () async {},
      transcribe: (job) async {
        visited.add(job.id);
        active++;
        if (active > maximum) maximum = active;
        if (active == 2) started.complete();
        await release.future;
        active--;
        return const QueueTranscriptionResult(engine: 'fake', text: 'result');
      },
    ).run();
    await started.future.timeout(const Duration(seconds: 5));
    expect(visited.toSet(), hasLength(2));
    expect(maximum, 2);
    running = false;
    release.complete();
    await task;
    final jobs = await archive.loadTranscriptionJobs();
    expect(jobs.where((job) => job.status == TranscriptionJobStatus.completed), hasLength(2));
    expect(jobs.where((job) => job.status == TranscriptionJobStatus.waiting), hasLength(2));
    await TranscriptionQueue(
      archive: archive, concurrency: 2, shouldContinue: () => true,
      onChanged: () async {},
      transcribe: (job) async {
        visited.add(job.id);
        return const QueueTranscriptionResult(engine: 'fake', text: 'resumed');
      },
    ).run();
    expect(visited, hasLength(4));
    expect(visited.toSet(), hasLength(4));
  });

  test('continues after errors and persists completed versions', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_queue_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final archive = await ArchiveLibrary.open(directory);
    try {
      await archive.saveTranscript(
        audioPath: 'one.wav',
        engine: 'old',
        model: 'old',
        text: 'old',
      );
      await archive.enqueueTranscriptions(
        audioPaths: ['one.wav', 'missing.wav', 'two.wav'],
        model: 'tiny',
        language: 'hu',
      );
      final visited = <String>[];
      await TranscriptionQueue(
        archive: archive,
        shouldContinue: () => true,
        onChanged: () async {},
        transcribe: (job) async {
          visited.add(job.audioPath);
          if (job.audioPath == 'missing.wav') {
            throw StateError('missing source');
          }
          return QueueTranscriptionResult(
            engine: 'fake',
            text: job.audioPath,
            detectedLanguage: 'hu',
            segments: const [
              TranscriptSegment(startMs: 12, endMs: 345, text: 'segment'),
            ],
          );
        },
      ).run();
      expect(visited, ['one.wav', 'missing.wav', 'two.wav']);
      final jobs = await archive.loadTranscriptionJobs();
      expect(jobs.map((job) => job.status), [
        TranscriptionJobStatus.completed,
        TranscriptionJobStatus.failed,
        TranscriptionJobStatus.completed,
      ]);
      expect(jobs[1].error, contains('missing source'));
      expect(await archive.loadTranscriptsFor('one.wav'), hasLength(2));
      expect(
        (await archive.loadTranscriptsFor('two.wav'))
            .single['detectedLanguage'],
        'hu',
      );
      final saved = (await archive.loadTranscriptsFor('two.wav')).single;
      final segments = saved['segments'] as List<TranscriptSegment>;
      expect(segments.single.startMs, 12);
      expect(segments.single.endMs, 345);
    } finally {
      await archive.close();
    }
  });

  test(
    'recovery requires explicit run and never repeats completed work',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_resume_',
      );
      addTearDown(() => directory.delete(recursive: true));
      var archive = await ArchiveLibrary.open(directory);
      await archive.enqueueTranscriptions(
        audioPaths: ['done.wav', 'interrupted.wav', 'pending.wav'],
        model: 'tiny',
        language: 'auto',
      );
      var jobs = await archive.loadTranscriptionJobs();
      await archive.startTranscriptionJob(jobs[0].id);
      await archive.completeTranscriptionJob(
        id: jobs[0].id,
        engine: 'fake',
        text: 'done',
      );
      await archive.startTranscriptionJob(jobs[1].id);
      await archive.close();
      archive = await ArchiveLibrary.open(directory);
      try {
        jobs = await archive.loadTranscriptionJobs();
        expect(jobs[1].status, TranscriptionJobStatus.running);
        final visited = <String>[];
        await TranscriptionQueue(
          archive: archive,
          shouldContinue: () => true,
          onChanged: () async {},
          transcribe: (job) async {
            visited.add(job.audioPath);
            return const QueueTranscriptionResult(engine: 'fake', text: 'new');
          },
        ).run();
        expect(visited, ['interrupted.wav', 'pending.wav']);
        expect(await archive.loadTranscriptsFor('done.wav'), hasLength(1));
        expect(
          (await archive.loadTranscriptionJobs()).every(
            (job) => job.status == TranscriptionJobStatus.completed,
          ),
          isTrue,
        );
      } finally {
        await archive.close();
      }
    },
  );

  test('transcript and completed status are committed atomically', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_atomic_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final archive = await ArchiveLibrary.open(directory);
    try {
      await archive.enqueueTranscriptions(
        audioPaths: ['one.wav'],
        model: 'tiny',
        language: 'auto',
      );
      final job = (await archive.loadTranscriptionJobs()).single;
      await archive.startTranscriptionJob(job.id);
      final db = sqlite3.open(archive.databasePath);
      db.execute(
        "CREATE TRIGGER reject_complete BEFORE UPDATE OF status ON transcription_jobs WHEN NEW.status = 'completed' BEGIN SELECT RAISE(ABORT, 'test failure'); END",
      );
      db.close();
      await expectLater(
        archive.completeTranscriptionJob(
          id: job.id,
          engine: 'fake',
          text: 'result',
        ),
        throwsA(isA<SqliteException>()),
      );
      expect(await archive.loadTranscriptsFor('one.wav'), isEmpty);
      expect(
        (await archive.loadTranscriptionJobs()).single.status,
        TranscriptionJobStatus.running,
      );
    } finally {
      await archive.close();
    }
  });

  test(
    'invalid segment rolls back job completion and its transcript',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_segment_job_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final archive = await ArchiveLibrary.open(directory);
      try {
        await archive.enqueueTranscriptions(
          audioPaths: ['one.wav'],
          model: 'tiny',
          language: 'auto',
        );
        final job = (await archive.loadTranscriptionJobs()).single;
        await archive.startTranscriptionJob(job.id);
        await expectLater(
          archive.completeTranscriptionJob(
            id: job.id,
            engine: 'fake',
            text: 'result',
            segments: const [
              TranscriptSegment(startMs: 200, endMs: 100, text: 'bad'),
            ],
          ),
          throwsArgumentError,
        );
        expect(await archive.loadTranscriptsFor('one.wav'), isEmpty);
        expect(
          (await archive.loadTranscriptionJobs()).single.status,
          TranscriptionJobStatus.running,
        );
      } finally {
        await archive.close();
      }
    },
  );

  test(
    'pause stops after the active file and leaves later files waiting',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_pause_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final archive = await ArchiveLibrary.open(directory);
      try {
        await archive.enqueueTranscriptions(
          audioPaths: ['one.wav', 'two.wav'],
          model: 'tiny',
          language: 'auto',
        );
        var continueRunning = true;
        final visited = <String>[];
        await TranscriptionQueue(
          archive: archive,
          shouldContinue: () => continueRunning,
          onChanged: () async {},
          transcribe: (job) async {
            visited.add(job.audioPath);
            continueRunning = false;
            return const QueueTranscriptionResult(
              engine: 'fake',
              text: 'result',
            );
          },
        ).run();
        expect(visited, ['one.wav']);
        final jobs = await archive.loadTranscriptionJobs();
        expect(jobs[0].status, TranscriptionJobStatus.completed);
        expect(jobs[1].status, TranscriptionJobStatus.waiting);
      } finally {
        await archive.close();
      }
    },
  );
}
