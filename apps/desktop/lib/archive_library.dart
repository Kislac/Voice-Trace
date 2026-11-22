import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

class ArchiveLibrary {
  ArchiveLibrary._(this.directory, this._database);

  static const databaseName = 'VoiceTrace.sqlite';

  final Directory directory;
  final Database _database;

  String get databasePath =>
      '${directory.path}${Platform.pathSeparator}$databaseName';

  static Directory _homeDirectory() {
    final home = Platform.isWindows
        ? Platform.environment['USERPROFILE']
        : Platform.environment['HOME'];
    if (home == null || home.isEmpty) {
      throw StateError('Could not determine the current user home directory.');
    }
    return Directory(home);
  }

  static Directory defaultDirectory({Directory? homeDirectory}) {
    final home = homeDirectory ?? _homeDirectory();
    return Directory('${home.path}${Platform.pathSeparator}Voice Trace');
  }

  static Future<ArchiveLibrary> openDefault({Directory? homeDirectory}) =>
      open(defaultDirectory(homeDirectory: homeDirectory));

  static Future<ArchiveLibrary> open(Directory directory) async {
    await directory.create(recursive: true);
    final databasePath =
        '${directory.path}${Platform.pathSeparator}$databaseName';
    final database = sqlite3.open(databasePath);
    try {
      database.execute('PRAGMA foreign_keys = ON');
      database.execute('''
        CREATE TABLE IF NOT EXISTS folders (
          path TEXT PRIMARY KEY NOT NULL
        )
      ''');
      database.execute('''
        CREATE TABLE IF NOT EXISTS transcripts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          audio_path TEXT NOT NULL,
          engine TEXT NOT NULL,
          model TEXT NOT NULL,
          created_at TEXT NOT NULL,
          text TEXT NOT NULL
        )
      ''');
      database.execute('''
        CREATE INDEX IF NOT EXISTS transcripts_audio_path_idx
        ON transcripts(audio_path, created_at)
      ''');
      database.execute('PRAGMA user_version = 1');
      return ArchiveLibrary._(directory, database);
    } catch (_) {
      database.close();
      rethrow;
    }
  }

  Future<List<String>> loadFolders() async => _database
      .select('SELECT path FROM folders ORDER BY path')
      .map((row) => row['path'] as String)
      .toList();

  Future<void> saveFolders(List<String> folders) async {
    _database.execute('BEGIN IMMEDIATE');
    try {
      _database.execute('DELETE FROM folders');
      for (final folder in folders.toSet()) {
        _database.execute('INSERT INTO folders (path) VALUES (?)', [folder]);
      }
      _database.execute('COMMIT');
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<void> saveTranscript({
    required String audioPath,
    required String engine,
    required String model,
    required String text,
  }) async {
    _database.execute(
      'INSERT INTO transcripts (audio_path, engine, model, created_at, text) VALUES (?, ?, ?, ?, ?)',
      [
        audioPath,
        engine,
        model,
        DateTime.now().toUtc().toIso8601String(),
        text,
      ],
    );
  }

  Future<List<Map<String, dynamic>>> loadTranscriptsFor(
    String audioPath,
  ) async {
    return _database
        .select(
          'SELECT audio_path AS audioPath, engine, model, created_at AS createdAt, text '
          'FROM transcripts WHERE audio_path = ? ORDER BY created_at DESC, id DESC',
          [audioPath],
        )
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Set<String>> transcriptPaths() async => _database
      .select('SELECT DISTINCT audio_path FROM transcripts')
      .map((row) => row['audio_path'] as String)
      .toSet();

  Future<void> close() async => _database.close();
}

class TranscriptStore {
  TranscriptStore(this.library);

  final ArchiveLibrary library;

  Future<void> save({
    required String audioPath,
    required String engine,
    required String model,
    required String text,
  }) => library.saveTranscript(
    audioPath: audioPath,
    engine: engine,
    model: model,
    text: text,
  );

  Future<List<Map<String, dynamic>>> loadFor(String audioPath) =>
      library.loadTranscriptsFor(audioPath);
}
