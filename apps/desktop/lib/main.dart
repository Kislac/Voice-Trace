import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart'
    show ValueListenable, debugPrint, setEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:file_selector/file_selector.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_build_info.dart';
import 'archive_library.dart';
import 'audio_player_dialog.dart';
import 'folder_library.dart';
import 'folder_transcript_export.dart';
import 'l10n/app_localizations.dart';
import 'language_dropdown.dart';
import 'library_filters.dart';
import 'library_snapshot.dart';
import 'live_transcription.dart';
import 'local_recording.dart';
import 'openai_transcription.dart';
import 'openai_settings.dart';
import 'recording_setup_dialog.dart';
import 'model_dialog.dart';
import 'runtime_manager.dart';
import 'transcription.dart';
import 'transcription_queue.dart';
import 'transcription_settings.dart';
import 'transcript_segment.dart';
import 'transcript_export.dart';
import 'transcript_delete_dialog.dart';
import 'whisper_languages.dart';
import 'whisper_models.dart';
import 'whisper_server.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VoiceTraceApp());
}

typedef ExportDestinationPicker = Future<String?> Function(
  TranscriptExportFormat format,
  String suggestedName,
);

Future<String?> _defaultExportDestination(
  TranscriptExportFormat format,
  String suggestedName,
) async {
  final location = await getSaveLocation(
    suggestedName: suggestedName,
    acceptedTypeGroups: [
      XTypeGroup(label: format.name.toUpperCase(), extensions: [format.name]),
    ],
  );
  return location?.path;
}

ThemeData _appTheme(Brightness brightness) {
  final isLight = brightness == Brightness.light;
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF176B5B),
      brightness: brightness,
      surface: isLight ? const Color(0xFFF8F9F6) : null,
    ),
    extensions: [RecordingStatusColors.forBrightness(brightness)],
    scaffoldBackgroundColor: isLight ? const Color(0xFFF1F3F0) : null,
    useMaterial3: true,
  );
}

class VoiceTraceApp extends StatefulWidget {
  const VoiceTraceApp({
    super.key,
    this.initializeStorage = true,
    this.archiveDirectory,
    this.supportDirectory,
    this.exportDestinationPicker,
    this.exportFolderPicker,
  });

  final bool initializeStorage;
  final Directory? archiveDirectory;
  final Directory? supportDirectory;
  final ExportDestinationPicker? exportDestinationPicker;
  final Future<String?> Function()? exportFolderPicker;

  @override
  State<VoiceTraceApp> createState() => _VoiceTraceAppState();
}

class _VoiceTraceAppState extends State<VoiceTraceApp> {
  ThemeMode _themeMode = ThemeMode.light;
  Locale _locale = const Locale('en');

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Voice Trace',
      debugShowCheckedModeBanner: false,
      locale: _locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: _appTheme(Brightness.light),
      darkTheme: _appTheme(Brightness.dark),
      themeMode: _themeMode,
      home: AudioLibraryPage(
        initializeStorage: widget.initializeStorage,
        archiveDirectory: widget.archiveDirectory,
        supportDirectory: widget.supportDirectory,
        exportDestinationPicker: widget.exportDestinationPicker,
        exportFolderPicker: widget.exportFolderPicker,
        themeMode: _themeMode,
        locale: _locale,
        onThemeLoaded: (value) => setState(() => _themeMode = value),
        onThemeChanged: (value) => setState(() => _themeMode = value),
        onLocaleChanged: (value) => setState(() => _locale = value),
      ),
    );
  }
}

class AudioLibraryPage extends StatefulWidget {
  const AudioLibraryPage({
    super.key,
    this.initializeStorage = true,
    this.archiveDirectory,
    this.supportDirectory,
    this.exportDestinationPicker,
    this.exportFolderPicker,
    required this.themeMode,
    required this.locale,
    required this.onThemeLoaded,
    required this.onThemeChanged,
    required this.onLocaleChanged,
  });

  final bool initializeStorage;
  final Directory? archiveDirectory;
  final Directory? supportDirectory;
  final ExportDestinationPicker? exportDestinationPicker;
  final Future<String?> Function()? exportFolderPicker;
  final ThemeMode themeMode;
  final Locale locale;
  final ValueChanged<ThemeMode> onThemeLoaded;
  final ValueChanged<ThemeMode> onThemeChanged;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  State<AudioLibraryPage> createState() => _AudioLibraryPageState();
}

