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
      final version =
          database.select('PRAGMA user_version').first.values.first as int;
      if (version > 3) {
        throw StateError('Unsupported archive database version: $version');
      }
      database.execute('PRAGMA foreign_keys = ON');
      database.execute('''
        CREATE TABLE IF NOT EXISTS folders (
          path TEXT PRIMARY KEY NOT NULL
        )
      ''');
      database.execute('''
        CREATE TABLE IF NOT EXISTS settings (
          key TEXT PRIMARY KEY NOT NULL,
          value TEXT NOT NULL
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
      final columns = database
          .select('PRAGMA table_info(transcripts)')
          .map((row) => row['name'] as String)
          .toSet();
      database.execute('BEGIN IMMEDIATE');
      try {
        if (!columns.contains('selected_language')) {
          database.execute(
            'ALTER TABLE transcripts ADD COLUMN selected_language TEXT',
          );
        }
        if (!columns.contains('detected_language')) {
          database.execute(
            'ALTER TABLE transcripts ADD COLUMN detected_language TEXT',
          );
        }
        database.execute('PRAGMA user_version = 3');
        database.execute('COMMIT');
      } catch (_) {
        database.execute('ROLLBACK');
        rethrow;
      }
      database.execute('''
        CREATE INDEX IF NOT EXISTS transcripts_audio_path_idx
        ON transcripts(audio_path, created_at)
      ''');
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

  Future<String?> loadSetting(String key) async {
    final rows = _database.select('SELECT value FROM settings WHERE key = ?', [
      key,
    ]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> saveSetting(String key, String value) async {
    _database.execute(
      'INSERT INTO settings (key, value) VALUES (?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      [key, value],
    );
  }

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
    String? selectedLanguage,
    String? detectedLanguage,
  }) async {
    _database.execute(
      'INSERT INTO transcripts (audio_path, engine, model, created_at, text, selected_language, detected_language) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        audioPath,
        engine,
        model,
        DateTime.now().toUtc().toIso8601String(),
        text,
        selectedLanguage,
        detectedLanguage,
      ],
    );
  }

  Future<List<Map<String, dynamic>>> loadTranscriptsFor(
    String audioPath,
  ) async {
    return _database
        .select(
          'SELECT audio_path AS audioPath, engine, model, created_at AS createdAt, text, '
          'selected_language AS selectedLanguage, detected_language AS detectedLanguage '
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
    String? selectedLanguage,
    String? detectedLanguage,
  }) => library.saveTranscript(
    audioPath: audioPath,
    engine: engine,
    model: model,
    text: text,
    selectedLanguage: selectedLanguage,
    detectedLanguage: detectedLanguage,
  );

  Future<List<Map<String, dynamic>>> loadFor(String audioPath) =>
      library.loadTranscriptsFor(audioPath);
}
