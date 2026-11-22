import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import 'app_build_info.dart';
import 'archive_library.dart';
import 'folder_library.dart';
import 'model_dialog.dart';
import 'transcription.dart';
import 'whisper_models.dart';

void main() {
  runApp(const VoiceArchiveApp());
}

class VoiceArchiveApp extends StatelessWidget {
  const VoiceArchiveApp({super.key, this.initializeStorage = true});

  final bool initializeStorage;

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
      home: AudioLibraryPage(initializeStorage: initializeStorage),
    );
  }
}

class AudioLibraryPage extends StatefulWidget {
  const AudioLibraryPage({super.key, this.initializeStorage = true});

  final bool initializeStorage;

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
  final List<ImportedAudio> _folderRecordings = [];
  final List<String> _folders = [];
  ArchiveLibrary? _archiveLibrary;
  final FolderLibrary _folderScanner = FolderLibrary();
  Timer? _folderRefreshTimer;
  bool _isRefreshingFolders = false;
  String? _folderError;
  Directory? _supportDirectory;
  Directory? _modelDirectory;
  WhisperSelection? _whisperSelection;
  String? _transcribingPath;
  String _searchQuery = '';
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    if (widget.initializeStorage) _initializeFolders();
  }

  Future<void> _initializeFolders() async {
    try {
      final archive = await ArchiveLibrary.open(
        ArchiveLibrary.defaultDirectory(),
      );
      if (!mounted) {
        await archive.close();
        return;
      }
      _archiveLibrary = archive;
      final supportDirectory = await getApplicationSupportDirectory();
      _supportDirectory = supportDirectory;
      _modelDirectory = WhisperModelStore.directoryForApplicationData(
        Platform.isWindows ? archive.directory : supportDirectory,
      );
      final folders = await archive.loadFolders();
      setState(() => _folders.addAll(folders));
      await _refreshFolders();
      if (!mounted) return;
      _folderRefreshTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _refreshFolders(),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _folderError = 'Could not load folders: $error');
      }
    }
  }

  Future<void> _refreshFolders() async {
    if (_archiveLibrary == null || _isRefreshingFolders) return;
    _isRefreshingFolders = true;
    final recordings = <ImportedAudio>[];
    final unavailable = <String>[];
    try {
      for (final folder in List<String>.of(_folders)) {
        try {
          final files = await _folderScanner.audioFiles(
            folder,
            _audioTypes.toSet(),
          );
          for (final file in files) {
            try {
              final stat = await file.stat();
              final name = file.uri.pathSegments.last;
              recordings.add(
                ImportedAudio(
                  path: file.path,
                  name: name,
                  extension: _extensionOf(name),
                  sizeBytes: stat.size,
                  importedAt: stat.modified,
                ),
              );
            } on FileSystemException {
              continue;
            }
          }
        } on FileSystemException {
          unavailable.add(folder);
        }
      }
      if (mounted) {
        setState(() {
          _folderRecordings
            ..clear()
            ..addAll(recordings);
          _folderError = unavailable.isEmpty
              ? null
              : 'Unavailable folders: ${unavailable.join(', ')}';
        });
      }
    } finally {
      _isRefreshingFolders = false;
    }
  }

  Future<void> _addFolder() async {
    try {
      final folder = await getDirectoryPath();
      if (folder == null || !mounted || _folders.contains(folder)) return;
      final library = _archiveLibrary;
      if (library == null) throw StateError('Folder storage is unavailable');
      final updated = [..._folders, folder];
      await library.saveFolders(updated);
      if (!mounted) return;
      setState(() => _folders.add(folder));
      await _refreshFolders();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not add folder: $error')));
      }
    }
  }

  Future<void> _openLibrary() async {
    final archive = _archiveLibrary;
    if (archive == null) return;
    try {
      final executable = Platform.isWindows
          ? 'explorer.exe'
          : Platform.isMacOS
          ? 'open'
          : 'xdg-open';
      await Process.start(executable, [archive.directory.path]);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open Voice Archive folder: $error'),
          ),
        );
      }
    }
  }

  Future<void> _selectModel() async {
    final modelDirectory = _modelDirectory;
    final supportDirectory = _supportDirectory;
    if (modelDirectory == null || supportDirectory == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Application storage is unavailable.')),
      );
      return;
    }
    final selection = await showDialog<WhisperSelection>(
      context: context,
      builder: (context) =>
          ModelDialog(
            modelDirectory: modelDirectory,
            settingsDirectory: supportDirectory,
            selection: _whisperSelection,
          ),
    );
    if (mounted && selection != null) {
      setState(() => _whisperSelection = selection);
    }
  }

  Future<void> _transcribe(ImportedAudio recording) async {
    final selection = _whisperSelection;
    final modelDirectory = _modelDirectory;
    final archive = _archiveLibrary;
    if (selection == null || modelDirectory == null) {
      await _selectModel();
      return;
    }
    if (archive == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Voice Archive library is not ready.')),
      );
      return;
    }
    setState(() => _transcribingPath = recording.path);
    try {
      final modelStore = WhisperModelStore(modelDirectory);
      if (!await modelStore.isValid(selection.model)) {
        throw StateError('The selected model is missing or corrupted.');
      }
      final engine = WhisperCppEngine(executable: selection.executable);
      final text = await engine.transcribe(
        audioPath: recording.path,
        modelPath: modelStore.fileFor(selection.model).path,
      );
      await TranscriptStore(archive).save(
        audioPath: recording.path,
        engine: engine.id,
        model: selection.model.id,
        text: text,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            recording.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(child: SelectableText(text)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Transcript saved to ${archive.databasePath}'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Transcription failed: $error')));
      }
    } finally {
      if (mounted) setState(() => _transcribingPath = null);
    }
  }

  Future<void> _showTranscripts(ImportedAudio recording) async {
    final archive = _archiveLibrary;
    if (archive == null) return;
    try {
      final transcripts = await TranscriptStore(archive)
          .loadFor(recording.path);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            'Transcripts: ${recording.name}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 600,
            child: transcripts.isEmpty
                ? const Text('No transcripts yet')
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final transcript in transcripts)
                          ExpansionTile(
                            title: Text(
                              '${transcript['engine']} / ${transcript['model']}',
                            ),
                            subtitle: Text('${transcript['createdAt']}'),
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: SelectableText(
                                  transcript['text'] as String,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load transcripts: $error')),
        );
      }
    }
  }

  Future<void> _removeFolder(String folder) async {
    try {
      final library = _archiveLibrary;
      if (library == null) throw StateError('Folder storage is unavailable');
      final updated = _folders.where((item) => item != folder).toList();
      await library.saveFolders(updated);
      if (!mounted) return;
      setState(() {
        _folders
          ..clear()
          ..addAll(updated);
      });
      await _refreshFolders();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove folder: $error')),
        );
      }
    }
  }

  @override
  void dispose() {
    _folderRefreshTimer?.cancel();
    final archive = _archiveLibrary;
    if (archive != null) unawaited(archive.close());
    super.dispose();
  }

  List<ImportedAudio> get _visibleRecordings {
    final normalizedQuery = _searchQuery.trim().toLowerCase();
    final recordingsByPath = <String, ImportedAudio>{
      for (final recording in _folderRecordings) recording.path: recording,
      for (final recording in _recordings) recording.path: recording,
    };
    final recordings = recordingsByPath.values.toList();
    if (normalizedQuery.isEmpty) {
      return recordings;
    }

    return recordings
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
      final existingPaths = [
        ..._recordings,
        ..._folderRecordings,
      ].map((item) => item.path).toSet();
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

  Future<void> _showAboutDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => const _VoiceArchiveAboutDialog(),
    );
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
          _LibrarySidebar(folders: _folders, onRemoveFolder: _removeFolder),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopBar(
                  onImport: _importAudio,
                  onAddFolder: _addFolder,
                  onSelectModel: _selectModel,
                  onOpenLibrary: _openLibrary,
                  onAbout: () => _showAboutDialog(context),
                  modelName: _whisperSelection?.model.id,
                  isImporting: _isImporting,
                  libraryReady: _archiveLibrary != null,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _LibraryHeader(
                          recordingCount: _visibleRecordings.length,
                        ),
                        if (_folderError != null)
                          Text(
                            _folderError!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        const SizedBox(height: 22),
                        _SearchField(
                          onChanged: (value) =>
                              setState(() => _searchQuery = value),
                        ),
                        const SizedBox(height: 20),
                        Expanded(
                          child: visibleRecordings.isEmpty
                              ? _EmptyLibrary(
                                  hasSearchQuery: _searchQuery
                                      .trim()
                                      .isNotEmpty,
                                  onImport: _importAudio,
                                )
                              : _RecordingList(
                                  recordings: visibleRecordings,
                                  onRemove: _removeFromLibrary,
                                  isFolderRecording: (recording) =>
                                      _folderRecordings.any(
                                        (item) => item.path == recording.path,
                                      ),
                                  onTranscribe: _transcribe,
                                  onShowTranscripts: _showTranscripts,
                                  transcribingPath: _transcribingPath,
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
  const _LibrarySidebar({required this.folders, required this.onRemoveFolder});

  final List<String> folders;
  final ValueChanged<String> onRemoveFolder;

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
                child: const Icon(
                  Icons.graphic_eq,
                  color: Colors.white,
                  size: 22,
                ),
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
          const SizedBox(height: 20),
          const Text(
            'FOLDERS',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: folders.length,
              itemBuilder: (context, index) => Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: folders[index],
                      child: Text(
                        folders[index],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove folder',
                    onPressed: () => onRemoveFolder(folders[index]),
                    icon: const Icon(Icons.close, size: 16),
                  ),
                ],
              ),
            ),
          ),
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
  const _TopBar({
    required this.onImport,
    required this.onAddFolder,
    required this.onSelectModel,
    required this.onOpenLibrary,
    required this.onAbout,
    required this.modelName,
    required this.isImporting,
    required this.libraryReady,
  });

  final VoidCallback onImport;
  final VoidCallback onAddFolder;
  final VoidCallback onSelectModel;
  final VoidCallback onOpenLibrary;
  final VoidCallback onAbout;
  final String? modelName;
  final bool isImporting;
  final bool libraryReady;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: const BoxDecoration(
        color: Color(0xFFFAFBF8),
        border: Border(bottom: BorderSide(color: Color(0xFFE1E5DF))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OutlinedButton.icon(
              onPressed: libraryReady ? onOpenLibrary : null,
              icon: const Icon(Icons.folder_open_outlined, size: 18),
              label: const Text('Open library'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onSelectModel,
              icon: const Icon(Icons.memory, size: 18),
              label: Text(modelName == null ? 'Models' : 'Whisper $modelName'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onAddFolder,
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: const Text('Add folder'),
            ),
            const SizedBox(width: 8),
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
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onAbout,
              icon: const Icon(Icons.info_outline, size: 18),
              label: const Text('About'),
            ),
          ],
        ),
      ),
    );
  }
}

