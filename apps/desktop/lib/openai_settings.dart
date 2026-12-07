import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'archive_library.dart';
import 'l10n/app_localizations.dart';
import 'openai_transcription.dart';

class OpenAiSettings extends StatefulWidget {
  const OpenAiSettings({super.key, required this.archive});

  final ArchiveLibrary? archive;

  @override
  State<OpenAiSettings> createState() => _OpenAiSettingsState();
}

class _OpenAiSettingsState extends State<OpenAiSettings> {
  final _credentials = OpenAiCredentials();
  final _keyController = TextEditingController();
  bool _hasKey = false;
  bool _verified = false;
  bool _busy = false;
  bool _ready = false;
  bool _failed = false;
  double _estimatedUsd = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final hasKey = (await _credentials.readKey())?.isNotEmpty == true;
      final verified = await _credentials.verified;
      final total = await widget.archive?.onlineEstimatedUsd() ?? 0;
      if (mounted) {
        setState(() {
          _hasKey = hasKey;
          _verified = verified;
          _estimatedUsd = total;
          _ready = true;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _replaceKey(String value) async {
    setState(() => _busy = true);
    try {
      await _credentials.replaceKey(value);
      _keyController.clear();
      if (mounted) {
        setState(() {
          _hasKey = value.trim().isNotEmpty;
          _verified = false;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    final client = OpenAiTranscription();
    try {
      await _credentials.invalidate();
      if (mounted) setState(() => _verified = false);
      final key = await _credentials.readKey();
      if (key == null) return;
      await client.checkConnection(key);
      await _credentials.markVerified(key);
      if (mounted) setState(() => _verified = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final formatted = NumberFormat.decimalPatternDigits(
      locale: Localizations.localeOf(context).toLanguageTag(),
      decimalDigits: 4,
    ).format(_estimatedUsd);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.openAiSettings,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _keyController,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(labelText: strings.openAiApiKey),
          onChanged: (_) => setState(() {}),
        ),
        Row(
          children: [
            TextButton.icon(
              onPressed: !_ready || _busy || _keyController.text.trim().isEmpty
                  ? null
                  : () => _replaceKey(_keyController.text),
              icon: const Icon(Icons.save_outlined),
              label: Text(strings.openAiSaveKey),
            ),
            if (_hasKey)
              IconButton(
                tooltip: strings.openAiRemoveKey,
                onPressed: _busy ? null : () => _replaceKey(''),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        Text(
          _verified
              ? strings.openAiVerified
              : _hasKey
              ? strings.openAiUnverified
              : strings.openAiNoKey,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: !_ready || _busy || !_hasKey ? null : _check,
          icon: const Icon(Icons.wifi_tethering),
          label: Text(strings.openAiCheckConnection),
        ),
        Text(strings.openAiCheckNote),
        if (_failed)
          Text(
            strings.openAiSettingsFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 12),
        Text(strings.openAiEstimatedSpent(formatted)),
        Text(strings.openAiCostNote),
        TextButton.icon(
          onPressed: () async {
            await launchUrl(Uri.https('platform.openai.com', '/usage'));
          },
          icon: const Icon(Icons.open_in_new),
          label: Text(strings.openAiBilling),
        ),
      ],
    );
  }
}
