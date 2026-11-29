import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trace/local_recording.dart';

void main() {
  test('recording profile names files locally and rejects unsafe paths', () {
    final profile = RecordingProfile(
      directory: 'recordings',
      namePattern: 'Meeting-[YYYY-MM-DD]_[HH-MM-SS]-[00001]',
    );
    expect(RecordingProfile.decode(profile.encode()).directory, 'recordings');
    expect(
      () => RecordingProfile.decode('{"namePattern":"x"}'),
      throwsFormatException,
    );
    expect(
      () => RecordingProfile.decode('{"directory":"a","namePattern":"../x"}'),
      throwsFormatException,
    );
    expect(
      profile.fileName(DateTime(2026, 11, 29, 14, 3, 5), 2),
      'Meeting-2026-11-29_14-03-05-00002',
    );
    expect(
      () => const RecordingProfile(
        directory: '.',
        namePattern: '../escape',
      ).fileName(DateTime.now(), 1),
      throwsFormatException,
    );
  });

  test(
    'writes recoverable WAV headers and PCM data during recording',
    () async {
      final root = await Directory.systemTemp.createTemp('voice_trace_wav_');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/recording.wav');
      final output = await file.open(mode: FileMode.write);
      try {
        final writer = WavFileWriter(output);
        writer.write(Uint8List(0));
        writer.write(Uint8List.fromList([1, 2, 3, 4]));
        final bytes = await file.readAsBytes();
        final data = ByteData.sublistView(bytes);
        expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
        expect(data.getUint32(4, Endian.little), 40);
        expect(data.getUint16(22, Endian.little), 1);
        expect(data.getUint32(24, Endian.little), 16000);
        expect(data.getUint32(40, Endian.little), 4);
        expect(bytes.sublist(44), [1, 2, 3, 4]);
        writer.write(Uint8List.fromList([5, 6]));
        expect(
          ByteData.sublistView(await file.readAsBytes())
              .getUint32(40, Endian.little),
          6,
        );
      } finally {
        await output.close();
      }
    },
  );

  test(
    'recording directory defaults locally and persists an override',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'voice_trace_recording_',
      );
      addTearDown(() => root.delete(recursive: true));
      final preference = RecordingDirectoryPreference(
        Directory('${root.path}/settings'),
        Directory('${root.path}/Voice Trace/Recordings'),
      );
      expect(
        (await preference.load()).path,
        endsWith('Voice Trace/Recordings'),
      );
      final selected = Directory('${root.path}/custom');
      await preference.save(selected);
      expect((await preference.load()).path, selected.path);
      await preference.save(null);
      expect((await preference.load()).path, preference.defaultDirectory.path);
    },
  );
}
