import 'dart:io';

import 'package:path/path.dart' as p;

import 'folder_library.dart';
import 'transcript_export.dart';

enum ExportConflictAction { skip, rename, overwrite }

enum FolderExportStatus { saved, noTranscript, noTiming, skipped, failed }

class FolderExportItem {
  const FolderExportItem({required this.audioPath, required this.transcript});

  final String audioPath;
  final ExportTranscript? transcript;
}

class FolderExportResult {
  const FolderExportResult(
    this.audioPath,
    this.status, {
    this.path,
    this.error,
  });

  final String audioPath;
  final FolderExportStatus status;
  final String? path;
  final Object? error;
}

typedef ResolveExportConflict = Future<ExportConflictAction?> Function(
  String path,
);

Future<List<FolderExportResult>> exportFolderTranscripts({
  required String sourceFolder,
  required String destinationFolder,
  required List<FolderExportItem> items,
  required TranscriptExportFormat format,
  required List<Directory> protectedDirectories,
  required ResolveExportConflict resolveConflict,
}) async {
  final root = await Directory(destinationFolder).resolveSymbolicLinks();
  final protectedPaths = <String>[];
  for (final directory in protectedDirectories) {
    if (await directory.exists()) {
      protectedPaths.add(await directory.resolveSymbolicLinks());
    }
  }
  void checkProtected(String path) {
    if (protectedPaths.any((protected) => libraryPathWithin(protected, path))) {
      throw FileSystemException('Export destination is protected', path);
    }
  }

  checkProtected(root);
  final results = <FolderExportResult>[];
  for (final item in items) {
    final transcript = item.transcript;
    if (transcript == null) {
      results.add(
        FolderExportResult(item.audioPath, FolderExportStatus.noTranscript),
      );
      continue;
    }
    if (exportRequiresTiming(format) && transcript.segments.isEmpty) {
      results.add(
        FolderExportResult(item.audioPath, FolderExportStatus.noTiming),
      );
      continue;
    }
    try {
      if (!libraryPathWithin(sourceFolder, p.dirname(item.audioPath))) {
        throw StateError('Audio path is outside the selected folder');
      }
      final content = renderTranscript(transcript, format);
      final relativeParent = p.relative(
        p.dirname(item.audioPath),
        from: sourceFolder,
      );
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
        '${transcript.sourceName}.v${transcript.id}.${format.name}',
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
        if (action == null || action == ExportConflictAction.skip) {
          results.add(
            FolderExportResult(
              item.audioPath,
              FolderExportStatus.skipped,
              path: path,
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
        ),
      );
    } catch (error) {
      results.add(
        FolderExportResult(
          item.audioPath,
          FolderExportStatus.failed,
          error: error,
        ),
      );
    }
  }
  return results;
}