class _AudioLibraryPageState extends State<AudioLibraryPage>
    with WidgetsBindingObserver {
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
  final Set<String> _recoverablePaths = {};
  final List<String> _folders = [];
  final List<String> _individualFiles = [];
  final List<String> _discoveredFolders = [];
  final Set<String> _expandedFolders = {};
  ArchiveLibrary? _archiveLibrary;
  Timer? _folderRefreshTimer;
  bool _isRefreshingFolders = false;
  bool _refreshAgain = false;
  int _libraryRevision = 0;
  Object? _folderLoadError;
  List<String> _unavailableFolders = [];

  /// Keyed by [libraryPathKey]; empty means the whole library.
  final Map<String, String> _selectedFolders = {};
  String? _folderAnchor;
  bool _includeSubfolders = false;
  static const double _minSidebarWidth = 236;
  double _sidebarWidth = _minSidebarWidth;
  Directory? _supportDirectory;
  Directory? _modelDirectory;
  WhisperSelection? _whisperSelection;
  String _defaultLanguage = 'auto';
  Future<void> _languageSave = Future<void>.value();
  String? _transcribingPath;
  String? _activeModelId;
  double? _transcriptionProgress;
  final Set<String> _transcriptPaths = {};
  bool _isIndexingAudio = false;
  bool _indexDirty = false;
  ({int done, int total})? _indexProgress;
  final Map<String, (int, DateTime)> _indexed = {};
  LibrarySnapshot _snapshot = const LibrarySnapshot();
  int _loadedRevision = -1;
  List<ImportedAudio>? _allCache;
  Set<String> _folderKeys = {};
  Object? _visibleKey;
  List<ImportedAudio> _visibleCache = const [];
  int _lengthsVersion = 0;
  final Set<String> _selectedPaths = {};
  List<TranscriptionJob> _jobs = [];
  final ValueNotifier<List<TranscriptionJob>> _jobsNotifier = ValueNotifier([]);
  final ValueNotifier<Map<int, double?>> _queueProgress = ValueNotifier({});
  int _queueReloadRevision = 0;
  Future<void>? _queueTask;
  bool _isQueueRunning = false;
  bool _isPreparingQueue = false;
  bool _pauseQueue = false;
  bool _isCancellingQueue = false;
  TranscriptionCancellation? _queueCancellation;
  Object? _queueError;
  String _searchQuery = '';
  _SortColumn _sortColumn = _SortColumn.added;
  bool _sortAscending = false;
  LibraryFilter _filter = const LibraryFilter();
  bool _showFilters = false;
  final Map<String, ({int size, DateTime modified, Duration? length})>
  _lengths = {};
  bool _isReadingLengths = false;
  bool _isImporting = false;
  Directory? _recordingDirectory;
  RecordingProfile? _savedNormalProfile;
  RecordingProfile? _activeNormalProfile;
  VarProfile? _savedVarProfile;
  WavRecording? _activeRecording;
  VoiceActivatedRecording? _activeVarRecording;
  final LiveRecordingWaveform _liveWaveform = LiveRecordingWaveform();
  final ValueNotifier<LiveTranscriptPreview> _livePreview = ValueNotifier(
    const LiveTranscriptPreview(),
  );
  LiveTranscriptionSession? _liveSession;
  String? _varLiveTranscriptAudioPath;
  BuildContext? _recordingDialogContext;
  bool _recordingDialogOpen = false;
  double _varThreshold = 0.15;
  int _varSilenceSeconds = 3;
  Future<void> _varSettingsSave = Future<void>.value();
  Future<void> _automaticEnqueues = Future<void>.value();
  bool _autoQueuePending = false;
  String? _recordingTranscriptionModel;
  bool _recordingOnlineTranscribe = false;
  String? _recordingLiveTranscriptionModel;
  String? _recordingLiveTranscriptionLanguage;
  String? _recordingTranscriptionLanguage;
  bool _recordingBusy = false;
  String? _activeRecordingPath;
  String? _activeMicrophoneName;
  String? _activeMicrophoneId;
  bool _recordingPaused = false;
  DateTime? _recordingStartedAt;
  bool _isExportingFolder = false;
  final _exportProgress = ValueNotifier<ExportProgress?>(null);
  DialogRoute<void>? _exportProgressRoute;
  bool _exportCancelled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initializeStorage) _initializeFolders();
  }

  Future<void> _initializeFolders() async {
    try {
      final archive = widget.archiveDirectory == null
          ? await ArchiveLibrary.openDefault()
          : await ArchiveLibrary.open(widget.archiveDirectory!);
      if (!mounted) {
        await archive.close();
        return;
      }
      _archiveLibrary = archive;
      final supportDirectory =
          widget.supportDirectory ?? await getApplicationSupportDirectory();
      _supportDirectory = supportDirectory;
      _modelDirectory = WhisperModelStore.directoryForApplicationData(
        Platform.isWindows ? archive.directory : supportDirectory,
      );
      final savedTheme = await archive.loadSetting('theme');
      if (savedTheme == 'dark' || savedTheme == 'light') {
        widget.onThemeLoaded(
          savedTheme == 'dark' ? ThemeMode.dark : ThemeMode.light,
        );
      }
      final selectionFile = File(
        '${supportDirectory.path}/selected-whisper-model.txt',
      );
      var selectedId = await archive.loadSetting('selected_model');
      if (selectedId == null && await selectionFile.exists()) {
        selectedId = (await selectionFile.readAsString()).trim();
        await archive.saveSetting('selected_model', selectedId);
      }
      for (final model in whisperModels) {
        if (model.id == selectedId &&
            await WhisperModelStore(_modelDirectory!).fileFor(model).exists()) {
          _whisperSelection = WhisperSelection(model);
          break;
        }
      }
      var savedLanguage = await archive.loadSetting('speech_language');
      if (savedLanguage == null) {
        savedLanguage = await SpeechLanguagePreference(supportDirectory).load();
        await archive.saveSetting('speech_language', savedLanguage);
      }
      _defaultLanguage =
          (savedLanguage == 'auto' ||
                  whisperLanguageByCode(savedLanguage) != null) &&
              (_whisperSelection == null ||
                  savedLanguage == 'auto' ||
                  _whisperSelection!.model.supportsLanguage(savedLanguage))
          ? savedLanguage
          : 'auto';
      if (_defaultLanguage != savedLanguage) {
        await archive.saveSetting('speech_language', _defaultLanguage);
      }
      final folders = await archive.loadFolders();
      final recordingDirectory = await RecordingDirectoryPreference(
        supportDirectory,
        Directory(
          '${archive.directory.path}${Platform.pathSeparator}Recordings',
        ),
      ).load();
      await recordingDirectory.create(recursive: true);
      if (!folders.contains(recordingDirectory.path)) {
        folders.add(recordingDirectory.path);
        await archive.saveFolders(folders);
      }
      final individualFiles = await archive.loadIndividualFiles();
      final transcriptPaths = await archive.transcriptPaths();
      await archive.recoverInterruptedJobs();
      final jobs = await archive.loadTranscriptionJobs();
      final savedProfile = await archive.loadSetting(
        'normal_recording_profile',
      );
      final savedVarProfile = await archive.loadSetting(
        'var_recording_profile',
      );
      if (!mounted) return;
      setState(() {
        _folders.addAll(folders);
        _individualFiles.addAll(individualFiles);
        _recordingDirectory = recordingDirectory;
        if (savedProfile != null) {
          try {
            _savedNormalProfile = RecordingProfile.decode(savedProfile);
          } on FormatException {
            _savedNormalProfile = null;
          }
        }
        if (savedVarProfile != null) {
          try {
            _savedVarProfile = VarProfile.decode(savedVarProfile);
          } catch (_) {
            _savedVarProfile = null;
          }
        }
        _transcriptPaths.addAll(transcriptPaths);
        _jobs = jobs;
        _jobsNotifier.value = jobs;
      });
      await _refreshFolders();
      if (!mounted) return;
      _folderRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        // A slow scan must not queue the next one behind itself.
        if (!_isRefreshingFolders) unawaited(_refreshFolders());
      });
    } catch (error) {
      if (mounted) {
        setState(() => _folderLoadError = error);
      }
    }
  }

  Future<void> _refreshFolders() async {
    if (_archiveLibrary == null) return;
    if (_isRefreshingFolders) {
      _refreshAgain = true;
      return;
    }
    _isRefreshingFolders = true;
    final revision = _libraryRevision;
    try {
      final snapshot = _folders.isEmpty && _individualFiles.isEmpty
          ? const LibrarySnapshot()
          : await scanLibraryInBackground(
              folders: List.of(_folders),
              individualFiles: List.of(_individualFiles),
              extensions: _audioTypes.toSet(),
              activePath: _activeRecordingPath,
              knownChecks: _snapshot.recoveryChecks,
            );
      if (mounted && revision == _libraryRevision) {
        if (revision != _loadedRevision || !snapshot.sameAs(_snapshot)) {
          _applySnapshot(snapshot, revision);
        }
        if (_indexDirty) unawaited(_indexAudio());
        unawaited(_readLengths());
      }
    } finally {
      _isRefreshingFolders = false;
      if (_refreshAgain && mounted) {
        _refreshAgain = false;
        unawaited(_refreshFolders());
      }
    }
  }

  void _applySnapshot(LibrarySnapshot snapshot, int revision) {
    ImportedAudio audio(LibraryFile file) {
      final name = p.basename(file.path);
      return ImportedAudio(
        path: file.path,
        name: name,
        extension: _extensionOf(name),
        sizeBytes: file.size,
        importedAt: file.modified,
      );
    }

    setState(() {
      _snapshot = snapshot;
      _loadedRevision = revision;
      _indexDirty = true;
      _recoverablePaths
        ..clear()
        ..addAll([
          for (final MapEntry(key: path, value: check)
              in snapshot.recoveryChecks.entries)
            if (check.recoverable) libraryPathKey(path),
        ]);
      _folderRecordings
        ..clear()
        ..addAll(snapshot.folderFiles.map(audio));
      _recordings
        ..clear()
        ..addAll(snapshot.individualFiles.map(audio));
      _allCache = null;
      _folderKeys = {
        for (final recording in _folderRecordings)
          libraryPathKey(recording.path),
      };
      final availableKeys = {
        for (final recording in _allRecordings) libraryPathKey(recording.path),
      };
      _selectedPaths.removeWhere((path) => !availableKeys.contains(path));
      final discovered = {
        for (final folder in snapshot.folders) libraryPathKey(folder),
      };
      _discoveredFolders
        ..clear()
        ..addAll(snapshot.folders);
      _selectedFolders.removeWhere((key, _) => !discovered.contains(key));
      _unavailableFolders = snapshot.unavailable;
    });
  }

  Future<ImportedAudio> _recordingFor(File file) async {
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      throw FileSystemException('File is unavailable', file.path);
    }
    final name = p.basename(file.path);
    return ImportedAudio(
      path: file.path,
      name: name,
      extension: _extensionOf(name),
      sizeBytes: stat.size,
      importedAt: stat.modified,
    );
  }

  Future<void> _addFolder() async {
    try {
      final folder = await getDirectoryPath();
      if (folder == null ||
          !mounted ||
          _folders.any(
            (item) => libraryPathKey(item) == libraryPathKey(folder),
          )) {
        return;
      }
      final library = _archiveLibrary;
      if (library == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.storageUnavailable),
            ),
          );
        }
        return;
      }
      final updated = [..._folders, folder];
      await library.saveFolders(updated);
      if (!mounted) return;
      setState(() {
        _folders.add(folder);
        _libraryRevision++;
        _showOnlyFolder(folder);
        _expandedFolders.add(libraryPathKey(folder));
      });
      await _refreshFolders();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.addFolderFailed('$error'),
            ),
          ),
        );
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
            content: Text(
              AppLocalizations.of(context)!.openLibraryFailed('$error'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _selectModel() async {
    final modelDirectory = _modelDirectory;
    final supportDirectory = _supportDirectory;
    final archive = _archiveLibrary;
    if (modelDirectory == null || supportDirectory == null || archive == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.storageUnavailable),
        ),
      );
      return;
    }
    final selection = await showDialog<WhisperSelection>(
      context: context,
      builder: (context) => ModelDialog(
        modelDirectory: modelDirectory,
        settingsDirectory: supportDirectory,
        selection: _whisperSelection,
        activeModelId: _activeModelId,
        activeModelIds: _isQueueRunning
            ? _jobs
                  .where(
                    (job) =>
                        job.status == TranscriptionJobStatus.waiting ||
                        job.status == TranscriptionJobStatus.running,
                  )
                  .map((job) => job.model)
                  .toSet()
            : const {},
        onSelectionRemoved: () async {
          setState(() => _whisperSelection = null);
          await archive.saveSetting('selected_model', '');
        },
      ),
    );
    if (mounted && selection != null) {
      setState(() => _whisperSelection = selection);
      if (_defaultLanguage != 'auto' &&
          !selection.model.supportsLanguage(_defaultLanguage)) {
        await _setDefaultLanguage('auto');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.languageResetForModel,
              ),
            ),
          );
        }
      }
      try {
        await archive.saveSetting('selected_model', selection.model.id);
        // A newly chosen default replaces the remembered checkboxes.
        await archive.saveSetting('transcribe_models', '');
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.modelSetupFailed('$error'),
              ),
            ),
          );
        }
      }
    }
  }

  Future<void> _setDefaultLanguage(String language) async {
    final archive = _archiveLibrary;
    if (archive == null) return;
    setState(() => _defaultLanguage = language);
    final save = _languageSave
        .catchError((Object _) {})
        .then((_) => archive.saveSetting('speech_language', language));
    _languageSave = save;
    try {
      await save;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.modelSetupFailed('$error'),
            ),
          ),
        );
      }
    }
  }

  Future<TranscriptionSelection?> _chooseSpeechLanguage(
    WhisperModel? model,
    List<WhisperModel> models,
    String recordingName, {
    required bool onlineAvailable,
    int fileCount = 1,
  }) async {
    const setting = 'transcribe_models';
    final remembered = await _archiveLibrary?.loadSetting(setting);
    if (!mounted) return null;
    final selection = await showDialog<TranscriptionSelection>(
      context: context,
      builder: (context) => SpeechLanguageDialog(
        model: model,
        models: models,
        onlineAvailable: onlineAvailable,
        initialModelIds: remembered?.split(',').toSet() ?? const {},
        fileCount: fileCount,
        initialLanguage: _defaultLanguage,
        recordingName: recordingName,
      ),
    );
    if (selection != null) {
      await _archiveLibrary?.saveSetting(setting, selection.modelIds.join(','));
    }
    return selection;
  }

  bool get _hasPendingJobs => _jobs.any(
    (job) =>
        job.status == TranscriptionJobStatus.waiting ||
        job.status == TranscriptionJobStatus.running,
  );

  void _showResumeExistingQueue() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.resumeExistingQueue),
      ),
    );
  }

  /// Queues every file with every model, one model after the other, so that
  /// each model only has to be loaded once.
  Future<void> _enqueueSelection(
    ArchiveLibrary archive,
    List<ImportedAudio> recordings,
    TranscriptionSelection selection,
  ) async {
    await archive.removeFinishedTranscriptionJobs();
    final paths = recordings.map((item) => item.path).toList();
    final unique = await archive.uniqueByContent(paths);
    for (final model in selection.modelIds) {
      await archive.enqueueTranscriptions(
        audioPaths: unique,
        model: model,
        language: selection.language,
        replacePrevious: selection.replacePrevious,
      );
    }
    final jobs = await archive.loadTranscriptionJobs();
    if (!mounted) return;
    if (unique.length < paths.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!
                .duplicatesSkipped(paths.length - unique.length),
          ),
        ),
      );
    }
    setState(() {
      _jobs = jobs;
      _jobsNotifier.value = jobs;
    });
  }

  Duration? _lengthOf(ImportedAudio recording) =>
      _lengths[libraryPathKey(recording.path)]?.length;

  Future<void> _readLengths() async {
    if (_isReadingLengths) return;
    final pending = _allRecordings.where((recording) {
      final known = _lengths[libraryPathKey(recording.path)];
      return recording.path != _activeRecordingPath &&
          (known == null ||
              known.size != recording.sizeBytes ||
              known.modified != recording.importedAt);
    }).toList();
    if (pending.isEmpty) return;
    _isReadingLengths = true;
    void remember(ImportedAudio recording, Duration? length) {
      _lengthsVersion++;
      _lengths[libraryPathKey(recording.path)] = (
        size: recording.sizeBytes,
        modified: recording.importedAt,
        length: length,
      );
    }

    try {
      final wav = pending.where((r) => r.extension == 'WAV').toList();
      final paths = [for (final recording in wav) recording.path];
      final lengths = paths.length <= 100
          ? _wavDurations(paths)
          : await _wavDurationsInBackground(paths);
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < wav.length; i++) {
          remember(wav[i], lengths[i]);
        }
      });
      final others = pending.where((r) => r.extension != 'WAV').toList();
      if (others.isEmpty) return;
      // Without FFmpeg they stay unknown and are retried later.
      final ffmpeg = await _metadataFfmpeg();
      if (ffmpeg == null) return;
      // Redrawing after every file would stall the interface.
      final read = <(ImportedAudio, Duration?)>[];
      final sinceRedraw = Stopwatch()..start();
      void redraw() {
        setState(() {
          for (final (recording, length) in read) {
            remember(recording, length);
          }
        });
        read.clear();
        sinceRedraw.reset();
      }

      for (final recording in others) {
        final metadata = await readAudioFileMetadata(
          recording.path,
          ffmpeg: ffmpeg,
        );
        if (!mounted) return;
        final length = metadata?.durationMs;
        read.add((
          recording,
          length == null ? null : Duration(milliseconds: length),
        ));
        if (sinceRedraw.elapsedMilliseconds >= 500) redraw();
      }
      if (read.isNotEmpty) redraw();
    } catch (error) {
      debugPrint('Reading audio lengths failed: $error');
    } finally {
      _isReadingLengths = false;
    }
  }

  void _sortBy(_SortColumn column) => setState(() {
    if (_sortColumn == column) {
      _sortAscending = !_sortAscending;
    } else {
      _sortColumn = column;
      _sortAscending =
          column == _SortColumn.name || column == _SortColumn.format;
    }
  });

  /// Keeps the fingerprints current, so that copies and moved files show their
  /// transcripts.
  Future<void> _indexAudio() async {
    final archive = _archiveLibrary;
    if (archive == null || _isIndexingAudio) return;
    _isIndexingAudio = true;
    try {
      while (_indexDirty && mounted) {
        _indexDirty = false;
        await archive.backfillTranscriptHashes();
        if (!mounted) return;
        final pending = [
          for (final recording in _allRecordings)
            if (recording.path != _activeRecordingPath &&
                _indexed[recording.path] !=
                    (recording.sizeBytes, recording.importedAt))
              recording,
        ];
        await archive.indexAudio(
          [for (final recording in pending) recording.path],
          onProgress: (done, total) {
            if (mounted && total > 200) {
              setState(() => _indexProgress = (done: done, total: total));
            }
          },
        );
        if (!mounted) return;
        for (final recording in pending) {
          _indexed[recording.path] = (
            recording.sizeBytes,
            recording.importedAt,
          );
        }
        final paths = await archive.transcriptPaths();
        if (!mounted) return;
        if (!setEquals(paths, _transcriptPaths)) {
          setState(() {
            _transcriptPaths
              ..clear()
              ..addAll(paths);
          });
        }
      }
    } catch (error) {
      // Retried after the next scan.
      _indexDirty = true;
      debugPrint('Audio indexing failed: $error');
    } finally {
      _isIndexingAudio = false;
      if (mounted && _indexProgress != null) {
        setState(() => _indexProgress = null);
      }
    }
  }

  Future<void> _deleteTranscripts(
    List<ImportedAudio> recordings,
    String scope,
  ) async {
    final archive = _archiveLibrary;
    if (archive == null) return;
    final strings = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final models = <String, DeletableTranscripts>{};
      for (final recording in recordings) {
        for (final version in await archive.loadTranscriptsFor(
          recording.path,
        )) {
          final label = version['engine'] == 'live'
              ? strings.liveTranscriptDraft
              : '${version['engine']} / ${version['model']}';
          models.putIfAbsent(label, DeletableTranscripts.new)
            ..ids.add(version['id'] as int)
            ..files.add(recording.path);
        }
      }
      if (!mounted) return;
      if (models.isEmpty) {
        messenger.showSnackBar(
          SnackBar(content: Text(strings.noTranscriptsToDelete)),
        );
        return;
      }
      final ids = await showDialog<Set<int>>(
        context: context,
        builder: (context) =>
            DeleteTranscriptsDialog(scope: scope, models: models),
      );
      if (ids == null || !mounted) return;
      await _removeTranscripts(archive, ids);
      messenger.showSnackBar(
        SnackBar(content: Text(strings.transcriptsDeleted(ids.length))),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(strings.deleteFailed('$error'))),
      );
    }
  }

  Future<void> _removeTranscripts(
    ArchiveLibrary archive,
    Iterable<int> ids,
  ) async {
    await archive.deleteTranscripts(ids);
    final paths = await archive.transcriptPaths();
    if (!mounted) return;
    setState(() {
      _transcriptPaths
        ..clear()
        ..addAll(paths);
    });
  }

  Future<bool> _confirmDeleteVersion() async {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(strings.deleteTranscript),
            content: SizedBox(
              width: 400,
              child: Text(strings.deleteTranscriptsWarning),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(strings.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(strings.delete),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _transcribe(ImportedAudio recording) async {
    if (_isQueueRunning || _isPreparingQueue) return;
    final modelDirectory = _modelDirectory;
    final archive = _archiveLibrary;
    if (archive == null || modelDirectory == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.libraryNotReady)),
      );
      return;
    }
    final modelStore = WhisperModelStore(modelDirectory);
    final available = <WhisperModel>[];
    for (final model in whisperModels) {
      if (await modelStore.fileFor(model).exists()) available.add(model);
    }
    final online = await _openAiAvailable();
    if (!mounted) return;
    if (available.isEmpty && !online) {
      await _selectModel();
      if (mounted && _whisperSelection != null) await _transcribe(recording);
      return;
    }
    final defaultModel = _whisperSelection?.model;
    final selected = await _chooseSpeechLanguage(
      available.contains(defaultModel) ? defaultModel! : available.firstOrNull,
      available,
      recording.name,
      onlineAvailable: online,
    );
    if (selected == null || !mounted) return;
    if (_isQueueRunning || _isPreparingQueue) return;
    if (selected.modelIds.length > 1) {
      if (_hasPendingJobs) {
        _showResumeExistingQueue();
        return;
      }
      try {
        await _enqueueSelection(archive, [recording], selected);
        if (mounted) _startQueue();
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.queueFailed('$error'),
              ),
            ),
          );
        }
      }
      return;
    }
    final modelId = selected.modelIds.single;
    final model = whisperModels.where((item) => item.id == modelId).firstOrNull;
    final selectedLanguage = selected.language;
    setState(() {
      _transcribingPath = recording.path;
      _activeModelId = modelId;
    });
    try {
      final String engineId;
      final TranscriptionResult result;
      String? detectedLanguage;
      double? estimatedUsd;
      if (model == null) {
        final response = await _transcribeOnline(
          recording.path,
          selectedLanguage,
          AppLocalizations.of(context)!.openAiNeedsCheck,
        );
        engineId = 'openai';
        result = TranscriptionResult(
          text: response.transcript.text,
          segments: const [],
        );
        detectedLanguage = response.transcript.detectedLanguage;
        estimatedUsd = response.estimatedUsd;
      } else {
        final settings = await TranscriptionSettingsStore(_supportDirectory!)
            .load();
        if (!await modelStore.isValid(model)) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLocalizations.of(context)!.modelMissing),
              ),
            );
          }
          return;
        }
        final runtimePaths = await RuntimeManager(_supportDirectory!)
            .ensureInstalled((_, _) {});
        _warnIfVadMissing(runtimePaths);
        final engine = WhisperCppEngine(
          executable: runtimePaths.whisper,
          vadModel: runtimePaths.vadModel,
          ffmpeg: runtimePaths.ffmpeg,
          threads: settings.threadBudget(Platform.numberOfProcessors),
        );
        engineId = engine.id;
        result = await engine.transcribe(
          audioPath: recording.path,
          modelPath: modelStore.fileFor(model).path,
          language: selectedLanguage,
          onDetectedLanguage: (language) => detectedLanguage = language,
          onProgress: (progress) {
            if (mounted) setState(() => _transcriptionProgress = progress);
          },
        );
      }
      await TranscriptStore(archive).save(
        audioPath: recording.path,
        engine: engineId,
        model: modelId,
        text: result.text,
        segments: result.segments,
        selectedLanguage: selectedLanguage,
        detectedLanguage: detectedLanguage,
        replacePrevious: selected.replacePrevious,
      );
      if (estimatedUsd != null) await archive.addOnlineEstimate(estimatedUsd);
      if (!mounted) return;
      // Identical copies get the mark on the next refresh.
      _indexDirty = true;
      setState(() => _transcriptPaths.add(recording.path));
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
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    transcriptLanguageLabel(
                      AppLocalizations.of(context)!,
                      selectedLanguage,
                      detectedLanguage,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _TranscriptContent(
                    text: result.text,
                    segments: result.segments,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(AppLocalizations.of(context)!.close),
            ),
          ],
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .transcriptSaved(archive.databasePath),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.transcriptionFailed('$error'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _transcribingPath = null;
          _activeModelId = null;
          _transcriptionProgress = null;
        });
        if (_autoQueuePending && _queueTask == null && !_pauseQueue) {
          _startQueue();
        }
      }
    }
  }

  Future<void> _showPlayer(ImportedAudio recording) async {
    final archive = _archiveLibrary;
    List<Map<String, dynamic>> transcripts = [];
    if (archive != null) {
      try {
        transcripts = await archive.loadTranscriptsFor(recording.path);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.loadTranscriptsFailed('$error'),
              ),
            ),
          );
        }
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AudioPlayerDialog(
        path: recording.path,
        name: recording.name,
        transcripts: transcripts,
        ffmpeg: () async {
          final support = _supportDirectory;
          if (support == null) {
            throw StateError('Application storage unavailable');
          }
          return RuntimeManager(support).existingFfmpeg();
        },
      ),
    );
  }

  Future<void> _searchTranscripts() async {
    final archive = _archiveLibrary;
    if (archive == null) return;
    final strings = AppLocalizations.of(context)!;
    var query = '';
    Future<List<Map<String, dynamic>>> results = Future.value([]);
    final hit = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(strings.searchTranscripts),
          content: SizedBox(
            width: 600,
            height: MediaQuery.sizeOf(context).height * 0.6,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: strings.searchTranscripts,
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onChanged: (value) => update(() {
                    query = value.trim();
                    results = archive.searchTranscripts(query);
                  }),
                ),
                Expanded(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    future: results,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(
                          child: Text(
                            strings.loadTranscriptsFailed('${snapshot.error}'),
                          ),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final matches = snapshot.data!;
                      if (matches.isEmpty) {
                        return Center(
                          child: Text(
                            query.isEmpty
                                ? strings.searchTranscripts
                                : strings.noMatchingTranscripts,
                          ),
                        );
                      }
                      return ListView.builder(
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final match = matches[index];
                          final text = (match['text'] as String).replaceAll(
                            RegExp(r'\s+'),
                            ' ',
                          );
                          final found = text.toLowerCase().indexOf(
                            query.toLowerCase(),
                          );
                          final start = (found - 40).clamp(0, text.length);
                          final end = (start + 130).clamp(0, text.length);
                          return ListTile(
                            title: Text(
                              p.basename(match['audioPath'] as String),
                            ),
                            subtitle: Text(
                              '${match['engine']} / ${match['model']} · ${_formatDate(context, DateTime.parse(match['createdAt'] as String))}\n${text.substring(start, end)}',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.pop(context, match),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.close),
            ),
          ],
        ),
      ),
    );
    if (hit == null || !mounted) return;
    final path = hit['audioPath'] as String;
    final recording = ImportedAudio(
      path: path,
      name: p.basename(path),
      extension: p.extension(path),
      sizeBytes: 0,
      importedAt: DateTime.parse(hit['createdAt'] as String),
    );
    await _showTranscripts(recording, selectedTranscriptId: hit['id'] as int);
  }

  Future<void> _showTranscripts(
    ImportedAudio recording, {
    int? selectedTranscriptId,
  }) async {
    final archive = _archiveLibrary;
    if (archive == null) return;
    try {
      var transcripts = await TranscriptStore(archive).loadFor(recording.path);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: Text(
              AppLocalizations.of(context)!.transcriptsTitle(recording.name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            content: SizedBox(
              width: 600,
              child: transcripts.isEmpty
                  ? Text(AppLocalizations.of(context)!.noTranscripts)
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final transcript in [
                            ...transcripts.where(
                              (item) => item['id'] == selectedTranscriptId,
                            ),
                            ...transcripts.where(
                              (item) => item['id'] != selectedTranscriptId,
                            ),
                          ])
                            ExpansionTile(
                              key: ValueKey(transcript['id']),
                              initiallyExpanded:
                                  transcript['id'] == selectedTranscriptId,
                              title: Text(
                                transcript['engine'] == 'live'
                                    ? AppLocalizations.of(context)!
                                          .liveTranscriptDraft
                                    : '${transcript['engine']} / ${transcript['model']}',
                              ),
                              subtitle: Text(
                                '${_formatDate(context, DateTime.parse(transcript['createdAt'] as String))}\n${transcriptLanguageLabel(AppLocalizations.of(context)!, transcript['selectedLanguage'] as String?, transcript['detectedLanguage'] as String?)}',
                              ),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _TranscriptContent(
                                        text: transcript['text'] as String,
                                        segments:
                                            transcript['segments']
                                                as List<TranscriptSegment>,
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: () async {
                                              final saved =
                                                  await _editTranscript(
                                                    recording,
                                                    transcript,
                                                  );
                                              if (!saved || !context.mounted) {
                                                return;
                                              }
                                              final refreshed = await archive
                                                  .loadTranscriptsFor(
                                                    recording.path,
                                                  );
                                              if (!context.mounted) return;
                                              update(() {
                                                transcripts = refreshed;
                                                selectedTranscriptId =
                                                    refreshed.first['id']
                                                        as int;
                                              });
                                            },
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                            ),
                                            label: Text(
                                              AppLocalizations.of(context)!
                                                  .editTranscript,
                                            ),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () => _exportTranscript(
                                              recording,
                                              transcript,
                                            ),
                                            icon: const Icon(
                                              Icons.file_download_outlined,
                                            ),
                                            label: Text(
                                              AppLocalizations.of(context)!
                                                  .exportTranscript,
                                            ),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () async {
                                              if (!await _confirmDeleteVersion() ||
                                                  !context.mounted) {
                                                return;
                                              }
                                              try {
                                                await _removeTranscripts(
                                                  archive,
                                                  [transcript['id'] as int],
                                                );
                                                final refreshed = await archive
                                                    .loadTranscriptsFor(
                                                      recording.path,
                                                    );
                                                if (!context.mounted) return;
                                                update(
                                                  () => transcripts = refreshed,
                                                );
                                              } catch (error) {
                                                if (!context.mounted) return;
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      AppLocalizations.of(
                                                        context,
                                                      )!.deleteFailed('$error'),
                                                    ),
                                                  ),
                                                );
                                              }
                                            },
                                            icon: const Icon(
                                              Icons.delete_outline,
                                            ),
                                            label: Text(
                                              AppLocalizations.of(context)!
                                                  .deleteTranscript,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () async {
                  try {
                    final selected = await openFile(
                      initialDirectory: archive.directory.path,
                      acceptedTypeGroups: [
                        XTypeGroup(label: 'TXT', extensions: ['txt']),
                      ],
                    );
                    if (selected == null || !context.mounted) return;
                    await importLiveRecordingTranscript(
                      archive,
                      audioPath: recording.path,
                      file: File(selected.path),
                    );
                    final refreshed = await archive.loadTranscriptsFor(
                      recording.path,
                    );
                    if (!context.mounted) return;
                    _indexDirty = true;
                    setState(() => _transcriptPaths.add(recording.path));
                    update(() => transcripts = refreshed);
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          AppLocalizations.of(context)!
                              .saveTranscriptFailed('$error'),
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.file_open_outlined),
                label: Text(AppLocalizations.of(context)!.importLiveTranscript),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(AppLocalizations.of(context)!.close),
              ),
            ],
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.loadTranscriptsFailed('$error'),
            ),
          ),
        );
      }
    }
  }

  Future<bool> _editTranscript(
    ImportedAudio recording,
    Map<String, dynamic> transcript,
  ) async {
    final archive = _archiveLibrary;
    if (archive == null) return false;
    final strings = AppLocalizations.of(context)!;
    var text = transcript['text'] as String;
    var saving = false;
    String? error;
    return await showDialog<bool>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
              title: Text(strings.editTranscript),
              content: SizedBox(
                width: 600,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(strings.editedTranscriptTimingNote),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: text,
                      maxLines: 12,
                      minLines: 5,
                      decoration: InputDecoration(
                        labelText: strings.fullTranscript,
                      ),
                      onChanged: (value) => update(() => text = value),
                    ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.pop(context, false),
                  child: Text(strings.cancel),
                ),
                FilledButton(
                  onPressed:
                      saving ||
                          text.trim().isEmpty ||
                          text == transcript['text']
                      ? null
                      : () async {
                          update(() {
                            saving = true;
                            error = null;
                          });
                          try {
                            await archive.saveTranscript(
                              audioPath: recording.path,
                              engine: 'manual',
                              model: transcript['model'] as String,
                              text: text,
                              selectedLanguage:
                                  transcript['selectedLanguage'] as String?,
                              detectedLanguage:
                                  transcript['detectedLanguage'] as String?,
                            );
                            if (context.mounted) {
                              Navigator.pop(context, true);
                            }
                          } catch (failure) {
                            if (context.mounted) {
                              update(() {
                                saving = false;
                                error = strings.saveTranscriptFailed(
                                  '$failure',
                                );
                              });
                            }
                          }
                        },
                  child: Text(strings.saveCorrection),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }

  Future<void> _exportTranscript(
    ImportedAudio recording,
    Map<String, dynamic> transcript,
  ) async {
    final strings = AppLocalizations.of(context)!;
    final segments = transcript['segments'] as List<TranscriptSegment>;
    final format = await showDialog<TranscriptExportFormat>(
      context: context,
      builder: (context) =>
          TranscriptExportDialog(hasTiming: segments.isNotEmpty),
    );
    if (format == null || !mounted) return;
    try {
      final export = ExportTranscript.fromArchive(recording.path, transcript);
      final content = renderTranscript(
        export,
        format,
        audio: format == TranscriptExportFormat.json
            ? await readAudioFileMetadata(
                recording.path,
                ffmpeg: await _metadataFfmpeg(),
              )
            : null,
      );
      final selectedPath =
          await (widget.exportDestinationPicker ?? _defaultExportDestination)(
            format,
            '${recording.name}.v${export.id}.${format.name}',
          );
      if (selectedPath == null || !mounted) return;
      var path = selectedPath;
      if (p.extension(path).toLowerCase() != '.${format.name}') {
        path = '$path.${format.name}';
      }
      final parentPath = await Directory(p.dirname(path))
          .resolveSymbolicLinks();
      final archiveDirectory = _archiveLibrary?.directory;
      var inExports = false;
      if (archiveDirectory != null && await archiveDirectory.exists()) {
        inExports = libraryPathWithin(
          p.join(await archiveDirectory.resolveSymbolicLinks(), 'Exports'),
          parentPath,
        );
      }
      for (final protected in [archiveDirectory, _supportDirectory]) {
        if (!inExports && protected != null && await protected.exists()) {
          final protectedPath = await protected.resolveSymbolicLinks();
          if (libraryPathWithin(protectedPath, parentPath)) {
            throw StateError(strings.exportProtectedLocation);
          }
        }
      }
      final target = File(path);
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.link) {
        throw StateError(strings.exportLinkNotAllowed);
      }
      if (type != FileSystemEntityType.notFound) {
        if (type != FileSystemEntityType.file) {
          throw FileSystemException('Target is not a regular file', path);
        }
        if (!mounted) return;
        final action = await showDialog<_ExportConflictAction>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(strings.exportConflictTitle),
            content: Text(strings.exportConflictMessage(path)),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(context, _ExportConflictAction.skip),
                child: Text(strings.exportSkip),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.pop(context, _ExportConflictAction.rename),
                child: Text(strings.exportRename),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(context, _ExportConflictAction.overwrite),
                child: Text(strings.exportOverwrite),
              ),
            ],
          ),
        );
        if (action == null || action == _ExportConflictAction.skip) return;
        if (action == _ExportConflictAction.rename) {
          var suffix = 1;
          final extension = p.extension(path);
          final base = path.substring(0, path.length - extension.length);
          do {
            path = '$base ($suffix)$extension';
            suffix++;
          } while (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.notFound);
          await writeNewTranscriptFile(path, content);
        } else {
          await replaceTranscriptFile(target.path, content);
        }
      } else {
        await writeNewTranscriptFile(path, content);
      }
      if (mounted) await _showExportMessage(strings.exportSaved(path));
    } catch (error) {
      if (mounted) await _showExportMessage(strings.exportFailed('$error'));
    }
  }

  Future<String?> _metadataFfmpeg() async {
    final support = _supportDirectory;
    if (support == null) return null;
    try {
      return await RuntimeManager(support).existingFfmpeg();
    } on FileSystemException {
      return null;
    }
  }

  Future<void> _openExportFolder(String folder) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.file(folder),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      await _showExportMessage(
        AppLocalizations.of(context)!.exportOpenFolderFailed(folder),
      );
    }
  }

  Future<void> _showExportMessage(String message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(AppLocalizations.of(context)!.exportTranscript),
      content: SelectableText(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(AppLocalizations.of(context)!.close),
        ),
      ],
    ),
  );

  void _cancelExport() {
    _exportCancelled = true;
    final progress = _exportProgress.value;
    if (progress != null) {
      _exportProgress.value = (
        done: progress.done,
        total: progress.total,
        cancelling: true,
      );
    }
  }

  void _showExportProgress() {
    if (_exportProgressRoute != null) return;
    final route = DialogRoute<void>(
      context: context,
      builder: (context) => ExportProgressDialog(
        progress: _exportProgress,
        onCancel: _cancelExport,
      ),
    );
    _exportProgressRoute = route;
    Navigator.of(context, rootNavigator: true).push(route).whenComplete(() {
      if (_exportProgressRoute == route) _exportProgressRoute = null;
    });
  }

  void _finishExportProgress() {
    final route = _exportProgressRoute;
    _exportProgressRoute = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
    if (mounted) _exportProgress.value = null;
  }

  Future<void> _exportSelectedFolders(bool recursive) async {
    final single = _selectedFolders.length == 1
        ? _selectedFolders.values.single
        : null;
    // Without a single source folder the layout follows the common root.
    await _exportBatch(
      _recordingsInSelected(recursive),
      _folderScope(recursive),
      sourceFolder: single,
    );
  }

  Future<void> _exportBatch(
    List<ImportedAudio> recordings,
    String scope, {
    String? sourceFolder,
  }) async {
    if (_isExportingFolder) return;
    final strings = AppLocalizations.of(context)!;
    final archive = _archiveLibrary;
    if (archive == null) {
      await _showExportMessage(strings.libraryNotReady);
      return;
    }
    setState(() => _isExportingFolder = true);
    try {
      final sources = <BatchExportSource>[];
      for (final recording in recordings) {
        try {
          final versions = await archive.loadTranscriptsFor(recording.path);
          sources.add(
            BatchExportSource(
              audioPath: recording.path,
              versions: versions
                  .map(
                    (row) => ExportTranscript.fromArchive(recording.path, row),
                  )
                  .toList(),
            ),
          );
        } catch (error) {
          sources.add(
            BatchExportSource(
              audioPath: recording.path,
              versions: const [],
              error: error,
            ),
          );
        }
      }
      if (!mounted) return;
      final exports = p.join(archive.directory.path, 'Exports');
      final remembered = await archive.loadSetting('export_directory');
      final initialDestination =
          remembered != null && await Directory(remembered).exists()
          ? remembered
          : exports;
      final format = TranscriptExportFormat.values
          .asNameMap()[await archive.loadSetting('export_format')];
      final mode = BatchVersionMode.values
          .asNameMap()[await archive.loadSetting('export_version_mode')];
      final combine =
          await archive.loadSetting('export_combine_versions') != 'false';
      var options = <String, String>{};
      if (!mounted) return;
      final selection = await showDialog<BatchExportSelection>(
        context: context,
        builder: (context) => FolderExportDialog(
          scope: scope,
          sources: sources,
          selectedFiles: sourceFolder == null,
          destination: initialDestination,
          initialFormat: format ?? TranscriptExportFormat.json,
          initialMode: mode ?? BatchVersionMode.latest,
          initialCombineVersions: combine,
          onOptionsConfirmed: (format, mode, combine) => options = {
            'export_format': format.name,
            'export_version_mode': mode.name,
            'export_combine_versions': '$combine',
          },
          pickDirectory: (current) async {
            final picker = widget.exportFolderPicker;
            if (picker != null) return picker();
            return getDirectoryPath(
              initialDirectory: await Directory(current).exists()
                  ? current
                  : archive.directory.path,
            );
          },
        ),
      );
      if (selection == null || !mounted) return;
      final destination = selection.destination;
      await archive.saveSetting('export_directory', destination);
      for (final MapEntry(:key, :value) in options.entries) {
        await archive.saveSetting(key, value);
      }
      if (libraryPathKey(destination) == libraryPathKey(exports)) {
        await Directory(exports).create(recursive: true);
      }
      final ffmpeg = await _metadataFfmpeg();
      var overwriteAll = false;
      if (!mounted) return;
      _exportCancelled = false;
      _exportProgress.value = (done: 0, total: 0, cancelling: false);
      _showExportProgress();
      final results = await exportFolderTranscripts(
        onProgress: (done, total) {
          if (!mounted) return;
          _exportProgress.value = (
            done: done,
            total: total,
            cancelling: _exportCancelled,
          );
        },
        isCancelled: () => _exportCancelled,
        sourceFolder: sourceFolder,
        destinationFolder: destination,
        items: selection.items,
        format: selection.format,
        protectedDirectories: [archive.directory, ?_supportDirectory],
        allowedDirectory: Directory(exports),
        combineVersions: selection.combineVersions,
        audioMetadata: (path) => readAudioFileMetadata(path, ffmpeg: ffmpeg),
        resolveConflict: (path) async {
          if (overwriteAll) return ExportConflictAction.overwrite;
          if (!mounted) return null;
          return showDialog<ExportConflictAction>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(strings.exportConflictTitle),
              content: Text(strings.exportConflictMessage(path)),
              actions: [
                TextButton(
                  onPressed: () {
                    _cancelExport();
                    Navigator.pop(context);
                  },
                  child: Text(strings.exportCancel),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, ExportConflictAction.skip),
                  child: Text(strings.exportSkip),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, ExportConflictAction.rename),
                  child: Text(strings.exportRename),
                ),
                if (selection.items.length > 1)
                  TextButton(
                    onPressed: () {
                      overwriteAll = true;
                      Navigator.pop(context, ExportConflictAction.overwrite);
                    },
                    child: Text(strings.exportOverwriteAll),
                  ),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(context, ExportConflictAction.overwrite),
                  child: Text(strings.exportOverwrite),
                ),
              ],
            ),
          );
        },
      );
      _finishExportProgress();
      if (!mounted) return;
      final saved = results
          .where((item) => item.status == FolderExportStatus.saved)
          .length;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            sourceFolder == null
                ? strings.batchExportResultTitle
                : strings.folderExportResultTitle,
          ),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_exportCancelled) Text(strings.exportCancelled),
                  Text(
                    saved == 0
                        ? strings.folderExportNone
                        : strings.folderExportSavedCount(saved),
                  ),
                  const SizedBox(height: 8),
                  Text(strings.exportDestination),
                  TextButton(
                    onPressed: () => _openExportFolder(destination),
                    child: Text(
                      destination,
                      style: const TextStyle(
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                  for (final result in results.where(
                    (item) => item.status != FolderExportStatus.saved,
                  ))
                    SelectableText(
                      '${result.audioPath}${result.transcriptId == null ? '' : ' (v${result.transcriptId})'}: ${switch (result.status) {
                        FolderExportStatus.noTranscript => strings.folderExportNoTranscript,
                        FolderExportStatus.noTiming => strings.folderExportNoTiming,
                        FolderExportStatus.skipped => strings.folderExportSkipped,
                        _ => strings.folderExportError('${result.error}'),
                      }}',
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.close),
            ),
          ],
        ),
      );
    } catch (error) {
      _finishExportProgress();
      if (mounted) await _showExportMessage(strings.exportFailed('$error'));
    } finally {
      if (mounted) setState(() => _isExportingFolder = false);
    }
  }

  Future<void> _removeFolder(String folder) async {
    if (folder == _recordingDirectory?.path) return;
    try {
      final library = _archiveLibrary;
      if (library == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.storageUnavailable),
            ),
          );
        }
        return;
      }
      final updated = _folders.where((item) => item != folder).toList();
      await library.saveFolders(updated);
      if (!mounted) return;
      setState(() {
        _folders
          ..clear()
          ..addAll(updated);
        _libraryRevision++;
      });
      await _refreshFolders();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.removeFolderFailed('$error'),
            ),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _liveSession?.close();
    _livePreview.dispose();
    _exportCancelled = true;
    _exportProgress.dispose();
    _folderRefreshTimer?.cancel();
    final recording = _activeRecording;
    if (recording != null) unawaited(recording.dispose());
    final varRecording = _activeVarRecording;
    if (varRecording != null) unawaited(varRecording.dispose());
    if (recording == null && varRecording == null) _liveWaveform.dispose();
    _jobsNotifier.dispose();
    _queueProgress.dispose();
    final archive = _archiveLibrary;
    if (archive != null) {
      final queueTask = _queueTask;
      if (queueTask == null) {
        unawaited(_automaticEnqueues.then((_) => archive.close()));
      } else {
        unawaited(
          Future.wait([queueTask, _automaticEnqueues])
              .then((_) => archive.close()),
        );
      }
    }
    super.dispose();
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    final response = await requestRecordingExit(
      busy: _recordingBusy,
      stopNormal: _activeRecording == null ? null : _stopRecording,
      stopVar: _activeVarRecording == null ? null : _stopVarRecording,
    );
    if (response == AppExitResponse.exit) {
      await _varSettingsSave;
      await _automaticEnqueues;
    }
    return response;
  }

  List<ImportedAudio> get _allRecordings => _allCache ??= {
    for (final recording in _folderRecordings)
      libraryPathKey(recording.path): recording,
    for (final recording in _recordings)
      libraryPathKey(recording.path): recording,
  }.values.toList();

  List<ImportedAudio> _recordingsInSelected(bool recursive) => _allRecordings
      .where((recording) => _inSelectedFolders(recording, recursive))
      .toList();

  bool _inSelectedFolders(ImportedAudio recording, bool recursive) {
    final parent = p.dirname(recording.path);
    final parentKey = libraryPathKey(parent);
    return recursive
        ? _selectedFolders.values.any(
            (folder) => libraryPathWithin(folder, parent),
          )
        : _selectedFolders.containsKey(parentKey);
  }

  String _folderScope(bool recursive) {
    final strings = AppLocalizations.of(context)!;
    if (_selectedFolders.length == 1) {
      final folder = _selectedFolders.values.single;
      return recursive
          ? strings.folderRecursiveScope(folder)
          : strings.folderDirectScope(folder);
    }
    final folders = _selectedFolders.values.join(', ');
    return recursive
        ? strings.foldersRecursiveScope(folders)
        : strings.foldersDirectScope(folders);
  }

  /// Where a listed file comes from, when the list spans more than one folder.
  String? _folderLabel(ImportedAudio recording) {
    final parent = p.dirname(recording.path);
    if (_selectedFolders.length > 1) {
      for (final folder in _selectedFolders.values) {
        if (libraryPathWithin(folder, parent)) {
          return p.normalize(
            p.join(p.basename(folder), p.relative(parent, from: folder)),
          );
        }
      }
    }
    if (!_includeSubfolders || _selectedFolders.length != 1) return null;
    return p.relative(parent, from: _selectedFolders.values.single);
  }

  void _showOnlyFolder(String? folder) {
    _selectedFolders.clear();
    if (folder != null) _selectedFolders[libraryPathKey(folder)] = folder;
    _folderAnchor = folder;
  }

  void _toggleFolderSelection(String folder) => setState(() {
    final key = libraryPathKey(folder);
    if (_selectedFolders.remove(key) == null) _selectedFolders[key] = folder;
    _folderAnchor = folder;
  });

  /// Ctrl toggles a folder, Shift selects the rows from the last one.
  void _clickFolder(String folder, List<String> visibleFolders) {
    final keyboard = HardwareKeyboard.instance;
    final control = keyboard.isControlPressed || keyboard.isMetaPressed;
    final anchor = _folderAnchor == null
        ? -1
        : visibleFolders.indexOf(_folderAnchor!);
    if (keyboard.isShiftPressed && anchor >= 0) {
      final end = visibleFolders.indexOf(folder);
      setState(() {
        if (!control) _selectedFolders.clear();
        for (final path in visibleFolders.sublist(
          math.min(anchor, end),
          math.max(anchor, end) + 1,
        )) {
          _selectedFolders[libraryPathKey(path)] = path;
        }
      });
    } else if (control) {
      _toggleFolderSelection(folder);
    } else {
      setState(() => _showOnlyFolder(folder));
    }
  }

  /// Filtering and sorting is repeated only when one of its inputs changes.
  List<ImportedAudio> get _visibleRecordings {
    final key = (
      _allRecordings,
      _lengthsVersion,
      _searchQuery,
      _filter,
      _sortColumn,
      _sortAscending,
      _includeSubfolders,
      _selectedFolders.keys.join('\n'),
      _activeRecordingPath,
    );
    if (key != _visibleKey) {
      _visibleKey = key;
      _visibleCache = _filterAndSortRecordings();
    }
    return _visibleCache;
  }

  List<ImportedAudio> _filterAndSortRecordings() {
    final normalizedQuery = _searchQuery.trim().toLowerCase();
    final visible = _allRecordings.where((recording) {
      if (recording.path == _activeRecordingPath) return false;
      final inFolder =
          _selectedFolders.isEmpty ||
          _inSelectedFolders(recording, _includeSubfolders);
      return inFolder &&
          recording.name.toLowerCase().contains(normalizedQuery) &&
          _filter.matches(
            extension: recording.extension,
            sizeBytes: recording.sizeBytes,
            length: _lengthOf(recording),
            added: recording.importedAt,
          );
    }).toList();
    visible.sort((left, right) {
      if (_sortColumn == _SortColumn.length) {
        // Unknown lengths stay at the end in both directions.
        final unknown = (_lengthOf(left) == null ? 1 : 0).compareTo(
          _lengthOf(right) == null ? 1 : 0,
        );
        if (unknown != 0) return unknown;
      }
      var comparison = switch (_sortColumn) {
        _SortColumn.name => left.name.toLowerCase().compareTo(
          right.name.toLowerCase(),
        ),
        _SortColumn.format => left.extension.compareTo(right.extension),
        _SortColumn.size => left.sizeBytes.compareTo(right.sizeBytes),
        _SortColumn.length => (_lengthOf(left) ?? Duration.zero).compareTo(
          _lengthOf(right) ?? Duration.zero,
        ),
        _SortColumn.added => left.importedAt.compareTo(right.importedAt),
      };
      if (!_sortAscending) comparison = -comparison;
      return comparison != 0
          ? comparison
          : libraryPathKey(left.path).compareTo(libraryPathKey(right.path));
    });
    return visible;
  }

  Future<void> _enqueueBatch(
    List<ImportedAudio> recordings,
    String scope,
  ) async {
    if (_isPreparingQueue ||
        _isQueueRunning ||
        _isCancellingQueue ||
        _transcribingPath != null) {
      return;
    }
    final archive = _archiveLibrary;
    final modelDirectory = _modelDirectory;
    if (archive == null || modelDirectory == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.libraryNotReady)),
      );
      return;
    }
    if (recordings.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.noBatchFiles)),
      );
      return;
    }
    if (_hasPendingJobs) {
      _showResumeExistingQueue();
      return;
    }
    setState(() => _isPreparingQueue = true);
    try {
      final modelStore = WhisperModelStore(modelDirectory);
      final available = <WhisperModel>[];
      for (final model in whisperModels) {
        if (await modelStore.fileFor(model).exists()) available.add(model);
      }
      final online = await _openAiAvailable();
      if (!mounted) return;
      if (available.isEmpty && !online) {
        await _selectModel();
        if (!mounted) return;
        for (final model in whisperModels) {
          if (await modelStore.fileFor(model).exists()) available.add(model);
        }
        if (available.isEmpty || !mounted) return;
      }
      final selected = await _chooseSpeechLanguage(
        available.contains(_whisperSelection?.model)
            ? _whisperSelection!.model
            : available.firstOrNull,
        available,
        AppLocalizations.of(context)!.batchScope(scope, recordings.length),
        onlineAvailable: online,
        fileCount: recordings.length,
      );
      if (selected == null || !mounted) return;
      await _enqueueSelection(archive, recordings, selected);
      if (!mounted) return;
      setState(_selectedPaths.clear);
      _startQueue();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.queueFailed('$error')),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPreparingQueue = false);
        if (_autoQueuePending &&
            _queueTask == null &&
            _transcribingPath == null &&
            !_pauseQueue) {
          _startQueue();
        }
      }
    }
  }

  void _startQueue() {
    if (_queueTask != null || _transcribingPath != null) return;
    setState(() {
      _autoQueuePending = false;
      _isQueueRunning = true;
      _pauseQueue = false;
      _queueError = null;
      _jobsNotifier.value = List.of(_jobs);
    });
    _queueCancellation = TranscriptionCancellation();
    final task = _runQueue();
    _queueTask = task;
    unawaited(
      task.whenComplete(() {
        _queueTask = null;
        if (mounted) {
          setState(() {
            _isQueueRunning = false;
            _transcribingPath = null;
            _activeModelId = null;
            _transcriptionProgress = null;
            _queueProgress.value = {};
            _jobsNotifier.value = List.of(_jobs);
          });
          if (_autoQueuePending && !_pauseQueue && _queueError == null) {
            _autoQueuePending = false;
            _startQueue();
          }
        }
      }),
    );
  }

  void _enqueueClosedRecording(
    String path,
    String? model,
    String language, {
    bool online = false,
  }) {
    final archive = _archiveLibrary;
    if (archive == null) return;
    _automaticEnqueues = _automaticEnqueues
        .then((_) async {
          for (final selected in [
            ?model,
            if (online) OpenAiTranscription.model,
          ]) {
            await archive.enqueueTranscriptions(
              audioPaths: [path],
              model: selected,
              language: language,
            );
          }
          if (!mounted) return;
          final jobs = await archive.loadTranscriptionJobs();
          if (!mounted) return;
          setState(() {
            _jobs = jobs;
            _jobsNotifier.value = jobs;
          });
          if (_queueTask != null ||
              _transcribingPath != null ||
              _isPreparingQueue ||
              _isCancellingQueue) {
            _autoQueuePending = true;
          } else if (!_pauseQueue && _transcribingPath == null) {
            _startQueue();
          }
        })
        .catchError((Object error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  AppLocalizations.of(context)!.queueFailed('$error'),
                ),
              ),
            );
          }
        });
  }

  Future<void> _cancelQueue() async {
    final archive = _archiveLibrary;
    if (archive == null || _isCancellingQueue) return;
    setState(() {
      _isCancellingQueue = true;
      _pauseQueue = true;
      _autoQueuePending = false;
      _queueError = null;
      _jobsNotifier.value = List.of(_jobs);
    });
    try {
      final jobs = await archive.loadTranscriptionJobs();
      final unfinished = [
        for (final job in jobs)
          if (job.status == TranscriptionJobStatus.waiting ||
              job.status == TranscriptionJobStatus.running)
            job.id,
      ];
      _queueCancellation?.cancel();
      await _queueTask;
      await archive.removeUnfinishedTranscriptionJobs(unfinished);
      await _reloadJobs(archive);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.queueFailed('$error')),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCancellingQueue = false;
          _pauseQueue = false;
        });
        if (_autoQueuePending) _startQueue();
      }
    }
  }

  Future<void> _runQueue() async {
    final archive = _archiveLibrary!;
    final cancellation = _queueCancellation!;
    final modelStore = WhisperModelStore(_modelDirectory!);
    final modelMissingMessage = AppLocalizations.of(context)!.modelMissing;
    final openAiNeedsCheckMessage = AppLocalizations.of(context)!
        .openAiNeedsCheck;
    try {
      final settings = await TranscriptionSettingsStore(_supportDirectory!)
          .load();
      // The GPU processes one file at a time with the model kept loaded.
      final runtimes = RuntimeManager(_supportDirectory!);
      final gpuSelected = await runtimes.gpuSelected();
      final gpu = gpuSelected && await runtimes.verifyGpuRuntime();
      if (gpuSelected && !gpu && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.gpuDamaged)),
        );
      }
      final workers = gpu
          ? 1
          : settings.workerCount(Platform.numberOfProcessors);
      Future<RuntimePaths>? runtime;
      WhisperServerEngine? server;
      var gpuWarned = false;
      Future<void> lastUpdate = Future<void>.value();
      Future<void> updateJobs() {
        lastUpdate = lastUpdate.then((_) => _reloadJobs(archive));
        return lastUpdate;
      }

      final validating = <String, Future<bool>>{};
      final queue = TranscriptionQueue(
        archive: archive,
        concurrency: workers,
        shouldContinue: () => mounted && !_pauseQueue,
        onChanged: updateJobs,
        transcribe: (job) async {
          if (mounted) {
            _queueProgress.value = {..._queueProgress.value, job.id: null};
          }
          try {
            cancellation.throwIfCancelled();
            if (job.model == OpenAiTranscription.model) {
              final online = await _transcribeOnline(
                job.audioPath,
                job.language,
                openAiNeedsCheckMessage,
                cancellation: cancellation,
              );
              return QueueTranscriptionResult(
                engine: 'openai',
                text: online.transcript.text,
                detectedLanguage: online.transcript.detectedLanguage,
                estimatedUsd: online.estimatedUsd,
              );
            }
            final model = whisperModels.where((model) => model.id == job.model);
            if (model.isEmpty) {
              throw StateError('$modelMissingMessage (${job.model})');
            }
            final check = validating.putIfAbsent(
              job.model,
              () => modelStore.isValid(model.first),
            );
            bool valid;
            try {
              valid = await check;
            } finally {
              if (identical(validating[job.model], check)) {
                validating.remove(job.model);
              }
            }
            if (!valid) throw StateError('$modelMissingMessage (${job.model})');
            final paths = await (runtime ??= RuntimeManager(_supportDirectory!)
                .ensureInstalled((_, _) {})
                .then((paths) {
                  _warnIfVadMissing(paths);
                  return paths;
                }));
            final serverPath = paths.whisperServer;
            final TranscriptionEngine engine =
                serverPath != null && workers == 1
                ? server ??= WhisperServerEngine(
                    executable: serverPath,
                    ffmpeg: paths.ffmpeg,
                    vadModel: paths.vadModel,
                    threads: math.min(
                      8,
                      settings.threadBudget(Platform.numberOfProcessors),
                    ),
                    fallback: () => _cpuEngine(settings, paths.vadModel),
                    onFallback: (error) {
                      if (gpuWarned || !mounted) return;
                      gpuWarned = true;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            AppLocalizations.of(context)!.gpuFallback('$error'),
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      );
                    },
                  )
                : WhisperCppEngine(
                    executable: paths.whisper,
                    ffmpeg: paths.ffmpeg,
                    vadModel: paths.vadModel,
                    threads: settings.threadsPerWorker(
                      Platform.numberOfProcessors,
                    ),
                  );
            String? detected;
            final result = await engine.transcribe(
              audioPath: job.audioPath,
              modelPath: modelStore.fileFor(model.first).path,
              language: job.language,
              cancellation: cancellation,
              onDetectedLanguage: (language) => detected = language,
              onProgress: (progress) {
                if (mounted) {
                  _queueProgress.value = {
                    ..._queueProgress.value,
                    job.id: progress,
                  };
                }
              },
            );
            return QueueTranscriptionResult(
              engine: engine.id,
              text: result.text,
              segments: result.segments,
              detectedLanguage: detected,
            );
          } catch (_) {
            // A killed process or closed client surfaces as an ordinary error.
            cancellation.throwIfCancelled();
            rethrow;
          } finally {
            if (mounted) {
              final progress = Map<int, double?>.of(_queueProgress.value)
                ..remove(job.id);
              _queueProgress.value = progress;
            }
          }
        },
      );
      try {
        await queue.run();
      } finally {
        await server?.dispose();
      }
      if (mounted) {
        await archive.removeCompletedTranscriptionJobs();
        await updateJobs();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _queueError = error;
          _jobsNotifier.value = List.of(_jobs);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.queueFailed('$error')),
          ),
        );
      }
    }
  }

  Future<bool> _openAiAvailable() async {
    try {
      return await OpenAiCredentials().verified;
    } catch (_) {
      return false;
    }
  }

  Future<({OpenAiTranscript transcript, double estimatedUsd})>
  _transcribeOnline(
    String audioPath,
    String language,
    String needsCheckMessage, {
    TranscriptionCancellation? cancellation,
  }) async {
    final credentials = OpenAiCredentials();
    final key = await credentials.verified ? await credentials.readKey() : null;
    if (key == null) throw StateError(needsCheckMessage);
    final client = OpenAiTranscription();
    if (cancellation != null) {
      unawaited(cancellation.whenCancelled.then((_) => client.close()));
    }
    try {
      cancellation?.throwIfCancelled();
      final transcript = await client.transcribe(
        audioPath: audioPath,
        key: key,
        language: language,
      );
      final seconds =
          transcript.billedSeconds ??
          ((await File(audioPath).length()) - 44) / 32000;
      return (
        transcript: transcript,
        estimatedUsd: OpenAiTranscription.estimatedCost(
          seconds.clamp(0, double.infinity),
        ),
      );
    } finally {
      client.close();
    }
  }

  void _warnIfVadMissing(RuntimePaths paths) {
    final error = paths.vadError;
    if (error == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          AppLocalizations.of(context)!.vadUnavailable('$error'),
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  Future<WhisperCppEngine> _cpuEngine(
    TranscriptionSettings settings,
    String? vadModel,
  ) async {
    final runtimes = RuntimeManager(_supportDirectory!);
    final overrides = await runtimes.loadOverrides();
    final whisper =
        overrides.whisper ??
        await runtimes.install(whisperRuntimePackage, (_) {});
    final ffmpeg =
        overrides.ffmpeg ??
        await runtimes.install(ffmpegRuntimePackage, (_) {});
    return WhisperCppEngine(
      executable: whisper,
      ffmpeg: ffmpeg,
      vadModel: vadModel,
      threads: settings.threadBudget(Platform.numberOfProcessors),
    );
  }

  Future<void> _reloadJobs(ArchiveLibrary archive) async {
    final revision = ++_queueReloadRevision;
    final jobs = await archive.loadTranscriptionJobs();
    final paths = await archive.transcriptPaths();
    if (mounted && revision == _queueReloadRevision) {
      setState(() {
        _jobs = jobs;
        _jobsNotifier.value = jobs;
        _transcriptPaths
          ..clear()
          ..addAll(paths);
      });
    }
  }

  void _pauseProcessingQueue() {
    setState(() {
      _pauseQueue = true;
      _jobsNotifier.value = List.of(_jobs);
    });
  }

  Future<void> _showQueue() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => ValueListenableBuilder<List<TranscriptionJob>>(
        valueListenable: _jobsNotifier,
        builder: (context, jobs, _) {
          final strings = AppLocalizations.of(context)!;
          final pending = jobs
              .where(
                (job) =>
                    job.status == TranscriptionJobStatus.waiting ||
                    job.status == TranscriptionJobStatus.running,
              )
              .toList();
          final history = jobs
              .where(
                (job) =>
                    job.status == TranscriptionJobStatus.completed ||
                    job.status == TranscriptionJobStatus.failed,
              )
              .toList();
          Future<void> changeJob(
            TranscriptionJob job, {
            required bool retry,
          }) async {
            try {
              final archive = _archiveLibrary!;
              if (retry) {
                await archive.retryTranscriptionJob(job.id);
              } else {
                await archive.removeTranscriptionJob(job.id);
              }
              await _reloadJobs(archive);
            } catch (error) {
              if (dialogContext.mounted) {
                await showDialog<void>(
                  context: dialogContext,
                  builder: (context) => AlertDialog(
                    content: Text(strings.queueFailed('$error')),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(strings.close),
                      ),
                    ],
                  ),
                );
              }
            }
          }

          Widget jobTile(TranscriptionJob job) {
            final status = switch (job.status) {
              TranscriptionJobStatus.waiting => strings.jobWaiting,
              TranscriptionJobStatus.running => strings.jobRunning,
              TranscriptionJobStatus.completed => strings.jobCompleted,
              TranscriptionJobStatus.failed => strings.jobFailed,
            };
            return ValueListenableBuilder<Map<int, double?>>(
              valueListenable: _queueProgress,
              builder: (context, progressByJob, _) {
                final progress = progressByJob[job.id];
                return ListTile(
                  title: Text(job.audioPath),
                  subtitle: Text(
                    '${job.model} / ${job.language} · $status'
                    '${job.status == TranscriptionJobStatus.running && progress != null ? ' (${(progress * 100).round()}%)' : ''}'
                    '${job.error == null ? '' : '\n${job.error}'}',
                  ),
                  isThreeLine: job.error != null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (job.status == TranscriptionJobStatus.failed)
                        IconButton(
                          tooltip: strings.retryJob,
                          onPressed: () => changeJob(job, retry: true),
                          icon: const Icon(Icons.refresh),
                        ),
                      IconButton(
                        tooltip: strings.removeJob,
                        onPressed: job.status == TranscriptionJobStatus.running
                            ? null
                            : () => changeJob(job, retry: false),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                );
              },
            );
          }

          return AlertDialog(
            title: Text(strings.processingQueue),
            content: SizedBox(
              width: 650,
              height: 400,
              child: Column(
                children: [
                  Text(_queueSummary(strings, jobs)),
                  Text(strings.queueFileSafetyNote),
                  if (_queueError != null)
                    Text(
                      strings.queueFailed('$_queueError'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: jobs.length + 2,
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return ListTile(
                            title: Text(strings.queuePending(pending.length)),
                          );
                        }
                        if (index <= pending.length) {
                          return jobTile(pending[index - 1]);
                        }
                        if (index == pending.length + 1) {
                          return ListTile(
                            title: Text(strings.queueHistory(history.length)),
                          );
                        }
                        return jobTile(history[index - pending.length - 2]);
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              if (_isQueueRunning)
                TextButton(
                  onPressed: _pauseQueue ? null : _pauseProcessingQueue,
                  child: Text(
                    _pauseQueue ? strings.pausingQueue : strings.pauseQueue,
                  ),
                )
              else
                FilledButton(
                  onPressed:
                      pending.any(
                            (job) =>
                                job.status == TranscriptionJobStatus.waiting,
                          ) &&
                          _transcribingPath == null &&
                          !_isPreparingQueue &&
                          !_isCancellingQueue
                      ? _startQueue
                      : null,
                  child: Text(strings.resumeQueue),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(strings.close),
              ),
            ],
          );
        },
      ),
    );
  }

  String _queueSummary(AppLocalizations strings, List<TranscriptionJob> jobs) {
    int count(TranscriptionJobStatus status) =>
        jobs.where((job) => job.status == status).length;
    final completed = count(TranscriptionJobStatus.completed);
    final failed = count(TranscriptionJobStatus.failed);
    return strings.queueSummary(
      completed + failed,
      jobs.length,
      _queuePercent(strings, completed + failed, jobs.length),
      completed,
      failed,
      count(TranscriptionJobStatus.running),
      count(TranscriptionJobStatus.waiting),
    );
  }

  String _queuePercent(AppLocalizations strings, int processed, int total) =>
      NumberFormat.decimalPatternDigits(
        locale: strings.localeName,
        decimalDigits: 2,
      ).format(total == 0 ? 0 : processed * 100 / total);

  Future<void> _importAudio() async {
    setState(() => _isImporting = true);

    try {
      final selectedFiles = await openFiles(
        acceptedTypeGroups: [
          XTypeGroup(
            label: AppLocalizations.of(context)!.audioFiles,
            extensions: _audioTypes,
          ),
        ],
      );
      if (selectedFiles.isEmpty) return;
      final library = _archiveLibrary;
      if (library == null) throw StateError('Library is not ready');
      final existingPaths = _individualFiles.map(libraryPathKey).toSet();
      final importedPaths = <String>[];
      var failedFiles = 0;

      for (final file in selectedFiles) {
        final key = libraryPathKey(file.path);
        if (existingPaths.contains(key)) {
          continue;
        }

        try {
          await _recordingFor(File(file.path));
          importedPaths.add(file.path);
          existingPaths.add(key);
        } on FileSystemException {
          failedFiles++;
        }
      }

      if (importedPaths.isNotEmpty) {
        await library.addIndividualFiles(importedPaths);
        if (!mounted) return;
        setState(() {
          _individualFiles.addAll(importedPaths);
          _libraryRevision++;
          _showOnlyFolder(p.dirname(importedPaths.first));
        });
        await _refreshFolders();
      }
      if (!mounted) return;
      if (failedFiles > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.filesFailed(failedFiles),
            ),
          ),
        );
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.importFailed('$error')),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  Future<void> _recoverAudio() async {
    final strings = AppLocalizations.of(context)!;
    final selected = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(label: strings.audioFiles, extensions: ['wav']),
      ],
    );
    if (selected == null || !mounted) return;
    await _recoverSelectedAudio(selected.path);
  }

  Future<void> _recoverSelectedAudio(String path) async {
    final strings = AppLocalizations.of(context)!;
    setState(() => _isImporting = true);
    try {
      final recovered = await recoverWavRecording(File(path));
      if (recovered == null) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(strings.recoveryNotNeeded)));
        }
        return;
      }
      final library = _archiveLibrary;
      if (library == null) throw StateError('Library is not ready');
      await library.addIndividualFiles([recovered.path]);
      if (!mounted) return;
      setState(() {
        _individualFiles.add(recovered.path);
        _libraryRevision++;
        _showOnlyFolder(p.dirname(recovered.path));
      });
      await _refreshFolders();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.recoverySaved(recovered.path))),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.recoveryFailed('$error'))),
        );
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _showAboutDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => const _VoiceTraceAboutDialog(),
    );
  }

  void _setThemeMode(ThemeMode value) {
    widget.onThemeChanged(value);
    final archive = _archiveLibrary;
    if (archive == null) return;
    archive
        .saveSetting('theme', value == ThemeMode.dark ? 'dark' : 'light')
        .catchError((Object error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  AppLocalizations.of(context)!.settingsSaveFailed('$error'),
                ),
              ),
            );
          }
        });
  }

  Future<void> _showSettings() => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _SettingsDialog(
      themeMode: widget.themeMode,
      locale: widget.locale,
      onThemeChanged: _setThemeMode,
      onLocaleChanged: widget.onLocaleChanged,
      settingsDirectory: _supportDirectory,
      archive: _archiveLibrary,
      recordingDirectory: _recordingDirectory,
      defaultRecordingDirectory: _archiveLibrary == null
          ? null
          : Directory(
              '${_archiveLibrary!.directory.path}${Platform.pathSeparator}Recordings',
            ),
      onRecordingDirectoryChanged: _setRecordingDirectory,
      recordingActive: _activeRecording != null || _activeVarRecording != null,
    ),
  );

  Future<void> _setRecordingDirectory(Directory? selected) async {
    if (_activeRecording != null || _activeVarRecording != null) {
      throw StateError('Stop recording before changing its folder.');
    }
    final archive = _archiveLibrary;
    final support = _supportDirectory;
    if (archive == null || support == null) return;
    final defaultDirectory = Directory(
      '${archive.directory.path}${Platform.pathSeparator}Recordings',
    );
    final directory = selected ?? defaultDirectory;
    final folders = {..._folders, directory.path}.toList();
    await directory.create(recursive: true);
    await archive.saveFolders(folders);
    await RecordingDirectoryPreference(
      support,
      defaultDirectory,
    ).save(selected);
    if (!mounted) return;
    setState(() {
      _recordingDirectory = directory;
      _folders
        ..clear()
        ..addAll(folders);
    });
    await _refreshFolders();
  }

  Future<List<String>> _installedRecordingModels() async {
    final directory = _modelDirectory;
    if (directory == null) return [];
    final store = WhisperModelStore(directory);
    final installed = <String>[];
    for (final model in whisperModels) {
      if (await store.fileFor(model).exists()) installed.add(model.id);
    }
    return installed;
  }

  Future<void> _showNormalRecordingSetup() async {
    final directory = _recordingDirectory;
    final archive = _archiveLibrary;
    if (directory == null || archive == null) return;
    final defaultDirectory = recordingModeDirectory(
      directory,
      voiceActivated: false,
    );
    final offlineModels = await _installedRecordingModels();
    final onlineAvailable = await OpenAiCredentials().verified;
    if (!mounted) return;
    final profile = await showDialog<RecordingProfile>(
      context: context,
      builder: (context) => RecordingSetupDialog(
        offlineModelName: _whisperSelection?.model.id,
        offlineModels: offlineModels,
        onlineAvailable: onlineAvailable,
        initialProfile:
            _savedNormalProfile ??
            RecordingProfile(
              directory: defaultDirectory.path,
              namePattern: RecordingProfile.defaultPattern,
            ),
        defaultDirectory: defaultDirectory,
      ),
    );
    if (profile != null && mounted) {
      await _startRecording(profile, saveProfile: true);
    }
  }

  Future<void> _showVarRecordingSetup() async {
    final directory = _recordingDirectory;
    final archive = _archiveLibrary;
    if (directory == null || archive == null) return;
    final defaultDirectory = recordingModeDirectory(
      directory,
      voiceActivated: true,
    );
    final offlineModels = await _installedRecordingModels();
    final onlineAvailable = await OpenAiCredentials().verified;
    if (!mounted) return;
    final profile = await showDialog<VarProfile>(
      context: context,
      builder: (context) => RecordingSetupDialog(
        voiceActivated: true,
        offlineModelName: _whisperSelection?.model.id,
        offlineModels: offlineModels,
        onlineAvailable: onlineAvailable,
        initialProfile:
            _savedVarProfile ??
            VarProfile(
              directory: defaultDirectory.path,
              namePattern: 'VAR-[YYYY-MM-DD]_[HH-MM-SS]_[00001]',
            ),
        defaultDirectory: defaultDirectory,
      ),
    );
    if (profile != null && mounted) {
      await _startVarRecording(profile);
    }
  }

  String? _autoTranscriptionModel(RecordingProfile profile) {
    if (!profile.autoTranscribe) return null;
    final model = profile.offlineModelId ?? _whisperSelection?.model.id;
    if (model == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.autoTranscribeUnavailable,
          ),
        ),
      );
    }
    return model;
  }

  String _recordingLanguageFor(String? modelId) {
    if (_defaultLanguage == 'auto' || modelId == null) {
      return _defaultLanguage;
    }
    final models = whisperModels.where((model) => model.id == modelId);
    return models.isNotEmpty && models.first.supportsLanguage(_defaultLanguage)
        ? _defaultLanguage
        : 'auto';
  }

  LiveTranscriptionSession? _createLiveSession(
    String? modelId,
    String language,
  ) {
    _livePreview.value = const LiveTranscriptPreview();
    final models = whisperModels.where((model) => model.id == modelId);
    final modelDirectory = _modelDirectory;
    final support = _supportDirectory;
    if (models.isEmpty || modelDirectory == null || support == null) {
      return null;
    }
    final model = models.first;
    final store = WhisperModelStore(modelDirectory);
    final missingModelMessage = AppLocalizations.of(context)!.modelMissing;
    Future<RuntimePaths>? runtime;
    return LiveTranscriptionSession(
      onUpdate: (preview) {
        if (mounted) _livePreview.value = preview;
      },
      transcribe: (pcm) async {
        if (!await store.isValid(model)) {
          throw StateError(missingModelMessage);
        }
        final paths = await (runtime ??= RuntimeManager(support)
            .ensureInstalled((_, _) {}));
        final settings = await TranscriptionSettingsStore(support).load();
        final engine = WhisperCppEngine(
          executable: paths.whisper,
          ffmpeg: paths.ffmpeg,
          vadModel: paths.vadModel,
          threads: settings.threadBudget(Platform.numberOfProcessors),
        );
        return transcribePcmWindow(
          pcm,
          engine: engine,
          modelPath: store.fileFor(model).path,
          language: language,
        );
      },
    );
  }

  void _addLivePcm(Uint8List bytes) {
    try {
      _liveSession?.add(bytes);
    } catch (error) {
      _liveSession?.close();
      _liveSession = null;
      if (mounted) _livePreview.value = LiveTranscriptPreview(error: error);
    }
  }

  Future<void> _saveLiveTranscript(
    String? audioPath,
    String? model,
    String? language,
  ) async {
    final text = _livePreview.value.text.trim();
    final archive = _archiveLibrary;
    if (audioPath == null || text.isEmpty || archive == null) return;
    try {
      await saveLiveRecordingTranscript(
        archive,
        audioPath: audioPath,
        model: model ?? '',
        text: text,
        language: language,
      );
      _indexDirty = true;
      if (mounted) setState(() => _transcriptPaths.add(audioPath));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.saveTranscriptFailed('$error'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _startVarRecording(VarProfile profile) async {
    if (_recordingBusy ||
        _activeRecording != null ||
        _activeVarRecording != null) {
      return;
    }
    setState(() => _recordingBusy = true);
    final openAiNeedsCheckMessage = AppLocalizations.of(context)!
        .openAiNeedsCheck;
    try {
      final archive = _archiveLibrary;
      if (archive == null) return;
      if (profile.onlineTranscribe && !await OpenAiCredentials().verified) {
        throw StateError(openAiNeedsCheckMessage);
      }
      final transcriptionModel = _autoTranscriptionModel(profile);
      final liveModel = profile.liveTranscribe
          ? profile.offlineModelId ?? _whisperSelection?.model.id
          : null;
      final liveLanguage = _recordingLanguageFor(liveModel);
      final folders = {..._folders, profile.directory}.toList();
      await archive.saveFolders(folders);
      if (mounted) {
        setState(() {
          _folders
            ..clear()
            ..addAll(folders);
        });
      }
      late final VoiceActivatedRecording session;
      session = VoiceActivatedRecording(
        profile,
        onPcm: _liveWaveform.addPcm,
        onRecordedPcm: _addLivePcm,
        onSegmentChanged: () {
          if (!mounted || _activeVarRecording != session) return;
          final wasWriting = _activeRecordingPath != null;
          if (session.currentPath != null) {
            _varLiveTranscriptAudioPath ??= session.currentPath;
            _liveWaveform.startSegment(session.segmentCount);
          } else if (wasWriting) {
            _liveWaveform.endSegment();
          }
          setState(() => _activeRecordingPath = session.currentPath);
          if (wasWriting && session.currentPath == null) {
            _liveSession?.endSegment();
            unawaited(_refreshFolders());
            final model = _recordingTranscriptionModel;
            final language = _recordingTranscriptionLanguage;
            final path = session.lastSegmentPath;
            if (session.unexpectedStop == null &&
                path != null &&
                language != null &&
                (model != null || _recordingOnlineTranscribe)) {
              _enqueueClosedRecording(
                path,
                model,
                language,
                online: _recordingOnlineTranscribe,
              );
            }
          }
        },
        onUnexpectedStop: (_) {
          if (mounted && !_recordingBusy && _activeVarRecording == session) {
            unawaited(_stopVarRecording());
          }
        },
      );
      try {
        _liveWaveform.reset();
        _varLiveTranscriptAudioPath = null;
        _liveSession = _createLiveSession(liveModel, liveLanguage);
        await session.start();
        _varLiveTranscriptAudioPath ??= session.currentPath;
        if (!mounted) {
          await session.dispose();
          return;
        }
        setState(() {
          _activeVarRecording = session;
          _varThreshold = profile.threshold;
          _varSilenceSeconds = profile.silenceSeconds;
          _activeRecordingPath = session.currentPath;
          _activeMicrophoneName = profile.microphoneName;
          _activeMicrophoneId = profile.microphoneId;
          _recordingStartedAt = DateTime.now();
          _recordingTranscriptionModel = transcriptionModel;
          _recordingOnlineTranscribe = profile.onlineTranscribe;
          _recordingLiveTranscriptionModel = liveModel;
          _recordingLiveTranscriptionLanguage = liveLanguage;
          _recordingTranscriptionLanguage = _recordingLanguageFor(
            transcriptionModel,
          );
        });
      } catch (_) {
        _liveSession?.close();
        _liveSession = null;
        await session.dispose();
        rethrow;
      }
      try {
        await archive.saveSetting('var_recording_profile', profile.encode());
        if (mounted) setState(() => _savedVarProfile = profile);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.profileSaveFailed('$error'),
              ),
            ),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.recordingFailed('$error'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _recordingBusy = false);
        if (_activeVarRecording?.unexpectedStop != null) {
          unawaited(_stopVarRecording());
        } else if (_activeVarRecording != null) {
          unawaited(_showActiveRecordingDialog());
        }
      }
    }
  }

  Future<bool> _stopVarRecording() async {
    final active = _activeVarRecording;
    if (_recordingBusy || active == null) return false;
    setState(() => _recordingBusy = true);
    try {
      try {
        await active.stop();
        await _saveLiveTranscript(
          _varLiveTranscriptAudioPath,
          _recordingLiveTranscriptionModel,
          _recordingLiveTranscriptionLanguage,
        );
      } finally {
        _liveSession?.close();
        _liveSession = null;
        _varLiveTranscriptAudioPath = null;
        _activeRecordingPath = null;
        _activeMicrophoneName = null;
        _activeMicrophoneId = null;
        _recordingStartedAt = null;
        _recordingTranscriptionModel = null;
        _recordingOnlineTranscribe = false;
        _recordingLiveTranscriptionModel = null;
        _recordingLiveTranscriptionLanguage = null;
        _recordingTranscriptionLanguage = null;
        try {
          await active.dispose();
          _activeVarRecording = null;
          _dismissRecordingDialog();
        } finally {
          await _refreshFolders();
        }
      }
      if (active.unexpectedStop != null && mounted) {
        final stop = active.unexpectedStop!;
        final strings = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              stop.reason == RecordStopReason.routeChange
                  ? strings.microphoneDisconnected
                  : strings.recordingFailed(stop.error ?? stop.reason.name),
            ),
          ),
        );
      }
      return true;
    } catch (error) {
      if (mounted) {
        final strings = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              active.unexpectedStop?.reason == RecordStopReason.routeChange
                  ? strings.microphoneDisconnected
                  : strings.recordingFailed('$error'),
            ),
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _recordingBusy = false);
    }
  }

  void _updateVarThreshold(double value) {
    final active = _activeVarRecording;
    if (active == null) return;
    active.setThreshold(value);
    setState(() => _varThreshold = value);
  }

  void _updateVarSilence(int value) {
    final active = _activeVarRecording;
    if (active == null) return;
    active.setSilenceSeconds(value);
    setState(() => _varSilenceSeconds = value);
  }

  void _saveVarMonitoringSettings() {
    final active = _activeVarRecording;
    final archive = _archiveLibrary;
    if (active == null || archive == null) return;
    final previous = _savedVarProfile ?? active.profile;
    final profile = VarProfile(
      directory: previous.directory,
      namePattern: previous.namePattern,
      microphoneId: previous.microphoneId,
      microphoneName: previous.microphoneName,
      autoTranscribe: previous.autoTranscribe,
      liveTranscribe: previous.liveTranscribe,
      offlineModelId: previous.offlineModelId,
      onlineTranscribe: previous.onlineTranscribe,
      threshold: _varThreshold,
      prebufferMilliseconds: previous.prebufferMilliseconds,
      silenceSeconds: _varSilenceSeconds,
    );
    _varSettingsSave = _varSettingsSave.then((_) async {
      try {
        await archive.saveSetting('var_recording_profile', profile.encode());
        if (mounted) setState(() => _savedVarProfile = profile);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.profileSaveFailed('$error'),
              ),
            ),
          );
        }
      }
    });
  }

  Future<void> _switchRecordingMicrophone(InputDevice? device) async {
    final normal = _activeRecording;
    final voiceActivated = _activeVarRecording;
    if (_recordingBusy || (normal == null && voiceActivated == null)) {
      throw StateError('Recording is not active.');
    }
    setState(() => _recordingBusy = true);
    try {
      if (normal != null) {
        await normal.switchMicrophone(device);
      } else {
        await voiceActivated!.switchMicrophone(device);
      }
      if (!mounted) return;
      setState(() {
        _activeMicrophoneId = device?.id;
        _activeMicrophoneName = device?.label;
      });
      final archive = _archiveLibrary;
      if (archive == null) return;
      final RecordingProfile profile;
      final String key;
      if (normal != null) {
        final previous = _activeNormalProfile ?? _savedNormalProfile!;
        profile = RecordingProfile(
          directory: previous.directory,
          namePattern: previous.namePattern,
          microphoneId: device?.id,
          microphoneName: device?.label,
          autoTranscribe: previous.autoTranscribe,
          liveTranscribe: previous.liveTranscribe,
          offlineModelId: previous.offlineModelId,
          onlineTranscribe: previous.onlineTranscribe,
        );
        key = 'normal_recording_profile';
      } else {
        await _varSettingsSave;
        final previous = _savedVarProfile ?? voiceActivated!.profile;
        profile = VarProfile(
          directory: previous.directory,
          namePattern: previous.namePattern,
          microphoneId: device?.id,
          microphoneName: device?.label,
          autoTranscribe: previous.autoTranscribe,
          liveTranscribe: previous.liveTranscribe,
          offlineModelId: previous.offlineModelId,
          onlineTranscribe: previous.onlineTranscribe,
          threshold: _varThreshold,
          prebufferMilliseconds: previous.prebufferMilliseconds,
          silenceSeconds: _varSilenceSeconds,
        );
        key = 'var_recording_profile';
      }
      try {
        await archive.saveSetting(key, profile.encode());
        if (mounted) {
          setState(() {
            if (normal != null) {
              _savedNormalProfile = profile;
              _activeNormalProfile = profile;
            } else {
              _savedVarProfile = profile as VarProfile;
            }
          });
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.profileSaveFailed('$error'),
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _recordingBusy = false);
        if (normal?.unexpectedStop != null) {
          unawaited(_stopRecording());
        } else if (voiceActivated?.unexpectedStop != null) {
          unawaited(_stopVarRecording());
        }
      }
    }
  }

  Future<bool?> _savedMicrophoneAvailable(RecordingProfile profile) async {
    if (profile.microphoneId == null) return true;
    final recorder = AudioRecorder();
    try {
      final devices = await recorder.listInputDevices();
      if (devices.any((device) => device.id == profile.microphoneId)) {
        return true;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.microphoneFallback(
                profile.microphoneName ?? profile.microphoneId!,
              ),
            ),
          ),
        );
      }
      return false;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.microphoneLoadFailed('$error'),
            ),
          ),
        );
      }
      return null;
    } finally {
      await recorder.dispose();
    }
  }

  Future<void> _quickRecord() async {
    if (_activeRecording != null || _activeVarRecording != null) {
      await _showActiveRecordingDialog();
      return;
    }
    final profile = _savedNormalProfile;
    if (profile == null) {
      await _showNormalRecordingSetup();
      return;
    }
    final available = await _savedMicrophoneAvailable(profile);
    if (available == null || !mounted) return;
    final selectedProfile = available
        ? profile
        : RecordingProfile(
            directory: profile.directory,
            namePattern: profile.namePattern,
            autoTranscribe: profile.autoTranscribe,
            liveTranscribe: profile.liveTranscribe,
            offlineModelId: profile.offlineModelId,
            onlineTranscribe: profile.onlineTranscribe,
          );
    await _startRecording(selectedProfile, saveProfile: !available);
  }

  Future<void> _quickVarRecord() async {
    if (_activeRecording != null || _activeVarRecording != null) {
      await _showActiveRecordingDialog();
      return;
    }
    final profile = _savedVarProfile;
    if (profile == null) {
      await _showVarRecordingSetup();
      return;
    }
    final available = await _savedMicrophoneAvailable(profile);
    if (available == null || !mounted) return;
    await _startVarRecording(
      available
          ? profile
          : VarProfile(
              directory: profile.directory,
              namePattern: profile.namePattern,
              autoTranscribe: profile.autoTranscribe,
              liveTranscribe: profile.liveTranscribe,
              offlineModelId: profile.offlineModelId,
              onlineTranscribe: profile.onlineTranscribe,
              threshold: profile.threshold,
              prebufferMilliseconds: profile.prebufferMilliseconds,
              silenceSeconds: profile.silenceSeconds,
            ),
    );
  }

  Future<void> _showActiveRecordingDialog() async {
    if (_recordingDialogOpen || !mounted) return;
    final normal = _activeRecording;
    final voiceActivated = _activeVarRecording;
    if (normal == null && voiceActivated == null) return;
    _recordingDialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          _recordingDialogContext = dialogContext;
          return LiveRecordingDialog(
            waveform: _liveWaveform,
            startedAt: _recordingStartedAt ?? DateTime.now(),
            microphoneName: _activeMicrophoneName,
            microphoneId: _activeMicrophoneId,
            onMicrophoneChanged: _switchRecordingMicrophone,
            normalRecording: normal,
            varRecording: voiceActivated,
            offlineTranscriptionModel: _recordingTranscriptionModel,
            onlineTranscriptionModel: _recordingOnlineTranscribe
                ? OpenAiTranscription.model
                : null,
            liveTranscriptionModel: _recordingLiveTranscriptionModel,
            liveTranscriptionEnabled: _recordingLiveTranscriptionModel != null,
            livePreview: _livePreview,
            currentPath: () => _activeRecordingPath,
            recordedDuration: () =>
                normal?.recordedDuration ??
                (voiceActivated?.currentPath == null
                    ? voiceActivated?.lastSegmentDuration
                    : voiceActivated?.currentDuration) ??
                Duration.zero,
            isPaused: () => _recordingPaused,
            isBusy: () => _recordingBusy,
            onStop: normal != null ? _stopRecording : _stopVarRecording,
            onDiscard: normal != null
                ? () => _stopRecording(discard: true)
                : null,
            onPause: _toggleRecordingPause,
            threshold: _varThreshold,
            silenceSeconds: _varSilenceSeconds,
            onThresholdChanged: _updateVarThreshold,
            onSilenceChanged: _updateVarSilence,
            onVarSettingsSaved: _saveVarMonitoringSettings,
          );
        },
      );
    } finally {
      _recordingDialogContext = null;
      _recordingDialogOpen = false;
    }
  }

  void _dismissRecordingDialog() {
    final dialogContext = _recordingDialogContext;
    if (dialogContext != null && dialogContext.mounted) {
      Navigator.of(dialogContext).removeRoute(ModalRoute.of(dialogContext)!);
    }
  }

  Future<void> _startRecording(
    RecordingProfile profile, {
    bool saveProfile = false,
  }) async {
    if (_recordingBusy) return;
    setState(() => _recordingBusy = true);
    final openAiNeedsCheckMessage = AppLocalizations.of(context)!
        .openAiNeedsCheck;
    try {
      if (_activeRecording != null || _activeVarRecording != null) return;
      final archive = _archiveLibrary;
      if (archive == null) return;
      if (profile.onlineTranscribe && !await OpenAiCredentials().verified) {
        throw StateError(openAiNeedsCheckMessage);
      }
      final transcriptionModel = _autoTranscriptionModel(profile);
      final liveModel = profile.liveTranscribe
          ? profile.offlineModelId ?? _whisperSelection?.model.id
          : null;
      final liveLanguage = _recordingLanguageFor(liveModel);
      final folders = {..._folders, profile.directory}.toList();
      await archive.saveFolders(folders);
      if (mounted) {
        setState(() {
          _folders
            ..clear()
            ..addAll(folders);
        });
      }
      late final WavRecording recording;
      recording = WavRecording(
        Directory(profile.directory),
        namePattern: profile.namePattern,
        microphoneId: profile.microphoneId,
        onPcm: (bytes) {
          _liveWaveform.addPcm(bytes);
          _addLivePcm(bytes);
        },
        onUnexpectedStop: (_) {
          if (mounted && !_recordingBusy && _activeRecording == recording) {
            unawaited(_stopRecording());
          }
        },
      );
      try {
        _liveWaveform.reset();
        _liveSession = _createLiveSession(liveModel, liveLanguage);
        final file = await recording.start();
        if (!mounted) {
          await recording.dispose();
          return;
        }
        setState(() {
          _activeRecording = recording;
          _activeNormalProfile = profile;
          _activeRecordingPath = file.path;
          _activeMicrophoneName = profile.microphoneName;
          _activeMicrophoneId = profile.microphoneId;
          _recordingStartedAt = DateTime.now();
          _recordingPaused = false;
          _recordingTranscriptionModel = transcriptionModel;
          _recordingOnlineTranscribe = profile.onlineTranscribe;
          _recordingLiveTranscriptionModel = liveModel;
          _recordingLiveTranscriptionLanguage = liveLanguage;
          _recordingTranscriptionLanguage = _recordingLanguageFor(
            transcriptionModel,
          );
        });
      } catch (_) {
        _liveSession?.close();
        _liveSession = null;
        await recording.dispose();
        rethrow;
      }
      if (saveProfile) {
        try {
          await archive.saveSetting(
            'normal_recording_profile',
            profile.encode(),
          );
          if (mounted) setState(() => _savedNormalProfile = profile);
        } catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  AppLocalizations.of(context)!.profileSaveFailed('$error'),
                ),
              ),
            );
          }
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.recordingFailed('$error'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _recordingBusy = false);
        if (_activeRecording?.unexpectedStop != null) {
          unawaited(_stopRecording());
        } else if (_activeRecording != null) {
          unawaited(_showActiveRecordingDialog());
        }
      }
    }
  }

  Future<void> _toggleRecordingPause() async {
    final active = _activeRecording;
    if (active == null || _recordingBusy) return;
    setState(() => _recordingBusy = true);
    try {
      if (_recordingPaused) {
        await active.resume();
        if (mounted) {
          setState(() => _recordingPaused = false);
        }
      } else {
        await active.pause();
        if (mounted) {
          setState(() => _recordingPaused = true);
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.recordingFailed('$error'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _recordingBusy = false);
        if (_activeRecording?.unexpectedStop != null) {
          unawaited(_stopRecording());
        }
      }
    }
  }

  Future<bool> _stopRecording({bool discard = false}) async {
    final active = _activeRecording;
    if (_recordingBusy || active == null) return false;
    final model = _recordingTranscriptionModel;
    final online = _recordingOnlineTranscribe;
    final language = _recordingTranscriptionLanguage;
    File? closedFile;
    setState(() => _recordingBusy = true);
    try {
      try {
        if (discard) {
          await active.discard();
        } else {
          closedFile = await active.stop();
          await _saveLiveTranscript(
            closedFile?.path ?? _activeRecordingPath,
            _recordingLiveTranscriptionModel,
            _recordingLiveTranscriptionLanguage,
          );
        }
      } finally {
        _liveSession?.close();
        _liveSession = null;
        _activeRecordingPath = null;
        _activeMicrophoneName = null;
        _activeMicrophoneId = null;
        _activeNormalProfile = null;
        _recordingStartedAt = null;
        _recordingPaused = false;
        _recordingTranscriptionModel = null;
        _recordingOnlineTranscribe = false;
        _recordingLiveTranscriptionModel = null;
        _recordingLiveTranscriptionLanguage = null;
        _recordingTranscriptionLanguage = null;
        try {
          await active.dispose();
          _activeRecording = null;
          _dismissRecordingDialog();
        } finally {
          await _refreshFolders();
        }
      }
      if (closedFile != null &&
          active.unexpectedStop == null &&
          (model != null || online) &&
          language != null) {
        _enqueueClosedRecording(
          closedFile.path,
          model,
          language,
          online: online,
        );
      }
      if (active.unexpectedStop != null && mounted) {
        final stop = active.unexpectedStop!;
        final strings = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              stop.reason == RecordStopReason.routeChange
                  ? strings.microphoneDisconnected
                  : strings.recordingFailed(stop.error ?? stop.reason.name),
            ),
          ),
        );
      }
      return true;
    } catch (error) {
      if (mounted) {
        final strings = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              active.unexpectedStop?.reason == RecordStopReason.routeChange
                  ? strings.microphoneDisconnected
                  : strings.recordingFailed('$error'),
            ),
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _recordingBusy = false);
    }
  }

  String _extensionOf(String fileName) {
    final separator = fileName.lastIndexOf('.');
    if (separator < 0 || separator == fileName.length - 1) {
      return 'AUDIO';
    }
    return fileName.substring(separator + 1).toUpperCase();
  }

  Future<void> _removeFromLibrary(ImportedAudio recording) async {
    try {
      final library = _archiveLibrary;
      if (library == null) throw StateError('Library is not ready');
      final matching = _individualFiles
          .where(
            (path) => libraryPathKey(path) == libraryPathKey(recording.path),
          )
          .toList();
      for (final path in matching) {
        await library.removeIndividualFile(path);
      }
      if (!mounted) return;
      setState(() {
        _individualFiles.removeWhere(matching.contains);
        _libraryRevision++;
      });
      await _refreshFolders();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.removeFileFailed('$error'),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibleRecordings = _visibleRecordings;
    final selectedRecordings = _allRecordings
        .where(
          (recording) =>
              _selectedPaths.contains(libraryPathKey(recording.path)),
        )
        .toList();
    final strings = AppLocalizations.of(context)!;
    final processedJobs = _jobs
        .where(
          (job) =>
              job.status == TranscriptionJobStatus.completed ||
              job.status == TranscriptionJobStatus.failed,
        )
        .length;
    final loading =
        _archiveLibrary != null &&
        (_folders.isNotEmpty || _individualFiles.isNotEmpty) &&
        _loadedRevision != _libraryRevision;
    final canTranscribeBatch =
        (selectedRecordings.isNotEmpty || _selectedFolders.isNotEmpty) &&
        !_isQueueRunning &&
        !_isPreparingQueue &&
        !_isCancellingQueue &&
        _transcribingPath == null;

    return Scaffold(
      body: Row(
        children: [
          _LibrarySidebar(
            width: _sidebarWidth,
            folders: _discoveredFolders,
            addedFolders: _folders,
            selectedFolders: _selectedFolders.keys.toSet(),
            includeSubfolders: _includeSubfolders,
            onToggleSubfolders: () =>
                setState(() => _includeSubfolders = !_includeSubfolders),
            expandedFolders: _expandedFolders,
            onShowLibrary: () => setState(() => _showOnlyFolder(null)),
            onClickFolder: _clickFolder,
            onCheckFolder: _toggleFolderSelection,
            onToggleFolder: (folder) => setState(() {
              final key = libraryPathKey(folder);
              if (!_expandedFolders.add(key)) _expandedFolders.remove(key);
            }),
            onRemoveFolder: _removeFolder,
            onSettings: _showSettings,
            recordingDirectory: _recordingDirectory?.path,
            onRecord: _quickRecord,
            onNormalSettings: _showNormalRecordingSetup,
            onVarRecord: _quickVarRecord,
            onVarSettings: _showVarRecordingSetup,
            onReturnToRecording: _showActiveRecordingDialog,
            activeRecording: _activeRecording,
            activeVarRecording: _activeVarRecording,
            recordingBusy: _recordingBusy,
            libraryReady: _archiveLibrary != null,
          ),
          Semantics(
            label: strings.resizeFolderPane,
            onIncrease: () => setState(() {
              _sidebarWidth = (_sidebarWidth + 20).clamp(_minSidebarWidth, 480);
            }),
            onDecrease: () => setState(() {
              _sidebarWidth = (_sidebarWidth - 20).clamp(_minSidebarWidth, 480);
            }),
            child: Focus(
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                  return KeyEventResult.ignored;
                }
                final delta = event.logicalKey == LogicalKeyboardKey.arrowRight
                    ? 20.0
                    : event.logicalKey == LogicalKeyboardKey.arrowLeft
                    ? -20.0
                    : 0.0;
                if (delta == 0) return KeyEventResult.ignored;
                setState(
                  () => _sidebarWidth = (_sidebarWidth + delta).clamp(
                    _minSidebarWidth,
                    480,
                  ),
                );
                return KeyEventResult.handled;
              },
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (details) => setState(() {
                    _sidebarWidth = (_sidebarWidth + details.delta.dx).clamp(
                      _minSidebarWidth,
                      480,
                    );
                  }),
                  child: const SizedBox(width: 8, height: double.infinity),
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopBar(
                  onImport: _importAudio,
                  onRecover: _recoverAudio,
                  onAddFolder: _addFolder,
                  onSelectModel: _selectModel,
                  onOpenLibrary: _openLibrary,
                  onAbout: () => _showAboutDialog(context),
                  modelName: _whisperSelection?.model.id,
                  defaultLanguage: _defaultLanguage,
                  availableLanguages:
                      _whisperSelection?.model.languages ?? whisperLanguages,
                  onDefaultLanguageChanged: _setDefaultLanguage,
                  isImporting: _isImporting,
                  recordingActive:
                      _activeRecording != null || _activeVarRecording != null,
                  libraryReady: _archiveLibrary != null,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 16, 32, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _LibraryHeader(
                          recordingCount: visibleRecordings.length,
                        ),
                        if (_folderLoadError != null)
                          Text(
                            strings.loadFoldersFailed('$_folderLoadError'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        if (_unavailableFolders.isNotEmpty)
                          Text(
                            strings.unavailableFolders(
                              _unavailableFolders.join(', '),
                            ),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        if (_recoverablePaths.isNotEmpty)
                          Text(
                            strings.recoverableRecordings(
                              _recoverablePaths.length,
                            ),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        const SizedBox(height: 12),
                        if (_selectedFolders.isNotEmpty)
                          Tooltip(
                            message: _selectedFolders.values.join('\n'),
                            child: Text(
                              _selectedFolders.length == 1
                                  ? _selectedFolders.values.single
                                  : strings.selectedFolderList(
                                      _selectedFolders.length,
                                      _selectedFolders.values
                                          .map(p.basename)
                                          .join(', '),
                                    ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: visibleRecordings.isEmpty
                                  ? null
                                  : () => setState(
                                      () => _selectedPaths.addAll(
                                        visibleRecordings.map(
                                          (recording) =>
                                              libraryPathKey(recording.path),
                                        ),
                                      ),
                                    ),
                              icon: const Icon(Icons.select_all),
                              label: Text(strings.selectAllFiles),
                            ),
                            if (_selectedPaths.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: () => setState(_selectedPaths.clear),
                                child: Text(strings.clearSelection),
                              ),
                            ],
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            PopupMenuButton<_BatchScope>(
                              enabled: canTranscribeBatch,
                              onSelected: (scope) {
                                if (scope == _BatchScope.selected) {
                                  _enqueueBatch(
                                    selectedRecordings,
                                    strings.selectedFiles,
                                  );
                                  return;
                                }
                                final recursive =
                                    scope == _BatchScope.subfolders;
                                _enqueueBatch(
                                  _recordingsInSelected(recursive),
                                  _folderScope(recursive),
                                );
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: _BatchScope.selected,
                                  enabled: selectedRecordings.isNotEmpty,
                                  child: Text(
                                    strings.transcribeSelected(
                                      selectedRecordings.length,
                                    ),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _BatchScope.folder,
                                  enabled: _selectedFolders.isNotEmpty,
                                  child: Text(
                                    _selectedFolders.length > 1
                                        ? strings.foldersDirect
                                        : strings.transcribeScopeFolder,
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _BatchScope.subfolders,
                                  enabled: _selectedFolders.isNotEmpty,
                                  child: Text(
                                    _selectedFolders.length > 1
                                        ? strings.foldersRecursive
                                        : strings.transcribeScopeSubfolders,
                                  ),
                                ),
                              ],
                              child: _MenuLabel(
                                label: strings.transcribe,
                                enabled: canTranscribeBatch,
                              ),
                            ),
                            PopupMenuButton<_BatchScope>(
                              enabled:
                                  !_isExportingFolder &&
                                  (_selectedFolders.isNotEmpty ||
                                      selectedRecordings.isNotEmpty),
                              onSelected: (scope) {
                                if (scope == _BatchScope.selected) {
                                  _exportBatch(
                                    selectedRecordings,
                                    strings.selectedFiles,
                                  );
                                  return;
                                }
                                _exportSelectedFolders(
                                  scope == _BatchScope.subfolders,
                                );
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: _BatchScope.selected,
                                  enabled: selectedRecordings.isNotEmpty,
                                  child: Text(
                                    strings.exportSelected(
                                      selectedRecordings.length,
                                    ),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _BatchScope.folder,
                                  enabled: _selectedFolders.isNotEmpty,
                                  child: Text(
                                    _selectedFolders.length > 1
                                        ? strings.foldersDirect
                                        : strings.folderDirect,
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _BatchScope.subfolders,
                                  enabled: _selectedFolders.isNotEmpty,
                                  child: Text(
                                    _selectedFolders.length > 1
                                        ? strings.foldersRecursive
                                        : strings.folderRecursive,
                                  ),
                                ),
                              ],
                              child: _MenuLabel(
                                label: strings.exportFolder,
                                enabled:
                                    !_isExportingFolder &&
                                    (_selectedFolders.isNotEmpty ||
                                        selectedRecordings.isNotEmpty),
                              ),
                            ),
                            PopupMenuButton<_BatchScope>(
                              enabled:
                                  _selectedFolders.isNotEmpty ||
                                  selectedRecordings.isNotEmpty,
                              onSelected: (scope) {
                                if (scope == _BatchScope.selected) {
                                  _deleteTranscripts(
                                    selectedRecordings,
                                    strings.selectedFiles,
                                  );
                                  return;
                                }
                                final recursive =
                                    scope == _BatchScope.subfolders;
                                _deleteTranscripts(
                                  _recordingsInSelected(recursive),
                                  _folderScope(recursive),
                                );
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: _BatchScope.selected,
                                  enabled: selectedRecordings.isNotEmpty,
                                  child: Text(
                                    strings.deleteSelected(
                                      selectedRecordings.length,
                                    ),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _BatchScope.folder,
                                  enabled: _selectedFolders.isNotEmpty,
                                  child: Text(
                                    _selectedFolders.length > 1
                                        ? strings.foldersDirect
                                        : strings.folderDirect,
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _BatchScope.subfolders,
                                  enabled: _selectedFolders.isNotEmpty,
                                  child: Text(
                                    _selectedFolders.length > 1
                                        ? strings.foldersRecursive
                                        : strings.folderRecursive,
                                  ),
                                ),
                              ],
                              child: _MenuLabel(
                                label: strings.deleteTranscripts,
                                enabled:
                                    _selectedFolders.isNotEmpty ||
                                    selectedRecordings.isNotEmpty,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ValueListenableBuilder(
                              valueListenable: _exportProgress,
                              builder: (context, progress, _) =>
                                  progress == null
                                  ? const SizedBox.shrink()
                                  : TextButton.icon(
                                      onPressed: _showExportProgress,
                                      icon: const Icon(
                                        Icons.file_download_outlined,
                                      ),
                                      label: Text(
                                        strings.exportProgressBadge(
                                          progress.done,
                                          progress.total,
                                        ),
                                      ),
                                    ),
                            ),
                            if (_jobs.isNotEmpty)
                              TextButton(
                                onPressed: _showQueue,
                                child: Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(strings.processingQueue),
                                    Text(
                                      strings.queueBadge(
                                        processedJobs,
                                        _jobs.length,
                                        _queuePercent(
                                          strings,
                                          processedJobs,
                                          _jobs.length,
                                        ),
                                        _jobs
                                            .where(
                                              (job) =>
                                                  job.status ==
                                                      TranscriptionJobStatus
                                                          .waiting ||
                                                  job.status ==
                                                      TranscriptionJobStatus
                                                          .running,
                                            )
                                            .length,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (!_isQueueRunning &&
                                _jobs.any(
                                  (job) =>
                                      job.status ==
                                          TranscriptionJobStatus.waiting ||
                                      job.status ==
                                          TranscriptionJobStatus.running,
                                ))
                              TextButton(
                                onPressed:
                                    _transcribingPath == null &&
                                        !_isPreparingQueue &&
                                        !_isCancellingQueue
                                    ? _startQueue
                                    : null,
                                child: Text(strings.resumeQueue),
                              ),
                            if (_isQueueRunning)
                              TextButton(
                                onPressed: _pauseQueue
                                    ? null
                                    : _pauseProcessingQueue,
                                child: Text(
                                  _pauseQueue
                                      ? strings.pausingQueue
                                      : strings.pauseQueue,
                                ),
                              ),
                            if (_jobs.any(
                              (job) =>
                                  job.status ==
                                      TranscriptionJobStatus.waiting ||
                                  job.status == TranscriptionJobStatus.running,
                            ))
                              TextButton(
                                onPressed:
                                    _isCancellingQueue || _isPreparingQueue
                                    ? null
                                    : _cancelQueue,
                                child: Text(strings.cancel),
                              ),
                          ],
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _SearchField(
                                onChanged: (value) =>
                                    setState(() => _searchQuery = value),
                              ),
                            ),
                            IconButton(
                              tooltip: strings.searchTranscripts,
                              onPressed: _archiveLibrary == null
                                  ? null
                                  : _searchTranscripts,
                              icon: const Icon(Icons.text_snippet_outlined),
                            ),
                            const SizedBox(width: 8),
                            TextButton.icon(
                              onPressed: () =>
                                  setState(() => _showFilters = !_showFilters),
                              icon: Badge(
                                isLabelVisible: _filter.isActive,
                                child: const Icon(Icons.filter_list),
                              ),
                              label: Text(strings.filters),
                            ),
                          ],
                        ),
                        Visibility(
                          visible: _showFilters,
                          maintainState: true,
                          child: LibraryFilterPanel(
                            formats:
                                _allRecordings
                                    .map((recording) => recording.extension)
                                    .toSet()
                                    .toList()
                                  ..sort(),
                            onChanged: (filter) =>
                                setState(() => _filter = filter),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_indexProgress case (
                          :final done,
                          :final total,
                        )) ...[
                          Text(strings.indexingFiles(done, total)),
                          LinearProgressIndicator(value: done / total),
                        ] else if (loading && visibleRecordings.isNotEmpty)
                          const LinearProgressIndicator(),
                        Expanded(
                          child: loading && visibleRecordings.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CircularProgressIndicator(),
                                      const SizedBox(height: 12),
                                      Text(strings.loadingFiles),
                                    ],
                                  ),
                                )
                              : visibleRecordings.isEmpty
                              ? _EmptyLibrary(
                                  hasSearchQuery:
                                      _searchQuery.trim().isNotEmpty ||
                                      _filter.isActive,
                                  onImport: _importAudio,
                                )
                              : _RecordingList(
                                  recordings: visibleRecordings,
                                  lengthOf: _lengthOf,
                                  sortColumn: _sortColumn,
                                  sortAscending: _sortAscending,
                                  onSort: _sortBy,
                                  recoverablePaths: _recoverablePaths,
                                  onRecover: (recording) =>
                                      _recoverSelectedAudio(recording.path),
                                  onRemove: _removeFromLibrary,
                                  isFolderRecording: (recording) => _folderKeys
                                      .contains(libraryPathKey(recording.path)),
                                  folderLabel: _folderLabel,
                                  onTranscribe: _transcribe,
                                  onPlay: _showPlayer,
                                  selectedPaths: _selectedPaths,
                                  onSelectionChanged: (recording, selected) =>
                                      setState(() {
                                        final key = libraryPathKey(
                                          recording.path,
                                        );
                                        if (selected) {
                                          _selectedPaths.add(key);
                                        } else {
                                          _selectedPaths.remove(key);
                                        }
                                      }),
                                  onShowTranscripts: _showTranscripts,
                                  transcribingPath: _transcribingPath,
                                  batchBusy:
                                      _isQueueRunning || _isPreparingQueue,
                                  transcriptionProgress: _transcriptionProgress,
                                  queueJobs: _jobs,
                                  queueProgress: _queueProgress,
                                  transcriptPaths: _transcriptPaths,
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

enum _SortColumn { name, format, size, length, added }

List<Duration?> _wavDurations(List<String> paths) =>
    paths.map(wavDuration).toList();

// Top level so that the isolate closure captures only the paths.
Future<List<Duration?>> _wavDurationsInBackground(List<String> paths) =>
    Isolate.run(() => _wavDurations(paths));

enum _ExportConflictAction { skip, rename, overwrite }

enum _BatchScope { selected, folder, subfolders }

class _MenuLabel extends StatelessWidget {
  const _MenuLabel({required this.label, required this.enabled});

  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? null : Theme.of(context).disabledColor;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(color: color)),
          Icon(Icons.arrow_drop_down, color: color),
        ],
      ),
    );
  }
}

class FolderExportDialog extends StatefulWidget {
  const FolderExportDialog({
    super.key,
    required this.scope,
    required this.sources,
    required this.selectedFiles,
    required this.destination,
    required this.pickDirectory,
    this.initialFormat = TranscriptExportFormat.json,
    this.initialMode = BatchVersionMode.latest,
    this.initialCombineVersions = true,
    this.onOptionsConfirmed,
  });

  final String scope;
  final List<BatchExportSource> sources;
  final bool selectedFiles;
  final String destination;
  final Future<String?> Function(String current) pickDirectory;
  final TranscriptExportFormat initialFormat;
  final BatchVersionMode initialMode;
  final bool initialCombineVersions;

  /// Reports the options of a started export, so that they can be remembered.
  final void Function(
    TranscriptExportFormat format,
    BatchVersionMode mode,
    bool combineVersions,
  )?
  onOptionsConfirmed;

  @override
  State<FolderExportDialog> createState() => _FolderExportDialogState();
}

class _FolderExportDialogState extends State<FolderExportDialog> {
  late TranscriptExportFormat _format = widget.initialFormat;
  late BatchVersionMode _mode = widget.initialMode;
  late bool _combineVersions = widget.initialCombineVersions;
  late String _destination = widget.destination;
  final Map<String, int> _chosen = {};

  List<FolderExportItem> get _items {
    final relative = widget.selectedFiles
        ? selectedExportRelativeParents(
            widget.sources.map((source) => source.audioPath).toList(),
          )
        : <String, String>{};
    return [
      for (final source in widget.sources)
        if (source.versions.isEmpty)
          FolderExportItem(
            audioPath: source.audioPath,
            transcript: null,
            loadError: source.error,
          )
        else
          for (final transcript
              in _mode == BatchVersionMode.all
                  ? source.versions
                  : [
                      source.versions[_mode == BatchVersionMode.individual
                          ? (_chosen[source.audioPath] ?? 0)
                          : 0],
                    ])
            FolderExportItem(
              audioPath: source.audioPath,
              transcript: transcript,
              relativeParent: relative[libraryPathKey(source.audioPath)],
            ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final items = _items;
    final noTranscript = items
        .where((item) => item.transcript == null && item.loadError == null)
        .length;
    final noTiming = items
        .where(
          (item) =>
              item.transcript != null && item.transcript!.segments.isEmpty,
        )
        .length;
    final loadFailures = items.where((item) => item.loadError != null).length;
    final eligible =
        items.length -
        noTranscript -
        loadFailures -
        (exportRequiresTiming(_format) ? noTiming : 0);
    final canCombine =
        _mode == BatchVersionMode.all && _format == TranscriptExportFormat.json;
    final combine = canCombine && _combineVersions;
    final outputCount = combine
        ? items
              .where(
                (item) => item.transcript != null && item.loadError == null,
              )
              .map((item) => item.audioPath)
              .toSet()
              .length
        : eligible;
    return AlertDialog(
      title: Text(
        widget.selectedFiles ? strings.batchExportTitle : strings.exportFolder,
      ),
      content: SizedBox(
        width: 650,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.scope),
              Text(strings.exportFileCount(outputCount)),
              if (widget.selectedFiles) Text(strings.batchExportLayout),
              DropdownButtonFormField<BatchVersionMode>(
                initialValue: _mode,
                decoration: InputDecoration(
                  labelText: strings.batchVersionMode,
                ),
                items: [
                  DropdownMenuItem(
                    value: BatchVersionMode.latest,
                    child: Text(strings.batchVersionLatest),
                  ),
                  DropdownMenuItem(
                    value: BatchVersionMode.all,
                    child: Text(strings.batchVersionAll),
                  ),
                  DropdownMenuItem(
                    value: BatchVersionMode.individual,
                    child: Text(strings.batchVersionIndividual),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _mode = value);
                },
              ),
              if (_mode == BatchVersionMode.individual)
                for (final source in widget.sources)
                  if (source.versions.isNotEmpty)
                    DropdownButtonFormField<int>(
                      key: ValueKey(source.audioPath),
                      initialValue: _chosen[source.audioPath] ?? 0,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: source.audioPath),
                      items: [
                        for (var i = 0; i < source.versions.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(
                              'v${source.versions[i].id} — ${source.versions[i].engine} / ${source.versions[i].model} — ${source.versions[i].createdAt}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _chosen[source.audioPath] = value);
                        }
                      },
                    ),
              DropdownButtonFormField<TranscriptExportFormat>(
                initialValue: _format,
                decoration: InputDecoration(labelText: strings.exportFormat),
                items: [
                  for (final format in TranscriptExportFormat.values)
                    DropdownMenuItem(
                      value: format,
                      child: Text(format.name.toUpperCase()),
                    ),
                ],
                onChanged: (format) {
                  if (format != null) setState(() => _format = format);
                },
              ),
              if (canCombine)
                DropdownButtonFormField<bool>(
                  initialValue: _combineVersions,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: strings.exportVersionFiles,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: true,
                      child: Text(strings.exportVersionsCombined),
                    ),
                    DropdownMenuItem(
                      value: false,
                      child: Text(strings.exportVersionsSeparate),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _combineVersions = value);
                    }
                  },
                ),
              Text(strings.folderExportPreflight(noTranscript, noTiming)),
              if (loadFailures > 0)
                Text(strings.batchExportLoadFailures(loadFailures)),
              for (final item in items.where((item) => item.loadError != null))
                SelectableText(
                  '${item.audioPath}: ${strings.folderExportError('${item.loadError}')}',
                ),
              if (eligible == 0) Text(strings.folderExportNoEligible),
              const SizedBox(height: 12),
              Text(strings.exportDestination),
              SelectableText(_destination),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await widget.pickDirectory(_destination);
            if (picked != null && mounted) {
              setState(() => _destination = picked);
            }
          },
          icon: const Icon(Icons.folder_open_outlined),
          label: Text(strings.exportBrowse),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: eligible == 0
              ? null
              : () {
                  widget.onOptionsConfirmed?.call(
                    _format,
                    _mode,
                    _combineVersions,
                  );
                  Navigator.pop(
                    context,
                    BatchExportSelection(
                      format: _format,
                      items: items,
                      destination: _destination,
                      combineVersions: combine,
                    ),
                  );
                },
          child: Text(strings.exportStart),
        ),
      ],
    );
  }
}

typedef ExportProgress = ({int done, int total, bool cancelling});

class ExportProgressDialog extends StatelessWidget {
  const ExportProgressDialog({
    super.key,
    required this.progress,
    required this.onCancel,
  });

  final ValueListenable<ExportProgress?> progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return ValueListenableBuilder(
      valueListenable: progress,
      builder: (context, value, _) {
        final done = value?.done ?? 0;
        final total = value?.total ?? 0;
        final cancelling = value?.cancelling ?? false;
        return AlertDialog(
          title: Text(strings.exportProgressTitle),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: total == 0 ? 0 : done / total),
                const SizedBox(height: 12),
                Text(strings.exportProgressCount(done, total)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: cancelling ? null : onCancel,
              child: Text(strings.exportCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.exportInBackground),
            ),
          ],
        );
      },
    );
  }
}

class TranscriptExportDialog extends StatefulWidget {
  const TranscriptExportDialog({super.key, required this.hasTiming});

  final bool hasTiming;

  @override
  State<TranscriptExportDialog> createState() => _TranscriptExportDialogState();
}

class _TranscriptExportDialogState extends State<TranscriptExportDialog> {
  TranscriptExportFormat _format = TranscriptExportFormat.json;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(strings.exportTranscript),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<TranscriptExportFormat>(
            initialValue: _format,
            decoration: InputDecoration(labelText: strings.exportFormat),
            items: [
              for (final format in TranscriptExportFormat.values)
                DropdownMenuItem(
                  value: format,
                  enabled: widget.hasTiming || !exportRequiresTiming(format),
                  child: Text(format.name.toUpperCase()),
                ),
            ],
            onChanged: (format) {
              if (format != null) setState(() => _format = format);
            },
          ),
          if (!widget.hasTiming) ...[
            const SizedBox(height: 12),
            Text(strings.exportTimingRequired),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _format),
          child: Text(strings.exportChooseLocation),
        ),
      ],
    );
  }
}

