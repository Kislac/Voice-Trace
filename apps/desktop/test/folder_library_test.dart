import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:voice_trace/archive_library.dart';
import 'package:voice_trace/folder_library.dart';

void main() {
  test(
    'recursively scans nested folders and reports inaccessible roots',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_tree_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final root = await Directory(p.join(directory.path, 'recordings'))
          .create();
      final nested = await Directory(p.join(root.path, 'nested', 'deep'))
          .create(recursive: true);
      final first = File(p.join(root.path, 'one.wav'));
      final second = File(p.join(nested.path, 'two.MP3'));
      await first.writeAsString('original one');
      await second.writeAsString('original two');
      await File(p.join(nested.path, 'ignore.txt')).writeAsString('not audio');

      final library = FolderLibrary();
      final scan = await library.scan(root.path, {'wav', 'mp3'});
      expect(scan.files.map((file) => libraryPathKey(file.path)).toSet(), {
        libraryPathKey(first.path),
        libraryPathKey(second.path),
      });
      expect(
        scan.folders.map(libraryPathKey),
        containsAll([root.path, nested.path].map(libraryPathKey)),
      );
      expect(scan.errors, isEmpty);
      expect(await library.audioFiles(root.path, {'wav', 'mp3'}), hasLength(1));
      expect(libraryPathWithin(root.path, nested.path), isTrue);
      expect(libraryPathWithin(root.path, '${root.path}-other'), isFalse);
      expect(await first.readAsString(), 'original one');
      expect(await second.readAsString(), 'original two');

      final missing = p.join(directory.path, 'missing');
      final failed = await library.scan(missing, {'wav'});
      expect(failed.errors.keys, contains(missing));
      expect(failed.files, isEmpty);
    },
  );

  test(
    'persists folders and discovers audio without changing originals',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_test_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final recordings = await Directory('${directory.path}/recordings')
          .create();
      final audio = File('${recordings.path}/sample.MP3');
      await audio.writeAsString('original');
      await File('${recordings.path}/notes.txt').writeAsString('notes');
      final library = FolderLibrary();
      final archive = await ArchiveLibrary.open(
        Directory('${directory.path}/data/Voice Trace'),
      );
      try {
        expect(await archive.loadFolders(), isEmpty);
        await archive.saveFolders([recordings.path]);
        expect(await archive.loadFolders(), [recordings.path]);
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
        await archive.saveFolders([]);
        expect(await archive.loadFolders(), isEmpty);
      } finally {
        await archive.close();
      }
    },
  );
}
