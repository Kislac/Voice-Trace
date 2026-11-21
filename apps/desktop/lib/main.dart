import 'package:material_ui/material_ui.dart';

import 'package:file_selector/file_selector.dart';

void main() {
  runApp(const VoiceArchiveApp());
}

class VoiceArchiveApp extends StatelessWidget {
  const VoiceArchiveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Voice Archive',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF176B5B),
          surface: const Color(0xFFF8F9F6),
        ),
        scaffoldBackgroundColor: const Color(0xFFF1F3F0),
        useMaterial3: true,
      ),
      home: const AudioLibraryPage(),
    );
  }
}

class AudioLibraryPage extends StatefulWidget {
  const AudioLibraryPage({super.key});

  @override
  State<AudioLibraryPage> createState() => _AudioLibraryPageState();
}

class _AudioLibraryPageState extends State<AudioLibraryPage> {
  static const _audioTypes = <String>[
    'aac',
    'aif',
    'aiff',
    'flac',
    'm4a',
    'mp3',
    'ogg',
    'opus',
    'wav',
    'wma',
  ];

  final List<ImportedAudio> _recordings = [];
  String _searchQuery = '';
  bool _isImporting = false;

  List<ImportedAudio> get _visibleRecordings {
    final normalizedQuery = _searchQuery.trim().toLowerCase();
    if (normalizedQuery.isEmpty) {
      return _recordings;
    }

    return _recordings
        .where(
          (recording) => recording.name.toLowerCase().contains(normalizedQuery),
        )
        .toList();
  }

  Future<void> _importAudio() async {
    setState(() => _isImporting = true);

    try {
      final selectedFiles = await openFiles(
        acceptedTypeGroups: [
          XTypeGroup(label: 'Audio files', extensions: _audioTypes),
        ],
      );
      final existingPaths = _recordings.map((item) => item.path).toSet();
      final importedFiles = <ImportedAudio>[];
      var failedFiles = 0;

      for (final file in selectedFiles) {
        if (existingPaths.contains(file.path)) {
          continue;
        }

        try {
          final sizeBytes = await file.length();
          importedFiles.add(
            ImportedAudio(
              path: file.path,
              name: file.name,
              extension: _extensionOf(file.name),
              sizeBytes: sizeBytes,
              importedAt: DateTime.now(),
            ),
          );
          existingPaths.add(file.path);
        } catch (_) {
          failedFiles++;
        }
      }

      if (!mounted) {
        return;
      }

      if (importedFiles.isNotEmpty) {
        setState(() => _recordings.insertAll(0, importedFiles));
      }
      if (failedFiles > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$failedFiles file(s) could not be read.')),
        );
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not import audio files: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  String _extensionOf(String fileName) {
    final separator = fileName.lastIndexOf('.');
    if (separator < 0 || separator == fileName.length - 1) {
      return 'AUDIO';
    }
    return fileName.substring(separator + 1).toUpperCase();
  }

  void _removeFromLibrary(ImportedAudio recording) {
    setState(() => _recordings.remove(recording));
  }

  @override
  Widget build(BuildContext context) {
    final visibleRecordings = _visibleRecordings;

    return Scaffold(
      body: Row(
        children: [
          const _LibrarySidebar(),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopBar(onImport: _importAudio, isImporting: _isImporting),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _LibraryHeader(recordingCount: _recordings.length),
                        const SizedBox(height: 22),
                        _SearchField(
                          onChanged: (value) =>
                              setState(() => _searchQuery = value),
                        ),
                        const SizedBox(height: 20),
                        Expanded(
                          child: visibleRecordings.isEmpty
                              ? _EmptyLibrary(
                                  hasSearchQuery: _searchQuery.trim().isNotEmpty,
                                  onImport: _importAudio,
                                )
                              : _RecordingList(
                                  recordings: visibleRecordings,
                                  onRemove: _removeFromLibrary,
                                ),
                        ),
                        const _OriginalFilesNote(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ImportedAudio {
  const ImportedAudio({
    required this.path,
    required this.name,
    required this.extension,
    required this.sizeBytes,
    required this.importedAt,
  });

  final String path;
  final String name;
  final String extension;
  final int sizeBytes;
  final DateTime importedAt;
}

class _LibrarySidebar extends StatelessWidget {
  const _LibrarySidebar();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      width: 236,
      decoration: const BoxDecoration(
        color: Color(0xFFFAFBF8),
        border: Border(right: BorderSide(color: Color(0xFFE1E5DF))),
      ),
      padding: const EdgeInsets.fromLTRB(18, 24, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(Icons.graphic_eq, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Text(
                  'VOICE ARCHIVE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 34),
          const _SidebarItem(
            icon: Icons.library_music_outlined,
            label: 'Audio library',
            selected: true,
          ),
          const Spacer(),
          const Divider(height: 1),
          const SizedBox(height: 14),
          const Row(
            children: [
              Icon(Icons.computer_outlined, size: 16, color: Color(0xFF68736D)),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Windows desktop',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: Color(0xFF68736D)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFE7F1EC) : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 11),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: selected ? colors.primary : const Color(0xFF68736D),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? colors.primary : const Color(0xFF39443E),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onImport, required this.isImporting});

  final VoidCallback onImport;
  final bool isImporting;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: const BoxDecoration(
        color: Color(0xFFFAFBF8),
        border: Border(bottom: BorderSide(color: Color(0xFFE1E5DF))),
      ),
      child: Row(
        children: [
          const Spacer(),
          FilledButton.icon(
            onPressed: isImporting ? null : onImport,
            icon: isImporting
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.file_upload_outlined, size: 18),
            label: Text(isImporting ? 'Importing...' : 'Import audio'),
          ),
        ],
      ),
    );
  }
}

class _LibraryHeader extends StatelessWidget {
  const _LibraryHeader({required this.recordingCount});

  final int recordingCount;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Audio library',
                style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 5),
              Text(
                'Imported recordings',
                style: TextStyle(fontSize: 13, color: Color(0xFF68736D)),
              ),
            ],
          ),
        ),
        Text(
          '$recordingCount ${recordingCount == 1 ? 'file' : 'files'}',
          style: const TextStyle(fontSize: 12, color: Color(0xFF68736D)),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onChanged});

  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 360,
      child: TextField(
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: 'Search imported files',
          prefixIcon: const Icon(Icons.search, size: 19),
          isDense: true,
          filled: true,
          fillColor: const Color(0xFFFAFBF8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Color(0xFFDCE2DC)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Color(0xFFDCE2DC)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.hasSearchQuery, required this.onImport});

  final bool hasSearchQuery;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    if (hasSearchQuery) {
      return const Center(child: Text('No matching files'));
    }

    final colors = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: const Color(0xFFE7F1EC),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.graphic_eq, size: 30, color: colors.primary),
            ),
            const SizedBox(height: 18),
            const Text(
              'No recordings yet',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 7),
            const Text(
              'Import audio files to start building your local library.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Color(0xFF68736D)),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Choose audio files'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordingList extends StatelessWidget {
  const _RecordingList({required this.recordings, required this.onRemove});

  final List<ImportedAudio> recordings;
  final ValueChanged<ImportedAudio> onRemove;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const _RecordingListHeader(),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: recordings.length,
            separatorBuilder: (context, index) => const Divider(height: 1),
            itemBuilder: (context, index) => _RecordingRow(
              recording: recordings[index],
              onRemove: () => onRemove(recordings[index]),
            ),
          ),
        ),
      ],
    );
  }
}

