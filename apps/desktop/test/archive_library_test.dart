import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:voice_trace/archive_library.dart';
import 'package:voice_trace/transcript_segment.dart';

void main() {
  test('indexes large folders in batches and reports progress', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_big_');
    addTearDown(() => directory.delete(recursive: true));
    final paths = [
      for (var i = 0; i < 250; i++) '${directory.path}/$i.wav',
    ];
    for (final path in paths) {
      File(path).writeAsStringSync(path);
    }
    final library = await ArchiveLibrary.open(directory);
    try {
      final progress = <(int, int)>[];
      await library.indexAudio(
        paths,
        onProgress: (done, total) => progress.add((done, total)),
      );
      expect(progress, [(200, 250), (250, 250)]);
      progress.clear();
      await library.indexAudio(
        paths,
        onProgress: (done, total) => progress.add((done, total)),
      );
      expect(progress, isEmpty);
    } finally {
      await library.close();
    }
  });

  test('online estimates survive job removal and reopening', () async {
    final directory = await Directory.systemTemp.createTemp('online_cost_');
    addTearDown(() => directory.delete(recursive: true));
    final library = await ArchiveLibrary.open(directory);
    await library.enqueueTranscriptions(
      audioPaths: ['recording.wav'],
      model: 'gpt-transcribe',
      language: 'auto',
    );
    final job = (await library.loadTranscriptionJobs()).single;
    await library.startTranscriptionJob(job.id);
    await library.completeTranscriptionJob(
      id: job.id,
      engine: 'openai',
      text: 'recording',
      estimatedUsd: 0.0045,
    );
    await library.removeTranscriptionJob(job.id);
    await library.close();
    final reopened = await ArchiveLibrary.open(directory);
    try {
      expect(await reopened.onlineEstimatedUsd(), 0.0045);
      expect((await reopened.loadTranscriptsFor('recording.wav')).single['text'],
          'recording');
    } finally {
      await reopened.close();
    }
  });

  test('persists user settings alongside existing archive data', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_settings_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final library = await ArchiveLibrary.open(directory);
    try {
      expect(await library.loadSetting('theme'), isNull);
      await library.saveFolders(['recordings']);
      await library.saveSetting('theme', 'dark');
      await library.saveSetting('selected_model', 'tiny');
      await library.saveSetting('speech_language', 'hu');
      await library.saveSetting('theme', 'light');
    } finally {
      await library.close();
    }

    final reopened = await ArchiveLibrary.open(directory);
    try {
      expect(await reopened.loadSetting('theme'), 'light');
      expect(await reopened.loadSetting('selected_model'), 'tiny');
      expect(await reopened.loadSetting('speech_language'), 'hu');
      expect(await reopened.loadFolders(), ['recordings']);
    } finally {
      await reopened.close();
    }
  });

  test('segment insertion failure rolls back the transcript', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_segment_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final library = await ArchiveLibrary.open(directory);
    try {
      await expectLater(
        library.saveTranscript(
          audioPath: 'audio.wav',
          engine: 'test',
          model: 'test',
          text: 'result',
          segments: const [
            TranscriptSegment(startMs: 100, endMs: 50, text: 'invalid'),
          ],
        ),
        throwsArgumentError,
      );
      expect(await library.loadTranscriptsFor('audio.wav'), isEmpty);
    } finally {
      await library.close();
    }
  });

  test(
    'searches full text across files and versions with literal terms',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_transcript_search_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final library = await ArchiveLibrary.open(directory);
      try {
        await library.saveTranscript(
          audioPath: 'first.wav',
          engine: 'test',
          model: 'old',
          text: 'Earlier needle here',
        );
        await library.saveTranscript(
          audioPath: 'first.wav',
          engine: 'test',
          model: 'new',
          text: 'A new NEEDLE and 100% done',
        );
        await library.saveTranscript(
          audioPath: 'second.wav',
          engine: 'test',
          model: 'test',
          text: 'Another needle with an_under_score and ÁRNYÉK',
        );
        expect(await library.searchTranscripts('  NeEdLe  '), hasLength(3));
        expect(
          (await library.searchTranscripts('100%')).single['model'],
          'new',
        );
        expect(
          (await library.searchTranscripts('an_under')).single['audioPath'],
          'second.wav',
        );
        expect(await library.searchTranscripts(' '), isEmpty);
        expect(await library.searchTranscripts('absent'), isEmpty);
        expect(
          (await library.searchTranscripts('árnyék')).single['audioPath'],
          'second.wav',
        );
      } finally {
        await library.close();
      }
    },
  );

  test(
    'persists individual files independently from folders and transcripts',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_files_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final library = await ArchiveLibrary.open(directory);
      await library.saveFolders([r'C:\Recordings']);
      await library.addIndividualFiles([
        r'C:\Recordings\one.wav',
        r'C:\Other\two.wav',
      ]);
      await library.addIndividualFiles([r'C:\Other\two.wav']);
      await library.saveTranscript(
        audioPath: r'C:\Other\two.wav',
        engine: 'test',
        model: 'test',
        text: 'preserved',
      );
      await library.close();

      final reopened = await ArchiveLibrary.open(directory);
      try {
        expect(await reopened.loadIndividualFiles(), [
          r'C:\Other\two.wav',
          r'C:\Recordings\one.wav',
        ]);
        await reopened.saveFolders([]);
        expect(await reopened.loadIndividualFiles(), hasLength(2));
        await reopened.removeIndividualFile(r'C:\Other\two.wav');
        expect(await reopened.loadIndividualFiles(), [
          r'C:\Recordings\one.wav',
        ]);
        expect(
          (await reopened.loadTranscriptsFor(r'C:\Other\two.wav'))
              .single['text'],
          'preserved',
        );
      } finally {
        await reopened.close();
      }
    },
  );

  test('migrates existing transcripts and stores language metadata', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_migration_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final database = sqlite3.open(
      '${directory.path}/${ArchiveLibrary.databaseName}',
    );
    database.execute(
      'CREATE TABLE transcripts (id INTEGER PRIMARY KEY AUTOINCREMENT, audio_path TEXT NOT NULL, engine TEXT NOT NULL, model TEXT NOT NULL, created_at TEXT NOT NULL, text TEXT NOT NULL)',
    );
    database.execute(
      "INSERT INTO transcripts (audio_path, engine, model, created_at, text) VALUES ('old.wav', 'whisper.cpp', 'tiny', '2026-01-01', 'old text')",
    );
    database.execute('PRAGMA user_version = 1');
    database.close();
    final library = await ArchiveLibrary.open(directory);
    try {
      final old = (await library.loadTranscriptsFor('old.wav')).single;
      expect(old['text'], 'old text');
      expect(old['selectedLanguage'], isNull);
      expect(old['detectedLanguage'], isNull);
      expect(old['segments'], isEmpty);
      await library.saveTranscript(
        audioPath: 'new.wav',
        engine: 'whisper.cpp',
        model: 'tiny',
        text: 'new text',
        selectedLanguage: 'auto',
        detectedLanguage: 'hu',
      );
      final saved = (await library.loadTranscriptsFor('new.wav')).single;
      expect(saved['selectedLanguage'], 'auto');
      expect(saved['detectedLanguage'], 'hu');
    } finally {
      await library.close();
    }
  });
  test('identical audio shares transcripts until they are deleted', () async {
    final directory = await Directory.systemTemp.createTemp('voice_trace_hash_');
    addTearDown(() => directory.delete(recursive: true));
    Future<String> write(String name, String content) async {
      final file = File('${directory.path}/$name');
      await file.writeAsString(content);
      return file.path;
    }

    final original = await write('original.wav', 'same audio');
    final copy = await write('copy.wav', 'same audio');
    final other = await write('other.wav', 'other audio');
    final library = await ArchiveLibrary.open(
      Directory('${directory.path}/archive'),
    );
    addTearDown(library.close);
    await library.saveTranscript(
      audioPath: original,
      engine: 'test',
      model: 'one',
      text: 'words',
    );

    expect(await library.uniqueByContent([original, copy, other]), [
      original,
      other,
    ]);
    final shared = (await library.loadTranscriptsFor(copy)).single;
    expect(shared['audioPath'], copy);
    expect(await library.transcriptPaths(), {original, copy});

    // A moved file keeps its transcripts.
    final moved = '${directory.path}/moved.wav';
    await File(original).rename(moved);
    expect(await library.loadTranscriptsFor(moved), hasLength(1));
    expect(await library.loadTranscriptsFor(other), isEmpty);

    await library.deleteTranscripts([shared['id'] as int]);
    expect(await library.loadTranscriptsFor(copy), isEmpty);
    expect(await library.transcriptPaths(), isEmpty);
  });

  test('a new result replaces the same model for identical audio only', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_replace_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final original = File('${directory.path}/original.wav');
    await original.writeAsString('same audio');
    final copy = await original.copy('${directory.path}/copy.wav');
    final library = await ArchiveLibrary.open(
      Directory('${directory.path}/archive'),
    );
    addTearDown(library.close);
    Future<void> save(
      String path,
      String engine,
      String model,
      String text, {
      bool replace = false,
    }) => library.saveTranscript(
      audioPath: path,
      engine: engine,
      model: model,
      text: text,
      replacePrevious: replace,
    );
    Future<Set<Object?>> texts() async => {
      for (final version in await library.loadTranscriptsFor(original.path))
        version['text'],
    };

    await save(copy.path, 'whisper.cpp', 'tiny', 'old');
    await save(original.path, 'manual', 'tiny', 'corrected');
    await save(original.path, 'whisper.cpp', 'base', 'other model');
    await save(original.path, 'whisper.cpp', 'tiny', '  ', replace: true);
    expect(await texts(), containsAll(['old', '  ']));

    await library.enqueueTranscriptions(
      audioPaths: [original.path],
      model: 'tiny',
      language: 'auto',
    );
    final job = (await library.claimNextTranscriptionJob())!;
    await library.completeTranscriptionJob(
      id: job.id,
      engine: 'whisper.cpp',
      text: 'new',
    );
    expect(await texts(), {'new', 'corrected', 'other model'});

    await library.enqueueTranscriptions(
      audioPaths: [original.path],
      model: 'tiny',
      language: 'auto',
      replacePrevious: false,
    );
    final kept = (await library.claimNextTranscriptionJob())!;
    await library.completeTranscriptionJob(
      id: kept.id,
      engine: 'whisper.cpp',
      text: 'extra',
    );
    expect(await texts(), {'new', 'extra', 'corrected', 'other model'});

    // Different audio at the same path does not erase the earlier result.
    await original.writeAsString('a different recording');
    await save(original.path, 'whisper.cpp', 'tiny', 'changed', replace: true);
    expect(await library.loadTranscriptsFor(copy.path), hasLength(4));
  });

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
