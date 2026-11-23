import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/app_localizations.dart';
import 'language_dropdown.dart';
import 'runtime_manager.dart';
import 'whisper_languages.dart';
import 'whisper_models.dart';

class WhisperSelection {
  const WhisperSelection(this.model);
  final WhisperModel model;
}

class ModelDialog extends StatefulWidget {
  const ModelDialog({
    super.key,
    required this.modelDirectory,
    required this.settingsDirectory,
    this.selection,
    this.activeModelId,
    this.activeModelIds = const {},
    this.onSelectionRemoved,
  });

  final Directory modelDirectory;
  final Directory settingsDirectory;
  final WhisperSelection? selection;
  final String? activeModelId;
  final Set<String> activeModelIds;
  final Future<void> Function()? onSelectionRemoved;

  @override
  State<ModelDialog> createState() => _ModelDialogState();
}

class _ModelDialogState extends State<ModelDialog> {
  late final WhisperModelStore _store = WhisperModelStore(
    widget.modelDirectory,
  );
  late final RuntimeManager _runtimes = RuntimeManager(
    widget.settingsDirectory,
  );
  final Set<String> _available = {};
  final Set<String> _present = {};
  String? _selected;
  String? _busy;
  Object? _error;
  double? _progress;
  bool _loading = true;
  bool _removing = false;
  bool _verifying = false;
  String _languageFilter = 'all';

  @override
  void initState() {
    super.initState();
    _selected = widget.selection?.model.id;
    _load();
  }

