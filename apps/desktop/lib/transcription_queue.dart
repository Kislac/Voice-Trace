import 'archive_library.dart';
import 'transcript_segment.dart';

class QueueTranscriptionResult {
  const QueueTranscriptionResult({
    required this.engine,
    required this.text,
    this.detectedLanguage,
    this.segments = const [],
  });

  final String engine;
  final String text;
  final String? detectedLanguage;
  final List<TranscriptSegment> segments;
}

class TranscriptionQueue {
  TranscriptionQueue({
    required this.archive,
    required this.transcribe,
    required this.shouldContinue,
    required this.onChanged,
  });

  final ArchiveLibrary archive;
  final Future<QueueTranscriptionResult> Function(TranscriptionJob job)
  transcribe;
  final bool Function() shouldContinue;
  final Future<void> Function() onChanged;

  Future<void> run() async {
    await archive.recoverInterruptedJobs();
    await onChanged();
    while (shouldContinue()) {
      final jobs = await archive.loadTranscriptionJobs();
      final waiting = jobs.where(
        (job) => job.status == TranscriptionJobStatus.waiting,
      );
      if (waiting.isEmpty) return;
      final job = waiting.first;
      await archive.startTranscriptionJob(job.id);
      await onChanged();
      QueueTranscriptionResult result;
      try {
        result = await transcribe(job);
      } catch (error) {
        await archive.failTranscriptionJob(job.id, '$error');
        await onChanged();
        continue;
      }
      await archive.completeTranscriptionJob(
        id: job.id,
        engine: result.engine,
        text: result.text,
        detectedLanguage: result.detectedLanguage,
        segments: result.segments,
      );
      await onChanged();
    }
  }
}
