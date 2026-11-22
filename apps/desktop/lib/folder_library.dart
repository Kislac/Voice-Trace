import 'dart:io';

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
}
