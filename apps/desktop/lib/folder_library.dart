import 'dart:io';

import 'package:path/path.dart' as p;

String libraryPathKey(String path) {
  final normalized = p.normalize(p.absolute(path));
  return Platform.isWindows ? normalized.toLowerCase() : normalized;
}

bool libraryPathWithin(String parent, String child) {
  final parentKey = libraryPathKey(parent);
  final childKey = libraryPathKey(child);
  return parentKey == childKey || p.isWithin(parentKey, childKey);
}

class FolderScan {
  const FolderScan({
    required this.files,
    required this.folders,
    required this.errors,
  });

  final List<File> files;
  final List<String> folders;
  final Map<String, FileSystemException> errors;
}

class FolderLibrary {
  Future<List<File>> audioFiles(String folder, Set<String> extensions) async {
    final files = <File>[];
    await for (final entity in Directory(folder).list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final dot = name.lastIndexOf('.');
      if (dot >= 0 &&
          extensions.contains(name.substring(dot + 1).toLowerCase())) {
        files.add(entity);
      }
    }
    return files;
  }

  Future<FolderScan> scan(String root, Set<String> extensions) async {
    final files = <File>[];
    final folders = <String>[];
    final errors = <String, FileSystemException>{};
    final pending = <String>[root];
    while (pending.isNotEmpty) {
      final folder = pending.removeLast();
      folders.add(folder);
      try {
        await for (final entity in Directory(folder).list(followLinks: false)) {
          if (entity is Directory) {
            pending.add(entity.path);
          } else if (entity is File) {
            final extension = p.extension(entity.path);
            if (extension.isNotEmpty &&
                extensions.contains(extension.substring(1).toLowerCase())) {
              files.add(entity);
            }
          }
        }
      } on FileSystemException catch (error) {
        errors[folder] = error;
      }
    }
    return FolderScan(files: files, folders: folders, errors: errors);
  }
}
