import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'folder_library.dart';
import 'transcript_export.dart';

enum ExportConflictAction { skip, rename, overwrite }

enum FolderExportStatus { saved, noTranscript, noTiming, skipped, failed }

class FolderExportItem {
  const FolderExportItem({
    required this.audioPath,
    required this.transcript,
    this.relativeParent,
    this.loadError,
  });

  final String audioPath;
  final ExportTranscript? transcript;
  final String? relativeParent;
  final Object? loadError;
}

class FolderExportResult {
  const FolderExportResult(
    this.audioPath,
    this.status, {
    this.path,
    this.error,
    this.transcriptId,
  });

  final String audioPath;
  final FolderExportStatus status;
  final String? path;
  final Object? error;
  final int? transcriptId;
}

class BatchExportSource {
  const BatchExportSource({
    required this.audioPath,
    required this.versions,
    this.error,
  });
  final String audioPath;
  final List<ExportTranscript> versions;
  final Object? error;
}

enum BatchVersionMode { latest, all, individual }

class BatchExportSelection {
  const BatchExportSelection({
    required this.format,
    required this.items,
    required this.destination,
    this.combineVersions = false,
  });
  final TranscriptExportFormat format;
  final List<FolderExportItem> items;
  final String destination;
  final bool combineVersions;
}

Map<String, String> selectedExportRelativeParents(List<String> paths) {
  final groups = <String, List<String>>{};
  for (final path in paths) {
    final absolute = p.normalize(p.absolute(path));
    final root = p.rootPrefix(absolute);
    groups.putIfAbsent(libraryPathKey(root), () => []).add(absolute);
  }
  final result = <String, String>{};
  for (final group in groups.values) {
    var common = p.dirname(group.first);
    for (final path in group.skip(1)) {
      final parent = p.dirname(path);
      while (!libraryPathWithin(common, parent)) {
        final next = p.dirname(common);
        if (next == common) throw StateError('No common path for selection');
        common = next;
      }
    }
    final root = p.rootPrefix(group.first);
    final prefix = groups.length == 1
        ? ''
        : 'volume-${sha256.convert(utf8.encode(libraryPathKey(root)))}';
    for (final path in group) {
      final relative = p.relative(p.dirname(path), from: common);
      result[libraryPathKey(path)] = prefix.isEmpty
          ? relative
          : relative == '.'
          ? prefix
          : p.join(prefix, relative);
    }
  }
  return result;
}

typedef ResolveExportConflict = Future<ExportConflictAction?> Function(
  String path,
);