  Future<void> _load() async {
    try {
      for (final model in whisperModels) {
        if (!mounted) return;
        final present = await _store.fileFor(model).exists();
        if (mounted) {
          setState(() {
            if (present) _present.add(model.id);
            if (present) _available.add(model.id);
          });
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _prepare() async {
    if (mounted) {
      setState(() {
        _busy = 'runtime';
        _progress = null;
      });
    }
    await _runtimes.ensureInstalled((_, progress) {
      if (mounted) setState(() => _progress = progress);
    });
  }

  Future<void> _downloadModels(List<WhisperModel> models) async {
    setState(() {
      _busy = 'runtime';
      _error = null;
      _progress = null;
    });
    try {
      await _prepare();
      for (final model in models) {
        if (!mounted) return;
        setState(() {
          _busy = model.id;
          _progress = null;
        });
        var percent = -1;
        await _store.download(model, (progress) {
          final next = progress == null ? -1 : (progress * 100).floor();
          if (mounted && next != percent) {
            percent = next;
            setState(() => _progress = progress);
          }
        });
        if (mounted) {
          setState(() {
            _present.add(model.id);
            _available.add(model.id);
            _selected ??= model.id;
          });
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<bool> _confirm(String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(AppLocalizations.of(context)!.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _downloadAll() async {
    final strings = AppLocalizations.of(context)!;
    final missing = whisperModels
        .where((model) => !_available.contains(model.id))
        .toList();
    final size =
        missing.fold<int>(0, (total, model) => total + model.sizeBytes) /
        (1024 * 1024 * 1024);
    final formatted = NumberFormat.decimalPatternDigits(
      locale: strings.localeName,
      decimalDigits: 1,
    ).format(size);
    if (await _confirm(
      strings.downloadAllConfirm(formatted),
      strings.downloadAll,
    )) {
      await _downloadModels(missing);
    }
  }

  Future<void> _remove(WhisperModel model) async {
    final strings = AppLocalizations.of(context)!;
    if (!await _confirm(
      strings.removeModelConfirm(strings.whisperModel(model.id)),
      strings.remove,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = model.id;
      _error = null;
      _removing = true;
    });
    try {
      await _store.delete(model);
      if (mounted) {
        setState(() {
          _present.remove(model.id);
          _available.remove(model.id);
          if (_selected == model.id) _selected = null;
        });
      }
      if (widget.selection?.model.id == model.id) {
        await widget.onSelectionRemoved?.call();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _removing = false;
        });
      }
    }
  }

  Future<void> _useModel() async {
    final strings = AppLocalizations.of(context)!;
    final model = whisperModels.firstWhere((model) => model.id == _selected);
    setState(() {
      _busy = model.id;
      _error = null;
      _verifying = true;
    });
    try {
      if (!await _store.isValid(model)) {
        if (mounted) {
          setState(() {
            _available.remove(model.id);
            _error = strings.modelMissing;
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() => _verifying = false);
      await _prepare();
      if (mounted) {
        Navigator.pop(context, WhisperSelection(model));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _verifying = false;
        });
      }
    }
  }

  Future<void> _showLanguages(WhisperModel model) async {
    final strings = AppLocalizations.of(context)!;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${strings.whisperModel(model.id)} - ${strings.supportedLanguages}',
        ),
        content: SizedBox(
          width: 380,
          height: 360,
          child: ListView.builder(
            itemCount: model.languages.length,
            itemBuilder: (context, index) => ListTile(
              dense: true,
              title: Text(model.languages[index].label),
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
              LanguageDropdown(
                languages: whisperLanguages,
                label: strings.filterLanguage,
                specialValue: 'all',
                specialLabel: strings.allLanguages,
                selected: _languageFilter,
                enabled: _busy == null,
                onSelected: (value) => setState(() => _languageFilter = value),
              ),
              Text(
                strings.modelVerificationNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (widget.activeModelId != null || widget.activeModelIds.isNotEmpty)
                Text(strings.modelsBusyNote),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed:
                      !_loading &&
                          _busy == null &&
                          widget.activeModelId == null &&
                          widget.activeModelIds.isEmpty &&
                          _available.length < whisperModels.length
                      ? _downloadAll
                      : null,
                  icon: const Icon(Icons.download),
                  label: Text(strings.downloadAll),
                ),
              ),
              if (_busy == 'runtime') ...[
                Text(strings.preparingRuntime),
                LinearProgressIndicator(value: _progress),
              ],
              for (final model in whisperModels.where(
                (model) =>
                    _languageFilter == 'all' ||
                    model.supportsLanguage(_languageFilter),
              ))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: _available.contains(model.id) && _busy == null
                      ? () => setState(() => _selected = model.id)
                      : null,
                  title: Row(
                    children: [
                      Expanded(child: Text(strings.whisperModel(model.id))),
                      IconButton(
                        tooltip: strings.supportedLanguages,
                        onPressed: () => _showLanguages(model),
                        icon: const Icon(Icons.info_outline),
                      ),
                    ],
                  ),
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
                      ? _verifying
                            ? Text(strings.verifyingModel)
                            : _removing
                            ? SizedBox(
                                width: 80,
                                child: LinearProgressIndicator(
                                  semanticsLabel: strings.removeModel,
                                ),
                              )
                            : ModelDownloadProgress(progress: _progress)
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_available.contains(model.id))
                              IconButton(
                                tooltip: strings.downloadModel,
                                onPressed:
                                    !_loading &&
                                        _busy == null &&
                                        widget.activeModelId == null &&
                                        widget.activeModelIds.isEmpty &&
                                        widget.activeModelId != model.id &&
                                        !widget.activeModelIds.contains(model.id)
                                    ? () => _downloadModels([model])
                                    : null,
                                icon: const Icon(Icons.download),
                              ),
                            if (_present.contains(model.id))
                              IconButton(
                                tooltip: strings.removeModel,
                                onPressed:
                                    _busy == null &&
                                        widget.activeModelId != model.id &&
                                        !widget.activeModelIds.contains(model.id)
                                    ? () => _remove(model)
                                    : null,
                                icon: const Icon(Icons.delete_outline),
                              ),
                          ],
                        ),
                ),
              if (_error != null)
                Text(
                  strings.modelSetupFailed('$_error'),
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
          onPressed: _busy == null &&
                  widget.activeModelId == null &&
                  widget.activeModelIds.isEmpty &&
                  _available.contains(_selected)
              ? _useModel
              : null,
          child: Text(strings.useModel),
        ),
      ],
    );
  }
}

class ModelDownloadProgress extends StatelessWidget {
  const ModelDownloadProgress({super.key, required this.progress});

  final double? progress;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final value = progress?.clamp(0.0, 1.0);
    final percent = value == null
        ? null
        : NumberFormat.percentPattern(strings.localeName).format(value);
    return SizedBox(
      width: 130,
      child: Row(
        children: [
          Expanded(
            child: LinearProgressIndicator(
              value: value,
              semanticsLabel: strings.downloadModel,
              semanticsValue: percent,
            ),
          ),
          if (percent != null)
            SizedBox(width: 48, child: Text(percent, textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}