class _VoiceArchiveAboutDialog extends StatelessWidget {
  const _VoiceArchiveAboutDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Voice Archive'),
      content: const SingleChildScrollView(
        child: ListBody(
          children: [
            _AboutValue(label: 'Version', value: appVersion),
            _AboutValue(label: 'Channel', value: appChannel),
            _AboutValue(label: 'Build', value: appBuild),
            _AboutValue(label: 'Branch', value: appGitBranch),
            _AboutValue(label: 'Commit', value: appGitCommit),
            _AboutValue(label: 'Platform', value: 'Windows desktop'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _AboutValue extends StatelessWidget {
  const _AboutValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: SelectableText(value)),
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
            borderSide: BorderSide(
              color: Theme.of(context).colorScheme.primary,
            ),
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
  const _RecordingList({
    required this.recordings,
    required this.onRemove,
    required this.isFolderRecording,
    required this.onTranscribe,
    required this.onShowTranscripts,
    required this.transcribingPath,
  });

  final List<ImportedAudio> recordings;
  final ValueChanged<ImportedAudio> onRemove;
  final bool Function(ImportedAudio) isFolderRecording;
  final ValueChanged<ImportedAudio> onTranscribe;
  final ValueChanged<ImportedAudio> onShowTranscripts;
  final String? transcribingPath;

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
              onRemove: isFolderRecording(recordings[index])
                  ? null
                  : () => onRemove(recordings[index]),
              onTranscribe: transcribingPath == null
                  ? () => onTranscribe(recordings[index])
                  : null,
              onShowTranscripts: () => onShowTranscripts(recordings[index]),
              isTranscribing: transcribingPath == recordings[index].path,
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
          SizedBox(width: 42),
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
  const _RecordingRow({
    required this.recording,
    required this.onRemove,
    required this.onTranscribe,
    required this.onShowTranscripts,
    required this.isTranscribing,
  });

  final ImportedAudio recording;
  final VoidCallback? onRemove;
  final VoidCallback? onTranscribe;
  final VoidCallback onShowTranscripts;
  final bool isTranscribing;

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
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              recording.extension,
              style: const TextStyle(fontSize: 12),
            ),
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
              tooltip: 'View transcripts',
              onPressed: onShowTranscripts,
              icon: const Icon(Icons.description_outlined, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          ),
          SizedBox(
            width: 42,
            child: isTranscribing
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: 'Transcribe',
                    onPressed: onTranscribe,
                    icon: const Icon(Icons.transcribe_outlined, size: 18),
                    visualDensity: VisualDensity.compact,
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
