import 'package:material_ui/material_ui.dart';

import 'l10n/app_localizations.dart';

/// The saved versions of one model among the chosen files.
class DeletableTranscripts {
  final ids = <int>{};
  final files = <String>{};
}

/// Returns the ids of the versions to delete, grouped by model label.
class DeleteTranscriptsDialog extends StatefulWidget {
  const DeleteTranscriptsDialog({
    required this.scope,
    required this.models,
    super.key,
  });

  final String scope;
  final Map<String, DeletableTranscripts> models;

  @override
  State<DeleteTranscriptsDialog> createState() =>
      _DeleteTranscriptsDialogState();
}

class _DeleteTranscriptsDialogState extends State<DeleteTranscriptsDialog> {
  final _checked = <String>{};

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final chosen = [for (final label in _checked) widget.models[label]!];
    final ids = {for (final group in chosen) ...group.ids};
    final files = {for (final group in chosen) ...group.files};
    final all = _checked.length == widget.models.length;
    return AlertDialog(
      title: Text(strings.deleteTranscripts),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.scope),
              const SizedBox(height: 8),
              CheckboxListTile(
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(strings.allModels),
                value: all,
                onChanged: (value) => setState(() {
                  _checked.clear();
                  if (value ?? false) _checked.addAll(widget.models.keys);
                }),
              ),
              const Divider(),
              for (final MapEntry(key: label, value: group)
                  in widget.models.entries)
                CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(label),
                  subtitle: Text(
                    strings.deleteCount(group.ids.length, group.files.length),
                  ),
                  value: _checked.contains(label),
                  onChanged: (value) => setState(
                    () => value ?? false
                        ? _checked.add(label)
                        : _checked.remove(label),
                  ),
                ),
              const SizedBox(height: 8),
              Text(strings.deleteCount(ids.length, files.length)),
              const SizedBox(height: 4),
              Text(
                strings.deleteTranscriptsWarning,
                style: TextStyle(color: colors.error),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          onPressed: ids.isEmpty ? null : () => Navigator.pop(context, ids),
          child: Text(strings.delete),
        ),
      ],
    );
  }
}