String _segmentTime(int milliseconds) {
  final duration = Duration(milliseconds: milliseconds);
  final hours = duration.inHours.toString().padLeft(2, '0');
  final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  final millis = (milliseconds % 1000).toString().padLeft(3, '0');
  return '$hours:$minutes:$seconds.$millis';
}

class _TranscriptContent extends StatelessWidget {
  const _TranscriptContent({required this.text, required this.segments});

  final String text;
  final List<TranscriptSegment> segments;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    if (text.trim().isEmpty) return Text(strings.noSpeechRecognized);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (segments.isEmpty) ...[
          Text(
            strings.noTranscriptTiming,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          SelectableText(text),
        ] else ...[
          Text(
            strings.segmentTimingNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(strings.fullTranscript),
            children: [SelectableText(text)],
          ),
          const SizedBox(height: 8),
          for (final segment in segments)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_segmentTime(segment.startMs)} – ${_segmentTime(segment.endMs)}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  SelectableText(segment.text.trim()),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

String transcriptLanguageLabel(
  AppLocalizations strings,
  String? selected,
  String? detected,
) {
  if (selected == null) return strings.transcriptLanguageUnknown;
  if (selected == 'auto') {
    if (detected == null) return strings.transcriptLanguageAutoUnknown;
    return strings.transcriptLanguageAuto(
      whisperLanguageByCode(detected)?.label ?? detected,
    );
  }
  return strings.transcriptLanguageManual(
    whisperLanguageByCode(selected)?.label ?? selected,
  );
}

class TranscriptionSelection {
  const TranscriptionSelection(
    this.modelIds,
    this.language, {
    this.replacePrevious = true,
  });

  /// Offline model ids, and [OpenAiTranscription.model] for online use.
  final List<String> modelIds;
  final String language;

  /// Overwrite what the same model produced earlier instead of adding a version.
  final bool replacePrevious;
}

class SpeechLanguageDialog extends StatefulWidget {
  const SpeechLanguageDialog({
    super.key,
    required this.model,
    this.models,
    this.initialLanguage = 'auto',
    this.recordingName,
    this.onlineAvailable = false,
    this.initialModelIds = const {},
    this.fileCount = 1,
  }) : assert(model != null || onlineAvailable);

  /// The preselected offline model; null preselects OpenAI.
  final WhisperModel? model;
  final List<WhisperModel>? models;
  final bool onlineAvailable;

  /// Preselected instead of [model] when any of them is still available.
  final Set<String> initialModelIds;
  final int fileCount;
  final String initialLanguage;
  final String? recordingName;

  @override
  State<SpeechLanguageDialog> createState() => _SpeechLanguageDialogState();
}

class DefaultLanguageDialog extends StatefulWidget {
  const DefaultLanguageDialog({
    super.key,
    required this.languages,
    required this.initialLanguage,
  });

  final List<WhisperLanguage> languages;
  final String initialLanguage;

  @override
  State<DefaultLanguageDialog> createState() => _DefaultLanguageDialogState();
}

class _DefaultLanguageDialogState extends State<DefaultLanguageDialog> {
  final _controller = TextEditingController();
  late String _selected = widget.initialLanguage;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _controller.text = _selected == 'auto'
          ? AppLocalizations.of(context)!.automaticDetection
          : whisperLanguageByCode(_selected)?.label ?? '';
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(strings.defaultSpeechLanguage),
      content: SizedBox(
        width: 400,
        child: LanguageDropdown(
          languages: widget.languages,
          label: strings.speechLanguage,
          specialValue: 'auto',
          specialLabel: strings.automaticDetection,
          selected: _selected,
          controller: _controller,
          onSelected: (value) => setState(() => _selected = value),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, child) {
            final label = _selected == 'auto'
                ? strings.automaticDetection
                : whisperLanguageByCode(_selected)?.label;
            return FilledButton(
              onPressed: value.text == label
                  ? () => Navigator.pop(context, _selected)
                  : null,
              child: Text(strings.useLanguage),
            );
          },
        ),
      ],
    );
  }
}

