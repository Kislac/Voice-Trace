import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

class ArchiveLibrary {
  ArchiveLibrary._(this.directory, this._database);

  static const databaseName = 'VoiceTrace.sqlite';
  static const _legacyDatabaseName = 'catalog.sqlite';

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

  static Future<ArchiveLibrary> openDefault({Directory? homeDirectory}) async {
    final home = homeDirectory ?? _homeDirectory();
    final directory = defaultDirectory(homeDirectory: home);
    final legacyDirectory = Directory(
      '${home.path}${Platform.pathSeparator}Voice Archive',
    );
    if (await legacyDirectory.exists()) {
      if (await directory.exists()) {
        throw StateError(
          'Both ${legacyDirectory.path} and ${directory.path} exist. '
          'Resolve the archive conflict before starting Voice Trace.',
        );
      }
      await legacyDirectory.rename(directory.path);
    }
    return open(directory);
  }

  static Future<Directory> migrateSupportDirectory(
    Directory directory, {
    List<String>? legacyNames,
  }) async {
    final names =
        legacyNames ??
        (Platform.isWindows
            ? ['voice_archive']
            : Platform.isLinux
            ? ['com.example.voice_archive', 'voice_archive']
            : <String>[]);
    final legacyDirectories = <Directory>[];
    for (final name in names) {
      final legacy = Directory(
        '${directory.parent.path}${Platform.pathSeparator}$name',
      );
      if (await legacy.exists()) legacyDirectories.add(legacy);
    }
    if (legacyDirectories.isEmpty) return directory;
    if (legacyDirectories.length != 1 ||
        (await directory.exists() && !await directory.list().isEmpty)) {
      throw StateError(
        'Multiple application support directories contain data. '
        'Resolve the support directory conflict before starting Voice Trace.',
      );
    }
    if (await directory.exists()) await directory.delete();
    return legacyDirectories.single.rename(directory.path);
  }

  static Future<ArchiveLibrary> open(Directory directory) async {
    await directory.create(recursive: true);
    final databasePath =
        '${directory.path}${Platform.pathSeparator}$databaseName';
    final legacyFile = File(
      '${directory.path}${Platform.pathSeparator}$_legacyDatabaseName',
    );
    if (await legacyFile.exists()) {
      final backup = File('${legacyFile.path}.pre-voice-trace');
      if (await File(databasePath).exists() || await backup.exists()) {
        throw StateError(
          'Cannot migrate ${legacyFile.path}: the new database or legacy '
          'backup already exists. Resolve the archive conflict first.',
        );
      }
      final legacyDatabase = sqlite3.open(legacyFile.path);
      try {
        legacyDatabase.execute('PRAGMA locking_mode = EXCLUSIVE');
        legacyDatabase.execute('BEGIN EXCLUSIVE');
        legacyDatabase.execute('COMMIT');
        legacyDatabase.execute('VACUUM INTO ?', [databasePath]);
      } finally {
        legacyDatabase.close();
      }
      await legacyFile.rename(backup.path);
    }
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
