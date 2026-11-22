import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/app_localizations.dart';
import 'whisper_models.dart';

class WhisperSelection {
  const WhisperSelection(this.model, this.executable);

  final WhisperModel model;
  final String executable;
}

class ModelDialog extends StatefulWidget {
  const ModelDialog({
    super.key,
    required this.modelDirectory,
    required this.settingsDirectory,
    this.selection,
  });

  final Directory modelDirectory;
  final Directory settingsDirectory;
  final WhisperSelection? selection;

  @override
  State<ModelDialog> createState() => _ModelDialogState();
}

class _ModelDialogState extends State<ModelDialog> {
  late final WhisperModelStore _store = WhisperModelStore(
    widget.modelDirectory,
  );
  late final File _runtimeFile = File(
    '${widget.settingsDirectory.path}${Platform.pathSeparator}'
    'whisper-runtime.txt',
  );
  final Set<String> _available = {};
  String? _executable;
  String? _selected;
  String? _busy;
  Object? _error;
  bool _downloadError = false;
  double? _progress;

  @override
  void initState() {
    super.initState();
    _selected = widget.selection?.model.id;
    _executable = widget.selection?.executable;
    _load();
  }

  Future<void> _load() async {
    try {
      final executable = await _runtimeFile.exists()
          ? await _runtimeFile.readAsString()
          : _executable;
      if (mounted) setState(() => _executable = executable);
      for (final model in whisperModels) {
        if (await _store.isValid(model) && mounted) {
          setState(() => _available.add(model.id));
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _chooseRuntime() async {
    try {
      final selected = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(label: 'whisper-cli', extensions: ['exe']),
        ],
      );
      if (selected == null) return;
      await widget.settingsDirectory.create(recursive: true);
      await _runtimeFile.writeAsString(selected.path, flush: true);
      if (mounted) setState(() => _executable = selected.path);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _download(WhisperModel model) async {
    setState(() {
      _busy = model.id;
      _progress = null;
      _error = null;
      _downloadError = false;
    });
    var percent = -1;
    try {
      await _store.download(model, (progress) {
        final next = progress == null ? -1 : (progress * 100).floor();
        if (mounted && next != percent) {
          percent = next;
          setState(() => _progress = progress);
        }
      });
      if (mounted) {
        setState(() {
          _available.add(model.id);
          _selected = model.id;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _downloadError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(strings.offlineModels),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final model in whisperModels)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(strings.whisperModel(model.id)),
                  subtitle: Text(
                    strings.modelDetails(model.size, model.memory),
                  ),
                  leading: IconButton(
                    tooltip: strings.selectModel(model.id),
                    onPressed: _available.contains(model.id) && _busy == null
                        ? () => setState(() => _selected = model.id)
                        : null,
                    icon: Icon(
                      _selected == model.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                  ),
                  trailing: _busy == model.id
                      ? SizedBox(
                          width: 80,
                          child: LinearProgressIndicator(value: _progress),
                        )
                      : _available.contains(model.id)
                      ? const Icon(Icons.check_circle_outline)
                      : IconButton(
                          tooltip: strings.downloadModel,
                          onPressed: _busy == null
                              ? () => _download(model)
                              : null,
                          icon: const Icon(Icons.download),
                        ),
                ),
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _executable ?? strings.runtimeNotSelected,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: _chooseRuntime,
                    child: Text(strings.chooseRuntime),
                  ),
                ],
              ),
              if (_error != null)
                Text(
                  _downloadError
                      ? strings.downloadFailed('$_error')
                      : strings.modelSetupFailed('$_error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy == null ? () => Navigator.pop(context) : null,
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed:
              _busy == null &&
                  _selected != null &&
                  _available.contains(_selected) &&
                  _executable != null
              ? () => Navigator.pop(
                  context,
                  WhisperSelection(
                    whisperModels.firstWhere((model) => model.id == _selected),
                    _executable!,
                  ),
                )
              : null,
          child: Text(strings.useModel),
        ),
      ],
    );
  }
}