class _SpeechLanguageDialogState extends State<SpeechLanguageDialog> {
  final _controller = TextEditingController();
  late final List<WhisperModel> _models =
      widget.models ?? [if (widget.model != null) widget.model!];
  late final Set<String> _checked = _initialModels();
  late String _selected =
      widget.initialLanguage == 'auto' || _supports(widget.initialLanguage)
      ? widget.initialLanguage
      : 'auto';
  bool _initialized = false;
  bool _languageReset = false;
  bool _replacePrevious = true;

  Set<String> _initialModels() {
    final available = {
      for (final model in _models) model.id,
      if (widget.onlineAvailable) OpenAiTranscription.model,
    };
    final remembered = widget.initialModelIds.intersection(available);
    return remembered.isNotEmpty
        ? remembered
        : {widget.model?.id ?? OpenAiTranscription.model};
  }

  Iterable<WhisperModel> get _checkedModels =>
      _models.where((model) => _checked.contains(model.id));

  bool _supports(String language) =>
      _checkedModels.every((model) => model.supportsLanguage(language));

  /// The languages every checked offline model can transcribe.
  List<WhisperLanguage> get _languages =>
      whisperLanguages.where((language) => _supports(language.code)).toList();

  void _setChecked(Iterable<String> ids, bool checked) {
    setState(() {
      checked ? _checked.addAll(ids) : _checked.removeAll(ids);
      _languageReset = _selected != 'auto' && !_supports(_selected);
      if (_languageReset) {
        _selected = 'auto';
        _controller.text = AppLocalizations.of(context)!.automaticDetection;
      }
    });
  }