class _RecordingListHeader extends StatelessWidget {
  const _RecordingListHeader();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 10, 10),
      child: Row(
        children: [
          Expanded(flex: 5, child: Text('Name', style: _tableHeaderStyle)),
          Expanded(flex: 2, child: Text('Format', style: _tableHeaderStyle)),
          Expanded(flex: 2, child: Text('Size', style: _tableHeaderStyle)),
          Expanded(flex: 2, child: Text('Added', style: _tableHeaderStyle)),
          SizedBox(width: 42),
        ],
      ),
    );
  }
}

const _tableHeaderStyle = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w600,
  color: Color(0xFF68736D),
);

class _RecordingRow extends StatelessWidget {
  const _RecordingRow({required this.recording, required this.onRemove});

  final ImportedAudio recording;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Row(
        children: [
          const SizedBox(
            width: 38,
            child: Icon(
              Icons.audio_file_outlined,
              size: 20,
              color: Color(0xFF52625A),
            ),
          ),
          Expanded(
            flex: 5,
            child: Tooltip(
              message: recording.path,
              child: Text(
                recording.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(recording.extension, style: const TextStyle(fontSize: 12)),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _formatBytes(recording.sizeBytes),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _formatDate(recording.importedAt),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          SizedBox(
            width: 42,
            child: IconButton(
              tooltip: 'Remove from list',
              onPressed: onRemove,
              icon: const Icon(Icons.close, size: 17),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }
}

class _OriginalFilesNote extends StatelessWidget {
  const _OriginalFilesNote();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 12),
      child: Text(
        'Original files are left untouched.',
        style: TextStyle(fontSize: 11, color: Color(0xFF68736D)),
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

String _formatDate(DateTime dateTime) {
  final localDate = dateTime.toLocal();
  final month = localDate.month.toString().padLeft(2, '0');
  final day = localDate.day.toString().padLeft(2, '0');
  final hour = localDate.hour.toString().padLeft(2, '0');
  final minute = localDate.minute.toString().padLeft(2, '0');
  return '$month/$day/${localDate.year} $hour:$minute';
}
