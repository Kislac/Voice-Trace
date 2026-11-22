import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:voice_trace/archive_library.dart';

void main() {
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

  test('migrates the old archive and retains a database backup', () async {
    final home = await Directory.systemTemp.createTemp('voice_trace_home_');
    addTearDown(() => home.delete(recursive: true));
    final oldDirectory = await Directory('${home.path}/Voice Archive').create();
    final model = File('${oldDirectory.path}/model.bin');
    await model.writeAsString('model data');
    final oldDatabase = sqlite3.open('${oldDirectory.path}/catalog.sqlite');
    oldDatabase.execute(
      'CREATE TABLE folders (path TEXT PRIMARY KEY NOT NULL)',
    );
    oldDatabase.execute('INSERT INTO folders VALUES (?)', [r'C:\Recordings']);
    oldDatabase.execute('''
      CREATE TABLE transcripts (
        id INTEGER PRIMARY KEY AUTOINCREMENT, audio_path TEXT NOT NULL,
        engine TEXT NOT NULL, model TEXT NOT NULL, created_at TEXT NOT NULL,
        text TEXT NOT NULL
      )
    ''');
    oldDatabase.execute(
      'INSERT INTO transcripts (audio_path, engine, model, created_at, text) '
      'VALUES (?, ?, ?, ?, ?)',
      [r'C:\Recordings\sample.wav', 'whisper.cpp', 'tiny', '2026', 'hello'],
    );
    oldDatabase.close();

    final library = await ArchiveLibrary.openDefault(homeDirectory: home);
    try {
      expect(library.databasePath, endsWith('VoiceTrace.sqlite'));
      expect(await library.loadFolders(), [r'C:\Recordings']);
      expect(
        (await library.loadTranscriptsFor(r'C:\Recordings\sample.wav'))
            .single['text'],
        'hello',
      );
      expect(
        await File('${library.directory.path}/model.bin').readAsString(),
        'model data',
      );
      expect(
        await File('${library.directory.path}/catalog.sqlite.pre-voice-trace')
            .exists(),
        isTrue,
      );
      expect(await oldDirectory.exists(), isFalse);
    } finally {
      await library.close();
    }

    final reopened = await ArchiveLibrary.openDefault(homeDirectory: home);
    try {
      expect(await reopened.loadFolders(), [r'C:\Recordings']);
    } finally {
      await reopened.close();
    }
  });

  test('reports conflicting archive directories without overwriting', () async {
    final home = await Directory.systemTemp.createTemp('voice_trace_conflict_');
    addTearDown(() => home.delete(recursive: true));
    final oldDirectory = await Directory('${home.path}/Voice Archive').create();
    final newDirectory = await Directory('${home.path}/Voice Trace').create();
    await File('${oldDirectory.path}/old').writeAsString('old');
    await File('${newDirectory.path}/new').writeAsString('new');
    await expectLater(
      ArchiveLibrary.openDefault(homeDirectory: home),
      throwsStateError,
    );
    expect(await File('${oldDirectory.path}/old').readAsString(), 'old');
    expect(await File('${newDirectory.path}/new').readAsString(), 'new');
  });

  test('reports conflicting database files without overwriting', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_db_');
    addTearDown(() => directory.delete(recursive: true));
    final oldFile = File('${directory.path}/catalog.sqlite');
    final newFile = File('${directory.path}/VoiceTrace.sqlite');
    await oldFile.writeAsString('old');
    await newFile.writeAsString('new');
    await expectLater(ArchiveLibrary.open(directory), throwsStateError);
    expect(await oldFile.readAsString(), 'old');
    expect(await newFile.readAsString(), 'new');
  });

  test('moves support data and refuses to overwrite a conflict', () async {
    final root = await Directory.systemTemp.createTemp('voice_trace_support_');
    addTearDown(() => root.delete(recursive: true));
    final oldDirectory = await Directory('${root.path}/voice_archive').create();
    final newDirectory = await Directory('${root.path}/Voice Trace').create();
    await File('${oldDirectory.path}/whisper-runtime.txt')
        .writeAsString('runtime');
    await ArchiveLibrary.migrateSupportDirectory(
      newDirectory,
      legacyNames: ['voice_archive'],
    );
    expect(
      await File('${newDirectory.path}/whisper-runtime.txt').readAsString(),
      'runtime',
    );
    expect(await oldDirectory.exists(), isFalse);

    await oldDirectory.create();
    await File('${oldDirectory.path}/other').writeAsString('old');
    await expectLater(
      ArchiveLibrary.migrateSupportDirectory(
        newDirectory,
        legacyNames: ['voice_archive'],
      ),
      throwsStateError,
    );
    expect(await File('${oldDirectory.path}/other').readAsString(), 'old');
    expect(
      await File('${newDirectory.path}/whisper-runtime.txt').readAsString(),
      'runtime',
    );
  });
}
