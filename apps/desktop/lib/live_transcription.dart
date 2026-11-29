import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'local_recording.dart';
import 'transcription.dart';

Future<String> transcribePcmWindow(
  Uint8List pcm, {
  required TranscriptionEngine engine,
  required String modelPath,
  required String language,
}) async {
  final temporary = await Directory.systemTemp.createTemp('voice_trace_live_');
  try {
    final file = File('${temporary.path}${Platform.pathSeparator}preview.wav');
    final output = await file.open(mode: FileMode.write);
    try {
      final writer = WavFileWriter(output);
      writer.write(Uint8List(0));
      writer.write(pcm);
    } finally {
      await output.close();
    }
    final result = await engine.transcribe(
      audioPath: file.path,
      modelPath: modelPath,
      language: language,
    );
    return result.text;
  } finally {
    await temporary.delete(recursive: true);
  }
}

class LiveTranscriptPreview {
  const LiveTranscriptPreview({
    this.text = '',
    this.processing = false,
    this.skippedAudio = false,
    this.error,
    this.backlog = Duration.zero,
  });

  final String text;
  final bool processing;
  final bool skippedAudio;
  final Object? error;
  final Duration backlog;
}

class LiveTranscriptionSession {
  LiveTranscriptionSession({
    required this.transcribe,
    required this.onUpdate,
    this.windowBytes = 10 * 16000 * 2,
  }) : assert(windowBytes > 0);

  final Future<String> Function(Uint8List pcm) transcribe;
  final void Function(LiveTranscriptPreview preview) onUpdate;
  final int windowBytes;
  final BytesBuilder _pending = BytesBuilder(copy: false);
  Future<void>? _inFlight;
  int _processingBytes = 0;
  String _text = '';
  Object? _error;
  bool _skippedAudio = false;
  bool _closed = false;

  void add(Uint8List bytes) {
    if (_closed || _error != null || bytes.isEmpty) return;
    var offset = 0;
    while (offset < bytes.length) {
      if (_pending.length == windowBytes && _inFlight != null) {
        _skippedAudio = true;
        break;
      }
      final amount = (windowBytes - _pending.length).clamp(
        0,
        bytes.length - offset,
      );
      _pending.add(Uint8List.fromList(bytes.sublist(offset, offset + amount)));
      offset += amount;
      if (_pending.length == windowBytes && _inFlight == null) {
        _startWindow();
      }
    }
    _notify();
  }

  void endSegment() {
    if (_closed || _error != null || _pending.isEmpty) return;
    if (_inFlight == null) {
      _startWindow();
    } else {
      _skippedAudio = true;
      _pending.clear();
      _notify();
    }
  }

  void close() {
    _closed = true;
    _pending.clear();
  }

  void _startWindow() {
    final pcm = _pending.takeBytes();
    _processingBytes = pcm.length;
    _inFlight = Future.sync(() => transcribe(pcm))
        .then((text) {
          if (_closed) return;
          if (text.trim().isNotEmpty) {
            _text = _text.isEmpty ? text.trim() : '$_text ${text.trim()}';
          }
        })
        .catchError((Object error) {
          if (!_closed) _error = error;
        })
        .whenComplete(() {
          _inFlight = null;
          _processingBytes = 0;
          if (!_closed && _error == null && _pending.length == windowBytes) {
            _startWindow();
          }
          if (!_closed) _notify();
        });
    _notify();
  }

  void _notify() {
    if (_closed) return;
    onUpdate(
      LiveTranscriptPreview(
        text: _text,
        processing: _inFlight != null,
        skippedAudio: _skippedAudio,
        error: _error,
        backlog: Duration(
          milliseconds:
              (_pending.length + _processingBytes) * 1000 ~/ (16000 * 2),
        ),
      ),
    );
  }
}
