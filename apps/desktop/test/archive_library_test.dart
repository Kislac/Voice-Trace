import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trace/archive_library.dart';

void main() {
  test('uses the Voice Trace directory in the user home', () {
    final home = Platform.isWindows
        ? Platform.environment['USERPROFILE']
        : Platform.environment['HOME'];
    expect(home, isNotNull);
    expect(
      ArchiveLibrary.defaultDirectory().path,
      '$home${Platform.pathSeparator}Voice Trace',
    );
  });

  test(
    'creates the archive directory and database before saving data',
    () async {
      final temporaryDirectory = await Directory.systemTemp.createTemp(
        'voice_trace_test_',
      );
      addTearDown(() => temporaryDirectory.delete(recursive: true));
      final archiveDirectory = Directory(
        '${temporaryDirectory.path}/Voice Trace',
      );

      expect(await archiveDirectory.exists(), isFalse);
      final library = await ArchiveLibrary.open(archiveDirectory);
      final databasePath = library.databasePath;
      try {
        expect(await archiveDirectory.exists(), isTrue);
        expect(await File(databasePath).exists(), isTrue);
        await library.saveFolders([r'C:\Recordings']);
        await library.saveTranscript(
          audioPath: r'C:\Recordings\sample.wav',
          engine: 'whisper.cpp',
          model: 'tiny',
          text: 'sample transcript',
        );
        expect(await library.loadFolders(), [r'C:\Recordings']);
        expect(
          await library.loadTranscriptsFor(r'C:\Recordings\sample.wav'),
          hasLength(1),
        );
      } finally {
        await library.close();
      }

      final reopened = await ArchiveLibrary.open(archiveDirectory);
      try {
        expect(await reopened.loadFolders(), [r'C:\Recordings']);
        expect(
          await reopened.loadTranscriptsFor(r'C:\Recordings\sample.wav'),
          hasLength(1),
        );
      } finally {
        await reopened.close();
      }
    },
  );

  test('opens a new empty database in the default directory', () async {
    final home = await Directory.systemTemp.createTemp('voice_trace_home_');
    addTearDown(() => home.delete(recursive: true));
    final library = await ArchiveLibrary.openDefault(homeDirectory: home);
    try {
      expect(
        library.directory.path,
        '${home.path}${Platform.pathSeparator}Voice Trace',
      );
      expect(library.databasePath, endsWith('VoiceTrace.sqlite'));
      expect(await File(library.databasePath).exists(), isTrue);
      expect(await library.loadFolders(), isEmpty);
      expect(
        await library.loadTranscriptsFor(r'C:\Recordings\sample.wav'),
        isEmpty,
      );
    } finally {
      await library.close();
    }
  });
}
