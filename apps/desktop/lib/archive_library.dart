import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import 'transcript_segment.dart';

enum TranscriptionJobStatus { waiting, running, completed, failed }

class TranscriptionJob {
  const TranscriptionJob({
    required this.id,
    required this.audioPath,
    required this.model,
    required this.language,
    required this.status,
    this.error,
  });

  final int id;
  final String audioPath;
  final String model;
  final String language;
  final TranscriptionJobStatus status;
  final String? error;
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// SHA-256 of every readable file, read in blocks to bound memory use.
Map<String, String> _hashFiles(List<String> paths) {
  final hashes = <String, String>{};
  for (final path in paths) {
    try {
      final file = File(path).openSync();
      try {
        final digest = _DigestSink();
        final input = sha256.startChunkedConversion(digest);
        while (true) {
          final block = file.readSync(1024 * 1024);
          if (block.isEmpty) break;
          input.add(block);
        }
        input.close();
        hashes[path] = digest.value.toString();
      } finally {
        file.closeSync();
      }
    } on FileSystemException {
      // An unreadable file simply has no fingerprint.
    }
  }
  return hashes;
}

// Top level so that the isolate closure captures only the paths.
Future<Map<String, String>> _hashInBackground(List<String> paths) =>
    Isolate.run(() => _hashFiles(paths));

List<FileStat> _statFiles(List<String> paths) =>
    paths.map(FileStat.statSync).toList();

Future<List<FileStat>> _statInBackground(List<String> paths) =>
    Isolate.run(() => _statFiles(paths));

class ArchiveLibrary {
  ArchiveLibrary._(this.directory, this._database);

