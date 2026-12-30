import 'dart:io';

import 'package:path/path.dart' as p;

// Normalizing is too slow to repeat for every file on each rebuild.
final _pathKeys = <String, String>{};

String libraryPathKey(String path) {
  final known = _pathKeys[path];
  if (known != null) return known;
  final normalized = p.normalize(p.absolute(path));
  final key = Platform.isWindows ? normalized.toLowerCase() : normalized;
  // Relative paths depend on the working directory, so they are not cached.
  if (p.isAbsolute(path)) _pathKeys[path] = key;
  return key;
}

bool libraryPathWithin(String parent, String child) {
  final parentKey = libraryPathKey(parent);
  final childKey = libraryPathKey(child);
  return parentKey == childKey ||
      childKey.startsWith(
        parentKey.endsWith(p.separator)
            ? parentKey
            : '$parentKey${p.separator}',
      );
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
