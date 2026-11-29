import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:voice_trace/audio_player_dialog.dart';

void main() {
  final ffmpeg = Platform.environment['VOICE_TRACE_TEST_FFMPEG'];
  final library = Platform.environment['LIBMPV_LIBRARY_PATH'];
  test(
    'native player autoplays, seeks and pauses a local recording',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'voice_trace_player_',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final path = p.join(temporary.path, 'sample.wav');
      await File(p.join(temporary.path, 'sample.hu.vtt'))
          .writeAsString('not a valid subtitle');
      final generated = await Process.run(ffmpeg!, [
        '-v',
        'error',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=5',
        path,
      ]);
      expect(generated.exitCode, 0, reason: '${generated.stderr}');
      final player = MediaKitPlayback();
      addTearDown(player.dispose);
      final errors = <String>[];
      final errorSubscription = player.errors.listen(errors.add);
      addTearDown(errorSubscription.cancel);
      final duration = player.duration
          .firstWhere((value) => value > Duration.zero)
          .timeout(const Duration(seconds: 15));
      final playing = player.playing
          .firstWhere((value) => value)
          .timeout(const Duration(seconds: 15));
      await player.open(path, play: true);
      expect(await duration, const Duration(seconds: 5));
      await playing;
      final volume = player.volume
          .firstWhere((value) => (value - 40).abs() < 0.1)
          .timeout(const Duration(seconds: 15));
      await player.setVolume(40);
      expect(await volume, closeTo(40, 0.1));
      await player.seek(const Duration(seconds: 3));
      final sought = await player.position
          .firstWhere((value) => value >= const Duration(seconds: 3))
          .timeout(const Duration(seconds: 15));
      expect(sought, greaterThanOrEqualTo(const Duration(seconds: 3)));
      final paused = player.playing
          .firstWhere((value) => !value)
          .timeout(const Duration(seconds: 15));
      await player.toggle();
      await paused;
      expect(errors, isEmpty);
    },
    skip: ffmpeg == null || library == null
        ? 'Set VOICE_TRACE_TEST_FFMPEG and LIBMPV_LIBRARY_PATH for native playback'
        : false,
  );
}