  bool _closed = false;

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
      if (version > 6) {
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
        database.execute('''
          CREATE TABLE IF NOT EXISTS individual_files (
            path TEXT PRIMARY KEY NOT NULL
          )
        ''');
        database.execute('''
          CREATE TABLE IF NOT EXISTS transcription_jobs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            audio_path TEXT NOT NULL,
            model TEXT NOT NULL,
            language TEXT NOT NULL,
            status TEXT NOT NULL CHECK (status IN ('waiting', 'running', 'completed', 'failed')),
            error TEXT
          )
        ''');
        if (!database
            .select('PRAGMA table_info(transcription_jobs)')
            .any((row) => row['name'] == 'replace_previous')) {
          database.execute(
            'ALTER TABLE transcription_jobs ADD COLUMN replace_previous INTEGER NOT NULL DEFAULT 1',
          );
        }
        database.execute('''
          CREATE TABLE IF NOT EXISTS online_transcription_estimates (
            job_id INTEGER PRIMARY KEY,
            estimated_usd REAL NOT NULL CHECK (estimated_usd >= 0)
          )
        ''');
        database.execute('''
          CREATE TABLE IF NOT EXISTS transcript_segments (
            transcript_id INTEGER NOT NULL REFERENCES transcripts(id) ON DELETE CASCADE,
            segment_index INTEGER NOT NULL,
            start_ms INTEGER NOT NULL CHECK (start_ms >= 0),
            end_ms INTEGER NOT NULL CHECK (end_ms >= start_ms),
            text TEXT NOT NULL,
            PRIMARY KEY (transcript_id, segment_index)
          )
        ''');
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
        // Additive, so that older app versions can still open the library.
        if (!columns.contains('audio_sha256')) {
          database.execute(
            'ALTER TABLE transcripts ADD COLUMN audio_sha256 TEXT',
          );
        }
        database.execute('''
          CREATE TABLE IF NOT EXISTS audio_files (
            path TEXT PRIMARY KEY NOT NULL,
            sha256 TEXT NOT NULL,
            size INTEGER NOT NULL,
            modified INTEGER NOT NULL
          )
        ''');
        database.execute(
          'CREATE INDEX IF NOT EXISTS audio_files_sha256_idx ON audio_files(sha256)',
        );
        database.execute(
          'CREATE INDEX IF NOT EXISTS transcripts_sha256_idx ON transcripts(audio_sha256)',
        );
        database.execute('PRAGMA user_version = 6');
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

  Future<List<String>> loadIndividualFiles() async => _database
      .select('SELECT path FROM individual_files ORDER BY path')
      .map((row) => row['path'] as String)
      .toList();

  Future<void> addIndividualFiles(Iterable<String> paths) async {
    _database.execute('BEGIN IMMEDIATE');
    try {
      for (final path in paths.toSet()) {
        _database.execute(
          'INSERT OR IGNORE INTO individual_files (path) VALUES (?)',
          [path],
        );
      }
      _database.execute('COMMIT');
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<void> removeIndividualFile(String path) async {
    _database.execute('DELETE FROM individual_files WHERE path = ?', [path]);
  }

  Future<void> enqueueTranscriptions({
    required List<String> audioPaths,
    required String model,
    required String language,
    bool replacePrevious = true,
  }) async {
    if (audioPaths.isEmpty) throw ArgumentError('No audio files selected');
    _database.execute('BEGIN IMMEDIATE');
    try {
      for (final path in audioPaths) {
        _database.execute(
          "INSERT INTO transcription_jobs (audio_path, model, language, status, replace_previous) VALUES (?, ?, ?, 'waiting', ?)",
          [path, model, language, replacePrevious ? 1 : 0],
        );
      }
      _database.execute('COMMIT');
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<List<TranscriptionJob>> loadTranscriptionJobs() async => _database
      .select('SELECT * FROM transcription_jobs ORDER BY id')
      .map(
        (row) => TranscriptionJob(
          id: row['id'] as int,
          audioPath: row['audio_path'] as String,
          model: row['model'] as String,
          language: row['language'] as String,
          status: TranscriptionJobStatus.values.byName(row['status'] as String),
          error: row['error'] as String?,
        ),
      )
      .toList();

  Future<void> recoverInterruptedJobs() async {
    _database.execute(
      "UPDATE transcription_jobs SET status = 'waiting' WHERE status = 'running'",
    );
  }

  Future<void> startTranscriptionJob(int id) async {
    _database.execute(
      "UPDATE transcription_jobs SET status = 'running', error = NULL WHERE id = ? AND status = 'waiting'",
      [id],
    );
    if (_database.updatedRows != 1) {
      throw StateError('Job $id is not waiting');
    }
  }

  Future<void> removeTranscriptionJob(int id) async {
    _database.execute(
      "DELETE FROM transcription_jobs WHERE id = ? AND status != 'running'",
      [id],
    );
    if (_database.updatedRows != 1) {
      throw StateError('Job $id is running or no longer exists');
    }
  }

  Future<void> removeUnfinishedTranscriptionJobs(Iterable<int> ids) async {
    for (final id in ids) {
      _database.execute(
        "DELETE FROM transcription_jobs WHERE id = ? AND status IN ('waiting', 'running')",
        [id],
      );
    }
  }

  /// Empties the queue history once nothing is left to process. Failed jobs
  /// stay so that they can be retried.
  Future<void> removeCompletedTranscriptionJobs() async {
    _database.execute(
      "DELETE FROM transcription_jobs WHERE status = 'completed' AND NOT EXISTS (SELECT 1 FROM transcription_jobs WHERE status IN ('waiting', 'running'))",
    );
  }

  Future<void> removeFinishedTranscriptionJobs() async {
    _database.execute(
      "DELETE FROM transcription_jobs WHERE status IN ('completed', 'failed')",
    );
  }

  /// Records the cost of an online transcription made outside the queue.
  /// Negative keys cannot collide with queue job ids.
  Future<void> addOnlineEstimate(double estimatedUsd) async {
    _database.execute(
      'INSERT INTO online_transcription_estimates (job_id, estimated_usd) SELECT MIN(0, COALESCE(MIN(job_id), 0)) - 1, ? FROM online_transcription_estimates',
      [estimatedUsd],
    );
  }

  Future<void> retryTranscriptionJob(int id) async {
    _database.execute(
      "UPDATE transcription_jobs SET status = 'waiting', error = NULL WHERE id = ? AND status = 'failed'",
      [id],
    );
    if (_database.updatedRows != 1) {
      throw StateError('Job $id is not failed or no longer exists');
    }
  }

  Future<TranscriptionJob?> claimNextTranscriptionJob() async {
    _database.execute('BEGIN IMMEDIATE');
    try {
      final rows = _database.select(
        "SELECT * FROM transcription_jobs WHERE status = 'waiting' ORDER BY id LIMIT 1",
      );
      if (rows.isEmpty) {
        _database.execute('COMMIT');
        return null;
      }
      final row = rows.single;
      final job = TranscriptionJob(
        id: row['id'] as int,
        audioPath: row['audio_path'] as String,
        model: row['model'] as String,
        language: row['language'] as String,
        status: TranscriptionJobStatus.running,
      );
      _database.execute(
        "UPDATE transcription_jobs SET status = 'running', error = NULL WHERE id = ? AND status = 'waiting'",
        [job.id],
      );
      if (_database.updatedRows != 1) {
        throw StateError('Job ${job.id} is not waiting');
      }
      _database.execute('COMMIT');
      return job;
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<void> failTranscriptionJob(int id, String error) async {
    _database.execute(
      "UPDATE transcription_jobs SET status = 'failed', error = ? WHERE id = ? AND status = 'running'",
      [error, id],
    );
    if (_database.updatedRows != 1) {
      throw StateError('Job $id is not running');
    }
  }

  Future<void> completeTranscriptionJob({
    required int id,
    required String engine,
    required String text,
    String? detectedLanguage,
    List<TranscriptSegment> segments = const [],
    double? estimatedUsd,
  }) async {
    await indexAudio(
      _database
          .select('SELECT audio_path FROM transcription_jobs WHERE id = ?', [
            id,
          ])
          .map((row) => row['audio_path'] as String),
    );
    _database.execute('BEGIN IMMEDIATE');
    try {
      final rows = _database.select(
        "SELECT audio_path, model, language, replace_previous FROM transcription_jobs WHERE id = ? AND status = 'running'",
        [id],
      );
      if (rows.isEmpty) throw StateError('Job $id is not running');
      final job = rows.single;
      if (job['replace_previous'] == 1 && text.trim().isNotEmpty) {
        _deleteModelResults(
          job['audio_path'] as String,
          job['model'] as String,
        );
      }
      _insertTranscript(
        audioPath: job['audio_path'] as String,
        engine: engine,
        model: job['model'] as String,
        text: text,
        selectedLanguage: job['language'] as String,
        detectedLanguage: detectedLanguage,
      );
      _saveSegments(_database.lastInsertRowId, segments);
      if (estimatedUsd != null) {
        _database.execute(
          'INSERT INTO online_transcription_estimates (job_id, estimated_usd) VALUES (?, ?)',
          [id, estimatedUsd],
        );
      }
      _database.execute(
        "UPDATE transcription_jobs SET status = 'completed', error = NULL WHERE id = ?",
        [id],
      );
      _database.execute('COMMIT');
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<double> onlineEstimatedUsd() async =>
      (_database
                  .select(
                    'SELECT COALESCE(SUM(estimated_usd), 0) AS total FROM online_transcription_estimates',
                  )
                  .single['total']
              as num)
          .toDouble();

  Future<void> saveTranscript({
    required String audioPath,
    required String engine,
    required String model,
    required String text,
    String? selectedLanguage,
    String? detectedLanguage,
    List<TranscriptSegment> segments = const [],
    bool replacePrevious = false,
  }) async {
    await indexAudio([audioPath]);
    _database.execute('BEGIN IMMEDIATE');
    try {
      if (replacePrevious && text.trim().isNotEmpty) {
        _deleteModelResults(audioPath, model);
      }
      _insertTranscript(
        audioPath: audioPath,
        engine: engine,
        model: model,
        text: text,
        selectedLanguage: selectedLanguage,
        detectedLanguage: detectedLanguage,
      );
      _saveSegments(_database.lastInsertRowId, segments);
      _database.execute('COMMIT');
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Removes what [model] produced earlier for this audio, including for its
  /// identical copies. Manual corrections and live drafts are kept, and so are
  /// results of different audio that was once stored at the same path.
  void _deleteModelResults(String audioPath, String model) {
    _database.execute(
      'WITH current(hash) AS (SELECT (SELECT sha256 FROM audio_files WHERE path = ?)) '
      "DELETE FROM transcripts WHERE model = ? AND engine NOT IN ('manual', 'live') "
      'AND (audio_sha256 = (SELECT hash FROM current) '
      'OR (audio_path = ? AND (audio_sha256 IS NULL OR (SELECT hash FROM current) IS NULL)))',
      [audioPath, model, audioPath],
    );
  }

  void _insertTranscript({
    required String audioPath,
    required String engine,
    required String model,
    required String text,
    String? selectedLanguage,
    String? detectedLanguage,
  }) {
    _database.execute(
      'INSERT INTO transcripts (audio_path, engine, model, created_at, text, selected_language, detected_language, audio_sha256) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, (SELECT sha256 FROM audio_files WHERE path = ?))',
      [
        audioPath,
        engine,
        model,
        DateTime.now().toUtc().toIso8601String(),
        text,
        selectedLanguage,
        detectedLanguage,
        audioPath,
      ],
    );
  }

  /// Fingerprints new or changed files. Entries of missing files are kept, so
  /// that their transcripts follow the content to another location.
  Future<void> indexAudio(
    Iterable<String> paths, {
    void Function(int done, int total)? onProgress,
  }) async {
    if (_closed) return;
    final unique = paths.toSet().toList();
    final stats = unique.length <= 100
        ? _statFiles(unique)
        : await _statInBackground(unique);
    if (_closed) return;
    // One query for everything; a lookup per file would block large folders.
    final known = {
      for (final row in _database.select(
        unique.length <= 100
            ? 'SELECT path, size, modified FROM audio_files WHERE path IN (${List.filled(unique.length, '?').join(',')})'
            : 'SELECT path, size, modified FROM audio_files',
        unique.length <= 100 ? unique : const [],
      ))
        row['path'] as String: (row['size'] as int, row['modified'] as int),
    };
    final changed = <String, FileStat>{};
    for (var i = 0; i < unique.length; i++) {
      final stat = stats[i];
      if (stat.type != FileSystemEntityType.file || stat.size == 0) continue;
      if (known[unique[i]] !=
          (stat.size, stat.modified.microsecondsSinceEpoch)) {
        changed[unique[i]] = stat;
      }
    }
    // Saved in batches: one commit per file is very slow, and a single one for
    // everything would lose all work if the application were closed.
    final files = changed.keys.toList();
    for (var start = 0; start < files.length; start += 200) {
      final batch = files.sublist(start, math.min(start + 200, files.length));
      final bytes = batch.fold(0, (sum, path) => sum + changed[path]!.size);
      // Starting an isolate costs more than hashing a few short clips.
      final hashes = batch.length <= 16 && bytes <= 8 * 1024 * 1024
          ? _hashFiles(batch)
          : await _hashInBackground(batch);
      if (_closed) return;
      _database.execute('BEGIN IMMEDIATE');
      try {
        for (final MapEntry(key: path, value: hash) in hashes.entries) {
          final stat = changed[path]!;
          _database.execute(
            'INSERT OR REPLACE INTO audio_files (path, sha256, size, modified) VALUES (?, ?, ?, ?)',
            [path, hash, stat.size, stat.modified.microsecondsSinceEpoch],
          );
        }
        _database.execute('COMMIT');
      } catch (_) {
        _database.execute('ROLLBACK');
        rethrow;
      }
      onProgress?.call(start + batch.length, files.length);
      // Lets the interface draw between batches.
      await Future<void>.delayed(Duration.zero);
      if (_closed) return;
    }
  }

  /// Fingerprints the audio of transcripts saved without one.
  Future<void> backfillTranscriptHashes() async {
    if (_closed) return;
    await indexAudio(
      _database
          .select(
            'SELECT DISTINCT audio_path FROM transcripts WHERE audio_sha256 IS NULL',
          )
          .map((row) => row['audio_path'] as String),
    );
    if (_closed) return;
    _database.execute(
      'UPDATE transcripts SET audio_sha256 = (SELECT sha256 FROM audio_files WHERE path = audio_path) '
      'WHERE audio_sha256 IS NULL',
    );
  }

  /// Leaves only the first of the files that have identical content.
  Future<List<String>> uniqueByContent(List<String> paths) async {
    await indexAudio(paths);
    final seen = <String>{};
    return paths.where((path) {
      final rows = _database.select(
        'SELECT sha256 FROM audio_files WHERE path = ?',
        [path],
      );
      return rows.isEmpty || seen.add(rows.single['sha256'] as String);
    }).toList();
  }

  Future<void> deleteTranscripts(Iterable<int> ids) async {
    _database.execute('BEGIN IMMEDIATE');
    try {
      for (final id in ids) {
        _database.execute('DELETE FROM transcripts WHERE id = ?', [id]);
      }
      _database.execute('COMMIT');
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  void _saveSegments(int transcriptId, List<TranscriptSegment> segments) {
    for (var index = 0; index < segments.length; index++) {
      final segment = segments[index];
      segment.validate();
      _database.execute(
        'INSERT INTO transcript_segments (transcript_id, segment_index, start_ms, end_ms, text) VALUES (?, ?, ?, ?, ?)',
        [transcriptId, index, segment.startMs, segment.endMs, segment.text],
      );
    }
  }

  Future<List<Map<String, dynamic>>> loadTranscriptsFor(
    String audioPath,
  ) async {
    await indexAudio([audioPath]);
    // Identical copies share their transcripts.
    final transcripts = _database
        .select(
          'SELECT id, ? AS audioPath, engine, model, created_at AS createdAt, text, '
          'selected_language AS selectedLanguage, detected_language AS detectedLanguage '
          'FROM transcripts WHERE audio_path = ? '
          'OR audio_sha256 = (SELECT sha256 FROM audio_files WHERE path = ?) '
          'ORDER BY created_at DESC, id DESC',
          [audioPath, audioPath, audioPath],
        )
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    for (final transcript in transcripts) {
      transcript['segments'] = _database
          .select(
            'SELECT start_ms, end_ms, text FROM transcript_segments WHERE transcript_id = ? ORDER BY segment_index',
            [transcript['id']],
          )
          .map(
            (row) => TranscriptSegment(
              startMs: row['start_ms'] as int,
              endMs: row['end_ms'] as int,
              text: row['text'] as String,
            ),
          )
          .toList();
    }
    return transcripts;
  }

  Future<List<Map<String, dynamic>>> searchTranscripts(String query) async {
    final term = query.trim();
    if (term.isEmpty) return [];
    final containsNonAscii = RegExp(r'[^\x00-\x7F]').hasMatch(term);
    final rows = _database.select(
      'SELECT id, audio_path AS audioPath, engine, model, created_at AS createdAt, text '
      'FROM transcripts ${containsNonAscii ? '' : 'WHERE instr(lower(text), lower(?)) > 0 '} '
      'ORDER BY created_at DESC, id DESC',
      containsNonAscii ? [] : [term],
    );
    return rows
        .where(
          (row) =>
              !containsNonAscii ||
              (row['text'] as String).toLowerCase().contains(
                term.toLowerCase(),
              ),
        )
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Set<String>> transcriptPaths() async => _database
      .select(
        'SELECT audio_path AS path FROM transcripts UNION '
        'SELECT f.path FROM audio_files f JOIN transcripts t ON t.audio_sha256 = f.sha256',
      )
      .map((row) => row['path'] as String)
      .toSet();

  Future<void> close() async {
    _closed = true;
    _database.close();
  }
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
    List<TranscriptSegment> segments = const [],
    bool replacePrevious = false,
  }) => library.saveTranscript(
    audioPath: audioPath,
    engine: engine,
    model: model,
    text: text,
    replacePrevious: replacePrevious,
    selectedLanguage: selectedLanguage,
    detectedLanguage: detectedLanguage,
    segments: segments,
  );

  Future<List<Map<String, dynamic>>> loadFor(String audioPath) =>
      library.loadTranscriptsFor(audioPath);
}
