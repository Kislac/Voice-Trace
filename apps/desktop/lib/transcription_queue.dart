import 'archive_library.dart';
import 'transcript_segment.dart';
import 'transcription.dart';

class QueueTranscriptionResult {
  const QueueTranscriptionResult({
    required this.engine,
    required this.text,
    this.detectedLanguage,
    this.segments = const [],
    this.estimatedUsd,
  });

  final String engine;
  final String text;
  final String? detectedLanguage;
  final List<TranscriptSegment> segments;
  final double? estimatedUsd;
}

class TranscriptionQueue {
  TranscriptionQueue({
    required this.archive,
    required this.transcribe,
    required this.shouldContinue,
    required this.onChanged,
    this.concurrency = 1,
  }) : assert(concurrency > 0);

  final ArchiveLibrary archive;
  final Future<QueueTranscriptionResult> Function(TranscriptionJob job)
  transcribe;
  final bool Function() shouldContinue;
  final Future<void> Function() onChanged;
  final int concurrency;

  Future<void> run() async {
    await archive.recoverInterruptedJobs();
    await onChanged();
    var stopped = false;
    Future<void> worker() async {
      try {
        while (!stopped && shouldContinue()) {
          final job = await archive.claimNextTranscriptionJob();
          if (job == null) return;
          await onChanged();
          QueueTranscriptionResult result;
          try {
            result = await transcribe(job);
          } on TranscriptionCancelledException {
            // The caller removes cancelled jobs once all workers have stopped.
            return;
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
            estimatedUsd: result.estimatedUsd,
          );
          await onChanged();
        }
      } catch (_) {
        stopped = true;
        rethrow;
      }
    }
    await Future.wait(List.generate(concurrency, (_) => worker()));
  }
}
