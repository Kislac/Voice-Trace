import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_archive/folder_library.dart';

void main() {
  test(
    'persists folders and discovers audio without changing originals',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_archive_test_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final recordings = await Directory('${directory.path}/recordings')
          .create();
      final audio = File('${recordings.path}/sample.MP3');
      await audio.writeAsString('original');
      await File('${recordings.path}/notes.txt').writeAsString('notes');
      final store = File('${directory.path}/data/folders.json');
      final library = FolderLibrary(store);

      expect(await library.loadFolders(), isEmpty);
      await library.saveFolders([recordings.path]);
      expect(await FolderLibrary(store).loadFolders(), [recordings.path]);
      expect(
        (await library.audioFiles(recordings.path, {'mp3'})).single.uri,
        audio.uri,
      );
      final added = File('${recordings.path}/new.wav');
      await added.writeAsString('new');
      expect(
        await library.audioFiles(recordings.path, {'mp3', 'wav'}),
        hasLength(2),
      );
      expect(await audio.readAsString(), 'original');
      await library.saveFolders([]);
      expect(await library.loadFolders(), isEmpty);
    },
  );
}