Future<List<FolderExportResult>> exportFolderTranscripts({
  String? sourceFolder,
  required String destinationFolder,
  required List<FolderExportItem> items,
  required TranscriptExportFormat format,
  required List<Directory> protectedDirectories,
  required ResolveExportConflict resolveConflict,
  Directory? allowedDirectory,
  bool combineVersions = false,
  Future<AudioFileMetadata?> Function(String audioPath)? audioMetadata,
  void Function(int done, int total)? onProgress,
  bool Function()? isCancelled,
}) async {
  final root = await Directory(destinationFolder).resolveSymbolicLinks();
  final protectedPaths = <String>[];
  for (final directory in protectedDirectories) {
    if (await directory.exists()) {
      protectedPaths.add(await directory.resolveSymbolicLinks());
    }
  }
  // Only the real parent is resolved, so a link named like the allowed folder
  // cannot widen the exception.
  final allowed =
      allowedDirectory != null && await allowedDirectory.parent.exists()
      ? p.join(
          await allowedDirectory.parent.resolveSymbolicLinks(),
          p.basename(allowedDirectory.path),
        )
      : null;
  void checkProtected(String path) {
    if (allowed != null && libraryPathWithin(allowed, path)) return;
    if (protectedPaths.any((protected) => libraryPathWithin(protected, path))) {
      throw FileSystemException('Export destination is protected', path);
    }
  }

  checkProtected(root);
  final results = <FolderExportResult>[];
  final combine = combineVersions && format == TranscriptExportFormat.json;
  final groups = <List<FolderExportItem>>[];
  final combined = <String, List<FolderExportItem>>{};
  for (final item in items) {
    if (!combine || item.transcript == null || item.loadError != null) {
      groups.add([item]);
      continue;
    }
    combined.putIfAbsent(item.audioPath, () {
      final group = <FolderExportItem>[];
      groups.add(group);
      return group;
    }).add(item);
  }
  for (final group in groups) {
    onProgress?.call(results.length, groups.length);
    if (isCancelled?.call() ?? false) break;
    final item = group.first;
    if (item.loadError != null) {
      results.add(
        FolderExportResult(
          item.audioPath,
          FolderExportStatus.failed,
          error: item.loadError,
        ),
      );
      continue;
    }
    final transcript = item.transcript;
    if (transcript == null) {
      results.add(
        FolderExportResult(item.audioPath, FolderExportStatus.noTranscript),
      );
      continue;
    }
    if (exportRequiresTiming(format) && transcript.segments.isEmpty) {
      results.add(
        FolderExportResult(
          item.audioPath,
          FolderExportStatus.noTiming,
          transcriptId: transcript.id,
        ),
      );
      continue;
    }
    final transcriptId = combine ? null : transcript.id;
    try {
      if (sourceFolder != null &&
          !libraryPathWithin(sourceFolder, p.dirname(item.audioPath))) {
        throw StateError('Audio path is outside the selected folder');
      }
      final audio = format == TranscriptExportFormat.json
          ? await audioMetadata?.call(item.audioPath)
          : null;
      final content = combine
          ? renderCombinedTranscripts([
              for (final version in group) version.transcript!,
            ], audio: audio)
          : renderTranscript(transcript, format, audio: audio);
      final relativeParent = sourceFolder == null
          ? item.relativeParent ??
                (throw StateError('Missing relative export path'))
          : p.relative(p.dirname(item.audioPath), from: sourceFolder);
      if (p.isAbsolute(relativeParent) ||
          p.rootPrefix(relativeParent).isNotEmpty) {
        throw StateError('Invalid relative export path');
      }
      var parent = root;
      if (relativeParent != '.') {
        for (final component in p.split(relativeParent)) {
          if (component == '..' || component == '.') {
            throw StateError('Invalid relative export path');
          }
          parent = p.join(parent, component);
          checkProtected(parent);
          final type = await FileSystemEntity.type(parent, followLinks: false);
          if (type == FileSystemEntityType.notFound) {
            await Directory(parent).create();
          } else if (type != FileSystemEntityType.directory) {
            throw FileSystemException(
              'Export folder is not a directory',
              parent,
            );
          }
          final resolved = await Directory(parent).resolveSymbolicLinks();
          if (!libraryPathWithin(root, resolved)) {
            throw FileSystemException(
              'Export folder escapes destination',
              parent,
            );
          }
          checkProtected(resolved);
        }
      }
      var path = p.join(
        parent,
        '${transcript.sourceName}${combine ? '' : '.v${transcript.id}'}.${format.name}',
      );
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        if (type != FileSystemEntityType.file) {
          throw FileSystemException(
            'Export target is not a regular file',
            path,
          );
        }
        final action = await resolveConflict(path);
        if (isCancelled?.call() ?? false) break;
        if (action == null || action == ExportConflictAction.skip) {
          results.add(
            FolderExportResult(
              item.audioPath,
              FolderExportStatus.skipped,
              path: path,
              transcriptId: transcriptId,
            ),
          );
          continue;
        }
        if (action == ExportConflictAction.rename) {
          final extension = p.extension(path);
          final base = path.substring(0, path.length - extension.length);
          var suffix = 1;
          do {
            path = '$base ($suffix)$extension';
            suffix++;
          } while (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.notFound);
          await writeNewTranscriptFile(path, content);
        } else {
          if (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.file) {
            throw FileSystemException('Export target changed', path);
          }
          await replaceTranscriptFile(path, content);
        }
      } else {
        await writeNewTranscriptFile(path, content);
      }
      results.add(
        FolderExportResult(
          item.audioPath,
          FolderExportStatus.saved,
          path: path,
          transcriptId: transcriptId,
        ),
      );
    } catch (error) {
      results.add(
        FolderExportResult(
          item.audioPath,
          FolderExportStatus.failed,
          error: error,
          transcriptId: transcriptId,
        ),
      );
    }
  }
  return results;
}
