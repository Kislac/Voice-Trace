import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/app_localizations.dart';
import 'local_recording.dart';

class RecordingSetupDialog extends StatefulWidget {
  const RecordingSetupDialog({
    super.key,
    required this.initialProfile,
    required this.defaultDirectory,
  });

  final RecordingProfile initialProfile;
  final Directory defaultDirectory;

  @override
  State<RecordingSetupDialog> createState() => _RecordingSetupDialogState();
}

class _RecordingSetupDialogState extends State<RecordingSetupDialog> {
  late String _directory = widget.initialProfile.directory;
  late final TextEditingController _nameController = TextEditingController(
    text: widget.initialProfile.namePattern,
  );

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  String? _preview() {
    try {
      return '${RecordingProfile(directory: _directory, namePattern: _nameController.text).fileName(DateTime.now(), 1)}.wav';
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final preview = _preview();
    return AlertDialog(
      title: Text(strings.normalRecording),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(strings.recordingFolder),
              Text(_directory, maxLines: 2, overflow: TextOverflow.ellipsis),
              Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      final path = await getDirectoryPath();
                      if (path != null && mounted) {
                        setState(() => _directory = path);
                      }
                    },
                    icon: const Icon(Icons.folder_open),
                    label: Text(strings.chooseRecordingFolder),
                  ),
                  IconButton(
                    tooltip: strings.resetRecordingFolder,
                    onPressed: _directory == widget.defaultDirectory.path
                        ? null
                        : () => setState(
                            () => _directory = widget.defaultDirectory.path,
                          ),
                    icon: const Icon(Icons.restart_alt),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: strings.recordingNamePattern,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Text(strings.recordingNameTokens),
              if (preview == null)
                Text(
                  strings.invalidRecordingName,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else
                Text(strings.recordingNamePreview(preview)),
              const SizedBox(height: 12),
              Text(strings.recordingWavFormat),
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
          onPressed: preview == null || _directory.trim().isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  RecordingProfile(
                    directory: _directory,
                    namePattern: _nameController.text,
                  ),
                ),
          child: Text(strings.startRecording),
        ),
      ],
    );
  }
}