  Widget _modelTile(String id, String label, {bool segments = false}) =>
      CheckboxListTile(
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        title: Row(
          children: [
            Flexible(child: Text(label)),
            if (segments) const SegmentsIcon(),
          ],
        ),
        value: _checked.contains(id),
        onChanged: (value) => _setChecked([id], value ?? false),
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _controller.text = _selected == 'auto'
          ? AppLocalizations.of(context)!.automaticDetection
          : whisperLanguageByCode(_selected)!.label;
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final offline = _checkedModels.length;
    final allOffline = offline == _models.length;
    final total = widget.fileCount * _checked.length;
    return AlertDialog(
      title: Tooltip(
        message: widget.recordingName ?? strings.transcribe,
        child: Text(
          widget.recordingName ?? strings.transcribe,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.transcriptionModel,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (_models.length > 1)
                CheckboxListTile(
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(strings.allOfflineModels),
                  tristate: true,
                  value: allOffline
                      ? true
                      : offline == 0
                      ? false
                      : null,
                  onChanged: (_) => _setChecked(
                    _models.map((model) => model.id),
                    !allOffline,
                  ),
                ),
              for (final model in _models)
                _modelTile(
                  model.id,
                  strings.whisperModel(model.id),
                  segments: true,
                ),
              if (widget.onlineAvailable)
                _modelTile(
                  OpenAiTranscription.model,
                  strings.openAiModelOption(OpenAiTranscription.model),
                ),
              if (_checked.contains(OpenAiTranscription.model))
                Text(strings.onlineTranscribeEstimate),
              const SizedBox(height: 16),
              LanguageDropdown(
                languages: _languages,
                label: strings.speechLanguage,
                specialValue: 'auto',
                specialLabel: strings.automaticDetection,
                selected: _selected,
                controller: _controller,
                onSelected: (value) => setState(() {
                  _selected = value;
                  _languageReset = false;
                }),
              ),
              if (_languageReset) Text(strings.languageResetForModel),
              const SizedBox(height: 8),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(strings.replacePreviousResults),
                value: _replacePrevious,
                onChanged: (value) =>
                    setState(() => _replacePrevious = value ?? true),
              ),
              if (total > 1) ...[
                const SizedBox(height: 12),
                Text(
                  strings.transcriptionCount(
                    widget.fileCount,
                    _checked.length,
                    total,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, child) {
            final selectedLabel = _selected == 'auto'
                ? strings.automaticDetection
                : whisperLanguageByCode(_selected)?.label;
            return FilledButton(
              onPressed: _checked.isNotEmpty && value.text == selectedLabel
                  ? () => Navigator.pop(
                      context,
                      TranscriptionSelection(
                        [
                          for (final model in _checkedModels) model.id,
                          if (_checked.contains(OpenAiTranscription.model))
                            OpenAiTranscription.model,
                        ],
                        _selected,
                        replacePrevious: _replacePrevious,
                      ),
                    )
                  : null,
              child: Text(strings.transcribe),
            );
          },
        ),
      ],
    );
  }
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({
    required this.themeMode,
    required this.locale,
    required this.onThemeChanged,
    required this.onLocaleChanged,
    required this.settingsDirectory,
    required this.archive,
    required this.recordingDirectory,
    required this.defaultRecordingDirectory,
    required this.onRecordingDirectoryChanged,
    required this.recordingActive,
  });

  final ThemeMode themeMode;
  final Locale locale;
  final ValueChanged<ThemeMode> onThemeChanged;
  final ValueChanged<Locale> onLocaleChanged;
  final Directory? settingsDirectory;
  final ArchiveLibrary? archive;
  final Directory? recordingDirectory;
  final Directory? defaultRecordingDirectory;
  final Future<void> Function(Directory?) onRecordingDirectoryChanged;
  final bool recordingActive;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late ThemeMode _themeMode = widget.themeMode;
  late Locale _locale = widget.locale;
  RuntimeOverrides _overrides = const RuntimeOverrides();
  Object? _runtimeError;
  Directory? _recordingDirectory;
  Object? _recordingError;

  Future<void> _changeRecordingDirectory(bool reset) async {
    try {
      final path = reset ? null : await getDirectoryPath();
      if (!reset && path == null) {
        return;
      }
      final directory = path == null ? null : Directory(path);
      await widget.onRecordingDirectoryChanged(directory);
      if (mounted) {
        setState(() {
          _recordingDirectory = directory ?? widget.defaultRecordingDirectory;
          _recordingError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _recordingError = error);
    }
  }

  TranscriptionSettings _transcriptionSettings = const TranscriptionSettings();
  Object? _transcriptionSettingsError;
  bool _settingsReady = false;
  bool _settingsSaving = false;

  @override
  void initState() {
    super.initState();
    _recordingDirectory = widget.recordingDirectory;
    _loadOverrides();
    _loadTranscriptionSettings();
  }

  Future<void> _loadTranscriptionSettings() async {
    final directory = widget.settingsDirectory;
    if (directory == null) return;
    try {
      final settings = await TranscriptionSettingsStore(directory).load();
      if (mounted) {
        setState(() {
          _transcriptionSettings = settings;
          _settingsReady = true;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _transcriptionSettingsError = error);
    }
  }

  Future<void> _saveTranscriptionSettings(
    TranscriptionSettings settings,
  ) async {
    final directory = widget.settingsDirectory;
    if (directory == null) return;
    setState(() => _settingsSaving = true);
    try {
      await TranscriptionSettingsStore(directory).save(settings);
      if (mounted) {
        setState(() {
          _transcriptionSettings = settings;
          _transcriptionSettingsError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _transcriptionSettingsError = error);
    } finally {
      if (mounted) setState(() => _settingsSaving = false);
    }
  }

  Future<void> _loadOverrides() async {
    final directory = widget.settingsDirectory;
    if (directory == null) return;
    try {
      final overrides = await RuntimeManager(directory).loadOverrides();
      if (mounted) setState(() => _overrides = overrides);
    } catch (error) {
      if (mounted) setState(() => _runtimeError = error);
    }
  }

  Future<void> _setOverride({
    required bool whisper,
    required bool choose,
  }) async {
    final directory = widget.settingsDirectory;
    if (directory == null) return;
    try {
      String? path;
      if (choose) {
        final selected = await openFile(
          acceptedTypeGroups: [
            XTypeGroup(label: 'Executable', extensions: ['exe']),
          ],
        );
        if (selected == null) return;
        path = selected.path;
      }
      final overrides = RuntimeOverrides(
        whisper: whisper ? path : _overrides.whisper,
        ffmpeg: whisper ? _overrides.ffmpeg : path,
      );
      await RuntimeManager(directory).saveOverrides(overrides);
      if (mounted) {
        setState(() {
          _overrides = overrides;
          _runtimeError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _runtimeError = error);
    }
  }

  Widget _runtimeSetting(String label, String? path, bool whisper) {
    final strings = AppLocalizations.of(context)!;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(
        path ?? strings.automatic,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: strings.chooseExecutable,
            onPressed: widget.settingsDirectory == null
                ? null
                : () => _setOverride(whisper: whisper, choose: true),
            icon: const Icon(Icons.folder_open),
          ),
          IconButton(
            tooltip: strings.resetAutomatic,
            onPressed: path == null
                ? null
                : () => _setOverride(whisper: whisper, choose: false),
            icon: const Icon(Icons.restart_alt),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return PopScope(
      canPop: !_settingsSaving,
      child: Theme(
        data: _appTheme(
          _themeMode == ThemeMode.dark ? Brightness.dark : Brightness.light,
        ),
        child: AlertDialog(
          title: Text(strings.settings),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Builder(
                    builder: (context) => Text(
                      strings.appearance,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<ThemeMode>(
                    initialValue: _themeMode,
                    decoration: InputDecoration(labelText: strings.theme),
                    items: [
                      DropdownMenuItem(
                        value: ThemeMode.light,
                        child: Text(strings.light),
                      ),
                      DropdownMenuItem(
                        value: ThemeMode.dark,
                        child: Text(strings.dark),
                      ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() => _themeMode = value);
                      widget.onThemeChanged(value);
                    },
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<Locale>(
                    initialValue: _locale,
                    decoration: InputDecoration(labelText: strings.language),
                    items: [
                      for (final locale in AppLocalizations.supportedLocales)
                        DropdownMenuItem(
                          value: locale,
                          child: Text(
                            lookupAppLocalizations(locale).languageName,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() => _locale = value);
                      widget.onLocaleChanged(value);
                    },
                  ),
                  const SizedBox(height: 20),
                  Text(
                    strings.transcriptionPerformance,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey(_transcriptionSettings.threads),
                    initialValue: _transcriptionSettings.threads ?? 0,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: strings.cpuThreads),
                    items: [
                      DropdownMenuItem(
                        value: 0,
                        child: Text(
                          strings.automaticThreads(
                            const TranscriptionSettings().threadBudget(
                              Platform.numberOfProcessors,
                            ),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      for (var i = 1; i <= Platform.numberOfProcessors; i++)
                        DropdownMenuItem(value: i, child: Text('$i')),
                      if ((_transcriptionSettings.threads ?? 0) >
                          Platform.numberOfProcessors)
                        DropdownMenuItem(
                          value: _transcriptionSettings.threads!,
                          child: Text('${_transcriptionSettings.threads}'),
                        ),
                    ],
                    onChanged: !_settingsReady || _settingsSaving
                        ? null
                        : (value) {
                            if (value == null) return;
                            _saveTranscriptionSettings(
                              TranscriptionSettings(
                                threads: value == 0 ? null : value,
                                parallelFiles:
                                    _transcriptionSettings.parallelFiles,
                                useGpu: _transcriptionSettings.useGpu,
                              ),
                            );
                          },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey(_transcriptionSettings.parallelFiles),
                    initialValue: _transcriptionSettings.parallelFiles,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: strings.parallelFiles,
                    ),
                    items: [
                      for (
                        var i = 1;
                        i <= TranscriptionSettings.maxParallelFiles;
                        i++
                      )
                        DropdownMenuItem(value: i, child: Text('$i')),
                    ],
                    onChanged: !_settingsReady || _settingsSaving
                        ? null
                        : (value) {
                            if (value == null) return;
                            _saveTranscriptionSettings(
                              TranscriptionSettings(
                                threads: _transcriptionSettings.threads,
                                parallelFiles: value,
                                useGpu: _transcriptionSettings.useGpu,
                              ),
                            );
                          },
                  ),
                  Text(strings.parallelFilesNote),
                  if (_transcriptionSettingsError != null)
                    Text(
                      strings.transcriptionSettingsFailed(
                        '$_transcriptionSettingsError',
                      ),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 20),
                  OpenAiSettings(archive: widget.archive),
                  const SizedBox(height: 20),
                  Text(
                    strings.recordingFolder,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(strings.recordingFolder),
                    subtitle: Text(
                      _recordingDirectory?.path ?? strings.automatic,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: strings.chooseRecordingFolder,
                          onPressed:
                              widget.defaultRecordingDirectory == null ||
                                  widget.recordingActive
                              ? null
                              : () => _changeRecordingDirectory(false),
                          icon: const Icon(Icons.folder_open),
                        ),
                        IconButton(
                          tooltip: strings.resetRecordingFolder,
                          onPressed:
                              widget.recordingActive ||
                                  _recordingDirectory?.path ==
                                      widget.defaultRecordingDirectory?.path
                              ? null
                              : () => _changeRecordingDirectory(true),
                          icon: const Icon(Icons.restart_alt),
                        ),
                      ],
                    ),
                  ),
                  if (_recordingError != null)
                    Text(
                      strings.recordingFailed('$_recordingError'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 20),
                  Text(
                    strings.runtimeSettings,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  _runtimeSetting(
                    strings.whisperExecutable,
                    _overrides.whisper,
                    true,
                  ),
                  _runtimeSetting(
                    strings.ffmpegExecutable,
                    _overrides.ffmpeg,
                    false,
                  ),
                  if (_runtimeError != null)
                    Text(
                      strings.modelSetupFailed('$_runtimeError'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _settingsSaving ? null : () => Navigator.pop(context),
              child: Text(strings.close),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibrarySidebar extends StatelessWidget {
  const _LibrarySidebar({
    required this.width,
    required this.folders,
    required this.addedFolders,
    required this.selectedFolders,
    required this.includeSubfolders,
    required this.onToggleSubfolders,
    required this.expandedFolders,
    required this.onShowLibrary,
    required this.onClickFolder,
    required this.onCheckFolder,
    required this.onToggleFolder,
    required this.onRemoveFolder,
    required this.onSettings,
    required this.recordingDirectory,
    required this.onRecord,
    required this.onNormalSettings,
    required this.onVarRecord,
    required this.onVarSettings,
    required this.onReturnToRecording,
    required this.activeRecording,
    required this.activeVarRecording,
    required this.recordingBusy,
    required this.libraryReady,
  });

  final double width;
  final List<String> folders;
  final List<String> addedFolders;
  final Set<String> selectedFolders;
  final bool includeSubfolders;
  final VoidCallback onToggleSubfolders;
  final Set<String> expandedFolders;
  final VoidCallback onShowLibrary;
  final void Function(String, List<String>) onClickFolder;
  final ValueChanged<String> onCheckFolder;
  final ValueChanged<String> onToggleFolder;
  final ValueChanged<String> onRemoveFolder;
  final VoidCallback onSettings;
  final String? recordingDirectory;
  final VoidCallback onRecord;
  final VoidCallback onNormalSettings;
  final VoidCallback onVarRecord;
  final VoidCallback onVarSettings;
  final VoidCallback onReturnToRecording;
  final WavRecording? activeRecording;
  final VoiceActivatedRecording? activeVarRecording;
  final bool recordingBusy;
  final bool libraryReady;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final isRecording = activeRecording != null || activeVarRecording != null;

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(right: BorderSide(color: colors.outlineVariant)),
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
                child: Image.asset(
                  'assets/branding/brand/symbol/png/icon-cyan-blue-transparent.png',
                  width: 26,
                  height: 26,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Text(
                  'VOICE TRACE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: activeRecording == null
                      ? strings.normalRecordAction
                      : strings.returnToRecording,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed:
                        libraryReady &&
                            !recordingBusy &&
                            (activeVarRecording == null)
                        ? activeRecording == null
                              ? onRecord
                              : onReturnToRecording
                        : null,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(strings.normalRecordAction, maxLines: 1),
                    ),
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: strings.normalRecordingSettings,
                onPressed: libraryReady && !isRecording && !recordingBusy
                    ? onNormalSettings
                    : null,
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: activeVarRecording == null
                      ? strings.varRecordAction
                      : strings.returnToRecording,
                  child: OutlinedButton.icon(
                    onPressed:
                        libraryReady &&
                            !recordingBusy &&
                            activeRecording == null
                        ? activeVarRecording == null
                              ? onVarRecord
                              : onReturnToRecording
                        : null,
                    icon: activeVarRecording == null
                        ? const Icon(Icons.graphic_eq, size: 18)
                        : RecordingStatusIndicator(
                            recording: activeVarRecording!.currentPath != null,
                          ),
                    label: Text(strings.varRecordAction),
                  ),
                ),
              ),
              IconButton(
                tooltip: strings.varRecordingSettings,
                onPressed: libraryReady && !isRecording && !recordingBusy
                    ? onVarSettings
                    : null,
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SidebarItem(
            icon: Icons.library_music_outlined,
            label: strings.audioLibrary,
            selected: selectedFolders.isEmpty,
            onTap: onShowLibrary,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.folders,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: strings.includeSubfolders,
                isSelected: includeSubfolders,
                style: IconButton.styleFrom(
                  backgroundColor: includeSubfolders
                      ? colors.secondaryContainer
                      : null,
                  foregroundColor: includeSubfolders
                      ? colors.onSecondaryContainer
                      : colors.onSurfaceVariant,
                ),
                onPressed: selectedFolders.isEmpty ? null : onToggleSubfolders,
                icon: const Icon(Icons.account_tree_outlined, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Material(
              color: colors.surface,
              child: _FolderTree(
                folders: folders,
                addedFolders: addedFolders,
                selectedFolders: selectedFolders,
                expandedFolders: expandedFolders,
                onClickFolder: onClickFolder,
                onCheckFolder: onCheckFolder,
                onToggleFolder: onToggleFolder,
                onRemoveFolder: onRemoveFolder,
              ),
            ),
          ),
          const Divider(height: 1),
          Material(
            color: colors.surface,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.settings_outlined),
              title: Text(strings.settings),
              onTap: onSettings,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                Icons.computer_outlined,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  strings.windowsDesktop,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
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
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      child: Container(
        height: 42,
        decoration: BoxDecoration(
          color: selected ? colors.secondaryContainer : colors.surface,
          borderRadius: BorderRadius.circular(7),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? colors.onSecondaryContainer
                  : colors.onSurfaceVariant,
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
                  color: selected
                      ? colors.onSecondaryContainer
                      : colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FolderTree extends StatelessWidget {
  const _FolderTree({
    required this.folders,
    required this.addedFolders,
    required this.selectedFolders,
    required this.expandedFolders,
    required this.onClickFolder,
    required this.onCheckFolder,
    required this.onToggleFolder,
    required this.onRemoveFolder,
  });

  final List<String> folders;
  final List<String> addedFolders;
  final Set<String> selectedFolders;
  final Set<String> expandedFolders;
  final void Function(String, List<String>) onClickFolder;
  final ValueChanged<String> onCheckFolder;
  final ValueChanged<String> onToggleFolder;
  final ValueChanged<String> onRemoveFolder;

  @override
  Widget build(BuildContext context) {
    final byKey = {
      for (final folder in folders) libraryPathKey(folder): folder,
    };
    final children = <String, List<String>>{};
    final roots = <String>[];
    for (final folder in byKey.values) {
      final parentKey = libraryPathKey(p.dirname(folder));
      if (parentKey != libraryPathKey(folder) && byKey.containsKey(parentKey)) {
        children.putIfAbsent(parentKey, () => []).add(folder);
      } else {
        roots.add(folder);
      }
    }
    int compare(String a, String b) =>
        a.toLowerCase().compareTo(b.toLowerCase());
    roots.sort(compare);
    for (final list in children.values) {
      list.sort(compare);
    }
    final rows = <Widget>[];
    final visibleFolders = <String>[];
    void addRows(String folder, int depth) {
      final key = libraryPathKey(folder);
      final subfolders = children[key] ?? [];
      final expanded = expandedFolders.contains(key);
      final added = addedFolders.where((item) => libraryPathKey(item) == key);
      final name = p.basename(folder).isEmpty ? folder : p.basename(folder);
      final selected = selectedFolders.contains(key);
      visibleFolders.add(folder);
      rows.add(
        Padding(
          padding: EdgeInsets.only(left: depth * 12.0),
          child: Row(
            children: [
              SizedBox(
                width: 32,
                child: subfolders.isEmpty
                    ? const SizedBox()
                    : IconButton(
                        tooltip: expanded
                            ? MaterialLocalizations.of(context)
                                  .collapsedIconTapHint
                            : MaterialLocalizations.of(context)
                                  .expandedIconTapHint,
                        onPressed: () => onToggleFolder(folder),
                        icon: Icon(
                          expanded ? Icons.expand_more : Icons.chevron_right,
                          size: 18,
                        ),
                        padding: EdgeInsets.zero,
                      ),
              ),
              Checkbox(
                value: selected,
                semanticLabel: AppLocalizations.of(context)!.selectFolder(name),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (_) => onCheckFolder(folder),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Tooltip(
                  message: folder,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    selected: selected,
                    title: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => onClickFolder(folder, visibleFolders),
                  ),
                ),
              ),
              if (added.isNotEmpty)
                IconButton(
                  tooltip: AppLocalizations.of(context)!.removeFolder,
                  onPressed: () => onRemoveFolder(added.first),
                  icon: const Icon(Icons.close, size: 16),
                ),
            ],
          ),
        ),
      );
      if (expanded) {
        for (final child in subfolders) {
          addRows(child, depth + 1);
        }
      }
    }

    for (final root in roots) {
      addRows(root, 0);
    }
    return ListView(children: rows);
  }
}

Future<AppExitResponse> requestRecordingExit({
  required bool busy,
  Future<bool> Function()? stopNormal,
  Future<bool> Function()? stopVar,
}) async {
  if (busy) return AppExitResponse.cancel;
  if (stopNormal != null && !await stopNormal()) return AppExitResponse.cancel;
  if (stopVar != null && !await stopVar()) return AppExitResponse.cancel;
  return AppExitResponse.exit;
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.onImport,
    required this.onRecover,
    required this.onAddFolder,
    required this.onSelectModel,
    required this.onOpenLibrary,
    required this.onAbout,
    required this.modelName,
    required this.defaultLanguage,
    required this.availableLanguages,
    required this.onDefaultLanguageChanged,
    required this.isImporting,
    required this.recordingActive,
    required this.libraryReady,
  });

  final VoidCallback onImport;
  final VoidCallback onRecover;
  final VoidCallback onAddFolder;
  final VoidCallback onSelectModel;
  final VoidCallback onOpenLibrary;
  final VoidCallback onAbout;
  final String? modelName;
  final String defaultLanguage;
  final List<WhisperLanguage> availableLanguages;
  final ValueChanged<String> onDefaultLanguageChanged;
  final bool isImporting;
  final bool recordingActive;
  final bool libraryReady;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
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
              label: Text(strings.openLibrary),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onSelectModel,
              icon: const Icon(Icons.memory, size: 18),
              label: _SelectionButtonLabel(
                title: strings.models,
                selection: modelName == null
                    ? strings.chooseModel
                    : strings.whisperModel(modelName!),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: strings.defaultSpeechLanguage,
              child: OutlinedButton.icon(
                onPressed: libraryReady
                    ? () async {
                        final selected = await showDialog<String>(
                          context: context,
                          builder: (context) => DefaultLanguageDialog(
                            languages: availableLanguages,
                            initialLanguage: defaultLanguage,
                          ),
                        );
                        if (selected != null && context.mounted) {
                          onDefaultLanguageChanged(selected);
                        }
                      }
                    : null,
                icon: const Icon(Icons.language, size: 18),
                label: _SelectionButtonLabel(
                  title: strings.speechLanguageButton,
                  selection: defaultLanguage == 'auto'
                      ? strings.automatic
                      : whisperLanguageByCode(defaultLanguage)?.label ??
                            defaultLanguage,
                ),
              ),
            ),
            const SizedBox(width: 8),
            MenuAnchor(
              menuChildren: [
                MenuItemButton(
                  onPressed: onImport,
                  leadingIcon: const Icon(Icons.audio_file_outlined),
                  child: Text(strings.importAudio),
                ),
                MenuItemButton(
                  onPressed: libraryReady && !recordingActive
                      ? onRecover
                      : null,
                  leadingIcon: const Icon(Icons.healing_outlined),
                  child: Text(strings.recoverRecording),
                ),
                MenuItemButton(
                  onPressed: onAddFolder,
                  leadingIcon: const Icon(Icons.create_new_folder_outlined),
                  child: Text(strings.addFolder),
                ),
              ],
              builder: (context, controller, child) => FilledButton.icon(
                onPressed: isImporting
                    ? null
                    : () => controller.isOpen
                          ? controller.close()
                          : controller.open(),
                icon: isImporting
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add, size: 18),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(isImporting ? strings.importing : strings.add),
                    if (!isImporting) const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onAbout,
              icon: const Icon(Icons.info_outline, size: 18),
              label: Text(strings.about),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionButtonLabel extends StatelessWidget {
  const _SelectionButtonLabel({required this.title, required this.selection});

  final String title;
  final String selection;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      Text(
        selection,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

class _VoiceTraceAboutDialog extends StatelessWidget {
  const _VoiceTraceAboutDialog();

  static const _repositoryUrl = 'https://github.com/Kislac/Voice-Trace';

  Future<void> _openRepository(BuildContext context) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(_repositoryUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened && context.mounted) {
      final strings = AppLocalizations.of(context)!;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(strings.repository),
          content: Text(strings.repositoryOpenFailed),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.close),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return AlertDialog(
      title: const Text('Voice Trace'),
      content: SingleChildScrollView(
        child: ListBody(
          children: [
            _AboutValue(label: strings.developer, value: 'Kis László'),
            _AboutValue(
              label: strings.repository,
              value: _repositoryUrl,
              onPressed: () => _openRepository(context),
            ),
            _AboutValue(label: strings.version, value: appVersion),
            _AboutValue(label: strings.channel, value: appChannel),
            _AboutValue(label: strings.build, value: appBuild),
            _AboutValue(label: strings.branch, value: appGitBranch),
            _AboutValue(label: strings.commit, value: appGitCommit),
            _AboutValue(label: strings.platform, value: strings.windowsDesktop),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: Text(strings.close),
        ),
      ],
    );
  }
}

class _AboutValue extends StatelessWidget {
  const _AboutValue({required this.label, required this.value, this.onPressed});

  final String label;
  final String value;
  final VoidCallback? onPressed;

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
          Expanded(
            child: onPressed == null
                ? SelectableText(value)
                : TextButton(
                    onPressed: onPressed,
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                    ),
                    child: Text(
                      value,
                      style: const TextStyle(
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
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
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.audioLibrary,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                strings.importedRecordings,
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Text(
          strings.fileCount(recordingCount),
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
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
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 360,
      child: TextField(
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: AppLocalizations.of(context)!.searchFiles,
          prefixIcon: const Icon(Icons.search, size: 19),
          isDense: true,
          filled: true,
          fillColor: colors.surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: colors.outlineVariant),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: colors.outlineVariant),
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
    final strings = AppLocalizations.of(context)!;
    if (hasSearchQuery) {
      return Center(child: Text(strings.noMatchingFiles));
    }

    final colors = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.graphic_eq, size: 30, color: colors.primary),
              ),
              const SizedBox(height: 18),
              Text(
                strings.noRecordings,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                strings.emptyLibraryMessage,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: onImport,
                icon: const Icon(Icons.add, size: 18),
                label: Text(strings.chooseAudioFiles),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecordingList extends StatelessWidget {
  const _RecordingList({
    required this.recordings,
    required this.recoverablePaths,
    required this.onRecover,
    required this.onRemove,
    required this.isFolderRecording,
    required this.folderLabel,
    required this.onTranscribe,
    required this.onPlay,
    required this.selectedPaths,
    required this.onSelectionChanged,
    required this.onShowTranscripts,
    required this.transcribingPath,
    required this.transcriptionProgress,
    required this.queueJobs,
    required this.queueProgress,
    required this.batchBusy,
    required this.transcriptPaths,
    required this.lengthOf,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
  });

  final List<ImportedAudio> recordings;
  final Duration? Function(ImportedAudio) lengthOf;
  final _SortColumn sortColumn;
  final bool sortAscending;
  final ValueChanged<_SortColumn> onSort;
  final Set<String> recoverablePaths;
  final ValueChanged<ImportedAudio> onRecover;
  final ValueChanged<ImportedAudio> onRemove;
  final bool Function(ImportedAudio) isFolderRecording;
  final String? Function(ImportedAudio) folderLabel;
  final ValueChanged<ImportedAudio> onTranscribe;
  final ValueChanged<ImportedAudio> onPlay;
  final Set<String> selectedPaths;
  final void Function(ImportedAudio, bool) onSelectionChanged;
  final ValueChanged<ImportedAudio> onShowTranscripts;
  final String? transcribingPath;
  final double? transcriptionProgress;
  final List<TranscriptionJob> queueJobs;
  final ValueNotifier<Map<int, double?>> queueProgress;
  final bool batchBusy;
  final Set<String> transcriptPaths;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _RecordingListHeader(
          sortColumn: sortColumn,
          sortAscending: sortAscending,
          onSort: onSort,
        ),
        const Divider(height: 1),
        Expanded(child: _buildRows(context)),
      ],
    );
  }

  Widget _buildRows(BuildContext context) {
    // Without known row heights, dragging the scrollbar through a large list
    // would build every row in between.
    final scaler = MediaQuery.textScalerOf(context);
    final extent = math.max(56.0, scaler.scale(44) + 12);
    final border = Border(bottom: Divider.createBorderSide(context));
    return ListView.builder(
      itemCount: recordings.length,
      itemExtent: recoverablePaths.isEmpty ? extent : null,
      itemExtentBuilder: recoverablePaths.isEmpty
          ? null
          : (index, dimensions) => index >= recordings.length
                ? null
                : recoverablePaths.contains(
                    libraryPathKey(recordings[index].path),
                  )
                ? extent + scaler.scale(52)
                : extent,
      itemBuilder: (context, index) => DecoratedBox(
        decoration: BoxDecoration(border: border),
        child: ValueListenableBuilder<Map<int, double?>>(
          valueListenable: queueProgress,
          builder: (context, progressByJob, _) {
            final recording = recordings[index];
            final active = queueJobs.where(
              (job) =>
                  job.status == TranscriptionJobStatus.running &&
                  libraryPathKey(job.audioPath) ==
                      libraryPathKey(recording.path),
            );
            final queueJob = active.isEmpty ? null : active.first;
            return _RecordingRow(
              recording: recordings[index],
              length: lengthOf(recording),
              recoverable: recoverablePaths.contains(
                libraryPathKey(recording.path),
              ),
              onRecover: () => onRecover(recording),
              selected: selectedPaths.contains(
                libraryPathKey(recordings[index].path),
              ),
              onSelectionChanged: (selected) =>
                  onSelectionChanged(recordings[index], selected),
              relativeFolder: folderLabel(recording),
              onRemove: isFolderRecording(recordings[index])
                  ? null
                  : () => onRemove(recordings[index]),
              onTranscribe: transcribingPath == null && !batchBusy
                  ? () => onTranscribe(recordings[index])
                  : null,
              onPlay: () => onPlay(recordings[index]),
              onShowTranscripts: () => onShowTranscripts(recordings[index]),
              isTranscribing:
                  transcribingPath == recordings[index].path ||
                  queueJob != null,
              progress: queueJob == null
                  ? transcriptionProgress
                  : progressByJob[queueJob.id],
              hasTranscript: transcriptPaths.contains(recordings[index].path),
            );
          },
        ),
      ),
    );
  }
}

class _RecordingListHeader extends StatelessWidget {
  const _RecordingListHeader({
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
  });

  final _SortColumn sortColumn;
  final bool sortAscending;
  final ValueChanged<_SortColumn> onSort;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final style = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    Widget column(_SortColumn value, String label, int flex) => Expanded(
      flex: flex,
      child: Tooltip(
        message: strings.sortByColumn(label),
        child: InkWell(
          onTap: () => onSort(value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                if (value == sortColumn)
                  Icon(
                    sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 13,
                    color: style.color,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return Padding(
      // Must take the same fixed widths as _RecordingRow.
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Row(
        children: [
          const SizedBox(width: 40),
          const SizedBox(width: 38),
          column(_SortColumn.name, strings.name, 5),
          column(_SortColumn.format, strings.format, 2),
          column(_SortColumn.size, strings.size, 2),
          column(_SortColumn.length, strings.length, 2),
          column(_SortColumn.added, strings.added, 2),
          const SizedBox(width: 4 * 42),
        ],
      ),
    );
  }
}

class _RecordingRow extends StatelessWidget {
  const _RecordingRow({
    required this.recording,
    required this.recoverable,
    required this.onRecover,
    required this.selected,
    required this.onSelectionChanged,
    required this.relativeFolder,
    required this.onRemove,
    required this.onTranscribe,
    required this.onPlay,
    required this.onShowTranscripts,
    required this.isTranscribing,
    required this.progress,
    required this.hasTranscript,
    required this.length,
  });

  final ImportedAudio recording;
  final Duration? length;
  final bool recoverable;
  final VoidCallback onRecover;
  final bool selected;
  final ValueChanged<bool> onSelectionChanged;
  final String? relativeFolder;
  final VoidCallback? onRemove;
  final VoidCallback? onTranscribe;
  final VoidCallback onPlay;
  final VoidCallback onShowTranscripts;
  final bool isTranscribing;
  final double? progress;
  final bool hasTranscript;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Checkbox(
              value: selected,
              onChanged: (value) => onSelectionChanged(value ?? false),
              semanticLabel: strings.selectRecording(recording.name),
            ),
          ),
          SizedBox(
            width: 38,
            child: Icon(
              Icons.audio_file_outlined,
              size: 20,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          Expanded(
            flex: 5,
            child: Tooltip(
              message: recording.path,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recording.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (recoverable)
                    TextButton.icon(
                      onPressed: onRecover,
                      icon: Icon(
                        Icons.warning_amber_outlined,
                        size: 18,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      label: Text(strings.recoverThisRecording),
                    ),
                  if (relativeFolder != null && relativeFolder != '.')
                    Text(
                      relativeFolder!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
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
              _formatBytes(context, recording.sizeBytes),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              formatLength(length),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _formatDate(context, recording.importedAt),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          SizedBox(
            width: 42,
            child: IconButton(
              tooltip: strings.playAudio,
              onPressed: onPlay,
              icon: const Icon(Icons.play_circle_outline, size: 20),
              visualDensity: VisualDensity.compact,
            ),
          ),
          SizedBox(
            width: 42,
            child: TranscriptStatusButton(
              hasTranscript: hasTranscript,
              onPressed: onShowTranscripts,
            ),
          ),
          SizedBox(
            width: 42,
            child: isTranscribing
                ? TranscriptionProgressIndicator(progress: progress)
                : IconButton(
                    tooltip: strings.transcribe,
                    onPressed: onTranscribe,
                    icon: const Icon(Icons.transcribe_outlined, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
          ),
          SizedBox(
            width: 42,
            child: IconButton(
              tooltip: strings.removeFromList,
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

class TranscriptStatusButton extends StatelessWidget {
  const TranscriptStatusButton({
    super.key,
    required this.hasTranscript,
    required this.onPressed,
  });

  final bool hasTranscript;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return IconButton(
      tooltip: hasTranscript
          ? strings.transcriptAvailable
          : strings.noTranscripts,
      onPressed: onPressed,
      icon: Icon(
        hasTranscript ? Icons.task_outlined : Icons.description_outlined,
        size: 18,
        color: hasTranscript ? Theme.of(context).colorScheme.primary : null,
      ),
      visualDensity: VisualDensity.compact,
    );
  }
}

class TranscriptionProgressIndicator extends StatelessWidget {
  const TranscriptionProgressIndicator({super.key, required this.progress});

  final double? progress;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final percent = progress == null ? null : (progress! * 100).round();
    return Tooltip(
      message: percent == null
          ? strings.transcribe
          : strings.transcriptionProgress(percent),
      child: Center(
        child: percent == null
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text('$percent%', style: const TextStyle(fontSize: 11)),
      ),
    );
  }
}

class _OriginalFilesNote extends StatelessWidget {
  const _OriginalFilesNote();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        AppLocalizations.of(context)!.originalFilesNote,
        style: TextStyle(
          fontSize: 11,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

String _formatBytes(BuildContext context, int bytes) {
  final locale = Localizations.localeOf(context).toString();
  final strings = AppLocalizations.of(context)!;
  final number = NumberFormat.decimalPatternDigits(
    locale: locale,
    decimalDigits: bytes < 1024 ? 0 : 1,
  );
  if (bytes < 1024) {
    return strings.byteSize(number.format(bytes), 'B');
  }
  if (bytes < 1024 * 1024) {
    return strings.byteSize(number.format(bytes / 1024), 'KB');
  }
  if (bytes < 1024 * 1024 * 1024) {
    return strings.byteSize(number.format(bytes / (1024 * 1024)), 'MB');
  }
  return strings.byteSize(number.format(bytes / (1024 * 1024 * 1024)), 'GB');
}

String _formatDate(BuildContext context, DateTime dateTime) {
  final locale = Localizations.localeOf(context).toString();
  return DateFormat.yMd(locale).add_jm().format(dateTime.toLocal());
}
