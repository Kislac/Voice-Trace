import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'folder_library.dart';
import 'local_recording.dart';

typedef LibraryFile = ({String path, int size, DateTime modified});

typedef RecoveryCheck = ({int size, DateTime modified, bool recoverable});

/// What the library folders and individually added files contain on disk.
class LibrarySnapshot {
  const LibrarySnapshot({
    this.folderFiles = const [],
    this.individualFiles = const [],
    this.folders = const [],
    this.unavailable = const [],
    this.recoveryChecks = const {},
  });

  final List<LibraryFile> folderFiles;
  final List<LibraryFile> individualFiles;
  final List<String> folders;
  final List<String> unavailable;

  /// Unfinished-recording test results of the WAV files, by path.
  final Map<String, RecoveryCheck> recoveryChecks;

  bool sameAs(LibrarySnapshot other) =>
      listEquals(folderFiles, other.folderFiles) &&
      listEquals(individualFiles, other.individualFiles) &&
      listEquals(folders, other.folders) &&
      listEquals(unavailable, other.unavailable) &&
      mapEquals(recoveryChecks, other.recoveryChecks);
}

/// Scans in an isolate, so that large libraries do not block the interface.
Future<LibrarySnapshot> scanLibraryInBackground({
  required List<String> folders,
  required List<String> individualFiles,
  required Set<String> extensions,
  required String? activePath,
  required Map<String, RecoveryCheck> knownChecks,
}) => Isolate.run(
  () => _scanLibrary(
    folders,
    individualFiles,
    extensions,
    activePath,
    knownChecks,
  ),
);

Future<LibrarySnapshot> _scanLibrary(
  List<String> folders,
  List<String> individualFiles,
  Set<String> extensions,
  String? activePath,
  Map<String, RecoveryCheck> knownChecks,
) async {
  final scanner = FolderLibrary();
  final discovered = <String, String>{};
  final unavailable = <String>[];
  final checks = <String, RecoveryCheck>{};
  final activeKey = activePath == null ? null : libraryPathKey(activePath);

  Future<void> add(List<LibraryFile> files, String path) async {
    final stat = FileStat.statSync(path);
    if (stat.type != FileSystemEntityType.file) {
      unavailable.add(path);
      return;
    }
    files.add((path: path, size: stat.size, modified: stat.modified));
    if (p.extension(path).toLowerCase() != '.wav' ||
        stat.size < 46 ||
        libraryPathKey(path) == activeKey) {
      return;
    }
    var check = knownChecks[path];
    if (check == null ||
        check.size != stat.size ||
        check.modified != stat.modified) {
      try {
        check = (
          size: stat.size,
          modified: stat.modified,
          recoverable: await isRecoverableWavRecording(File(path)),
        );
      } on FileSystemException {
        unavailable.add(path);
        return;
      }
    }
    checks[path] = check;
  }

  final folderFiles = <LibraryFile>[];
  for (final folder in folders) {
    final scan = await scanner.scan(folder, extensions);
    for (final path in scan.folders) {
      discovered[libraryPathKey(path)] = path;
    }
    unavailable.addAll(scan.errors.keys);
    for (final file in scan.files) {
      await add(folderFiles, file.path);
    }
  }
  final individual = <LibraryFile>[];
  for (final path in individualFiles) {
    final parent = p.dirname(path);
    discovered.putIfAbsent(libraryPathKey(parent), () => parent);
    await add(individual, path);
  }
  return LibrarySnapshot(
    folderFiles: folderFiles,
    individualFiles: individual,
    folders: discovered.values.toList(),
    unavailable: unavailable,
    recoveryChecks: checks,
  );
}
