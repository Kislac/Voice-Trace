import 'dart:convert';
import 'dart:io';

class FolderLibrary {
  FolderLibrary(this.storageFile);

  final File storageFile;

  Future<List<String>> loadFolders() async {
    if (!await storageFile.exists()) return [];
    final decoded = jsonDecode(await storageFile.readAsString());
    if (decoded is! List) throw const FormatException('Invalid folder list');
    return decoded.cast<String>();
  }

  Future<void> saveFolders(List<String> folders) async {
    await storageFile.parent.create(recursive: true);
    final temporary = File('${storageFile.path}.tmp');
    await temporary.writeAsString(jsonEncode(folders), flush: true);
    await temporary.rename(storageFile.path);
  }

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
