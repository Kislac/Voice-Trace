import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_archive/archive_library.dart';

void main() {
  test(
    'creates the archive directory and database before saving data',
    () async {
      final temporaryDirectory = await Directory.systemTemp.createTemp(
        'voice_archive_test_',
      );
      addTearDown(() => temporaryDirectory.delete(recursive: true));
      final archiveDirectory = Directory(
        '${temporaryDirectory.path}/Voice Archive',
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
}
