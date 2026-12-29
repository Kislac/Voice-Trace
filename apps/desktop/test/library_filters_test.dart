import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:voice_trace/library_filters.dart';

void main() {
  test('reads the length of complete and unfinished WAV files', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_len_');
    addTearDown(() => directory.delete(recursive: true));
    Future<String> wav(String name, int declaredDataBytes) async {
      final bytes = Uint8List(44 + 16000);
      final data = ByteData.sublistView(bytes);
      bytes.setAll(0, 'RIFF'.codeUnits);
      bytes.setAll(8, 'WAVEfmt '.codeUnits);
      data.setUint32(16, 16, Endian.little);
      data.setUint32(28, 32000, Endian.little);
      bytes.setAll(36, 'data'.codeUnits);
      data.setUint32(40, declaredDataBytes, Endian.little);
      final file = File(p.join(directory.path, name));
      await file.writeAsBytes(bytes);
      return file.path;
    }

    const half = Duration(milliseconds: 500);
    expect(wavDuration(await wav('done.wav', 16000)), half);
    expect(wavDuration(await wav('unfinished.wav', 0)), half);
    final other = File(p.join(directory.path, 'other.wav'));
    await other.writeAsString('audio');
    expect(wavDuration(other.path), isNull);
  });

  test('parses and formats lengths', () {
    expect(parseLength('90'), const Duration(seconds: 90));
    expect(parseLength('1:02:03'), const Duration(seconds: 3723));
    expect(parseLength('1:'), isNull);
    expect(parseLength('-1'), isNull);
    expect(formatLength(const Duration(seconds: 65)), '1:05');
    expect(formatLength(const Duration(seconds: 3723)), '1:02:03');
  });

  test('filters by size, length and whole added days', () {
    bool matches(LibraryFilter filter, {Duration? length}) => filter.matches(
      extension: 'WAV',
      sizeBytes: 2000,
      length: length,
      added: DateTime(2026, 5, 10, 23),
    );

    expect(matches(const LibraryFilter(minBytes: 2000)), isTrue);
    expect(matches(const LibraryFilter(maxBytes: 1999)), isFalse);
    const short = LibraryFilter(maxLength: Duration(seconds: 5));
    expect(matches(short, length: const Duration(seconds: 4)), isTrue);
    expect(matches(short, length: const Duration(seconds: 6)), isFalse);
    expect(matches(short), isFalse);
    expect(matches(LibraryFilter(addedTo: DateTime(2026, 5, 10))), isTrue);
    expect(matches(LibraryFilter(addedFrom: DateTime(2026, 5, 11))), isFalse);
  });
}
