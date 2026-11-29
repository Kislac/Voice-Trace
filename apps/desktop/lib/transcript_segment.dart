class TranscriptSegment {
  const TranscriptSegment({
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  final int startMs;
  final int endMs;
  final String text;

  void validate() {
    if (startMs < 0 || endMs < startMs) {
      throw ArgumentError('Invalid transcript segment timestamps');
    }
  }
}

class TranscriptionResult {
  const TranscriptionResult({required this.text, required this.segments});

  final String text;
  final List<TranscriptSegment> segments;
}
