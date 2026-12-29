import 'dart:io';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/app_localizations.dart';

/// Reads the playing time from the WAV header; null if it cannot be told.
Duration? wavDuration(String path) {
  RandomAccessFile? input;
  try {
    input = File(path).openSync();
    final length = input.lengthSync();
    final riff = input.readSync(12);
    if (riff.length < 12 ||
        String.fromCharCodes(riff, 0, 4) != 'RIFF' ||
        String.fromCharCodes(riff, 8, 12) != 'WAVE') {
      return null;
    }
    var offset = 12;
    var byteRate = 0;
    while (offset + 8 <= length) {
      input.setPositionSync(offset);
      final header = input.readSync(8);
      final id = String.fromCharCodes(header, 0, 4);
      final size = ByteData.sublistView(header).getUint32(4, Endian.little);
      if (id == 'fmt ' && size >= 16) {
        final format = input.readSync(16);
        if (format.length < 16) return null;
        byteRate = ByteData.sublistView(format).getUint32(8, Endian.little);
      } else if (id == 'data') {
        if (byteRate == 0) return null;
        // An unfinished recording may declare no or too much data.
        final available = length - offset - 8;
        final bytes = size == 0 || size > available ? available : size;
        return Duration(microseconds: bytes * 1000000 ~/ byteRate);
      }
      offset += 8 + size + (size & 1);
    }
    return null;
  } on FileSystemException {
    return null;
  } finally {
    input?.closeSync();
  }
}

String formatLength(Duration? length) {
  if (length == null) return '—';
  final seconds = (length.inMilliseconds / 1000).round();
  String two(int value) => value.toString().padLeft(2, '0');
  final hours = seconds ~/ 3600;
  final minutes = seconds % 3600 ~/ 60;
  return hours == 0
      ? '$minutes:${two(seconds % 60)}'
      : '$hours:${two(minutes)}:${two(seconds % 60)}';
}

/// Accepts seconds, m:ss or h:mm:ss.
Duration? parseLength(String text) {
  final parts = text.trim().split(':');
  if (parts.length > 3) return null;
  var seconds = 0.0;
  for (final part in parts) {
    final value = double.tryParse(part.replaceAll(',', '.'));
    if (value == null || !value.isFinite || value < 0) return null;
    seconds = seconds * 60 + value;
  }
  return Duration(milliseconds: (seconds * 1000).round());
}

class LibraryFilter {
  const LibraryFilter({
    this.format,
    this.minBytes,
    this.maxBytes,
    this.minLength,
    this.maxLength,
    this.addedFrom,
    this.addedTo,
  });

  final String? format;
  final int? minBytes;
  final int? maxBytes;
  final Duration? minLength;
  final Duration? maxLength;
  final DateTime? addedFrom;

  /// The whole day is included.
  final DateTime? addedTo;

  bool get isActive =>
      format != null ||
      minBytes != null ||
      maxBytes != null ||
      minLength != null ||
      maxLength != null ||
      addedFrom != null ||
      addedTo != null;

  bool matches({
    required String extension,
    required int sizeBytes,
    required Duration? length,
    required DateTime added,
  }) {
    if (format != null && extension != format) return false;
    if (minBytes != null && sizeBytes < minBytes!) return false;
    if (maxBytes != null && sizeBytes > maxBytes!) return false;
    if (minLength != null || maxLength != null) {
      if (length == null) return false;
      if (minLength != null && length < minLength!) return false;
      if (maxLength != null && length > maxLength!) return false;
    }
    final local = added.toLocal();
    if (addedFrom != null && local.isBefore(addedFrom!)) return false;
    final to = addedTo;
    return to == null ||
        local.isBefore(DateTime(to.year, to.month, to.day + 1));
  }
}

class LibraryFilterPanel extends StatefulWidget {
  const LibraryFilterPanel({
    super.key,
    required this.formats,
    required this.onChanged,
  });

  final List<String> formats;
  final ValueChanged<LibraryFilter> onChanged;

  @override
  State<LibraryFilterPanel> createState() => _LibraryFilterPanelState();
}

class _LibraryFilterPanelState extends State<LibraryFilterPanel> {
  final _minSize = TextEditingController();
  final _maxSize = TextEditingController();
  final _minLength = TextEditingController();
  final _maxLength = TextEditingController();
  String? _format;
  int _sizeUnit = 1024;
  DateTime? _from;
  DateTime? _to;

  @override
  void dispose() {
    _minSize.dispose();
    _maxSize.dispose();
    _minLength.dispose();
    _maxLength.dispose();
    super.dispose();
  }

  int? _bytes(String text) {
    final value = double.tryParse(text.trim().replaceAll(',', '.'));
    return value == null || !value.isFinite || value < 0
        ? null
        : (value * _sizeUnit).round();
  }

  void _apply([VoidCallback? change]) {
    setState(() => change?.call());
    widget.onChanged(
      LibraryFilter(
        format: _format,
        minBytes: _bytes(_minSize.text),
        maxBytes: _bytes(_maxSize.text),
        minLength: parseLength(_minLength.text),
        maxLength: parseLength(_maxLength.text),
        addedFrom: _from,
        addedTo: _to,
      ),
    );
  }

  Future<void> _pickDate(DateTime? current, ValueChanged<DateTime> set) async {
    final date = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(1980),
      lastDate: DateTime(2200),
    );
    if (date != null && mounted) _apply(() => set(date));
  }

  Widget _field(
    TextEditingController controller,
    String label,
    bool Function(String) isValid, {
    String? hint,
  }) {
    final text = controller.text.trim();
    return SizedBox(
      width: 112,
      child: TextField(
        controller: controller,
        onChanged: (_) => _apply(),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: const OutlineInputBorder(),
          errorText: text.isEmpty || isValid(text)
              ? null
              : AppLocalizations.of(context)!.invalidValue,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final dates = DateFormat.yMd(Localizations.localeOf(context).toString());
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 16,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DropdownButton<String?>(
            value: _format,
            onChanged: (value) => _apply(() => _format = value),
            items: [
              DropdownMenuItem(child: Text(strings.allFormats)),
              for (final format in {...widget.formats, ?_format})
                DropdownMenuItem(value: format, child: Text(format)),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field(
                _minSize,
                strings.minimumSize,
                (text) => _bytes(text) != null,
              ),
              const SizedBox(width: 6),
              _field(
                _maxSize,
                strings.maximumSize,
                (text) => _bytes(text) != null,
              ),
              const SizedBox(width: 6),
              DropdownButton<int>(
                value: _sizeUnit,
                onChanged: (value) => _apply(() => _sizeUnit = value!),
                items: const [
                  DropdownMenuItem(value: 1024, child: Text('KB')),
                  DropdownMenuItem(value: 1024 * 1024, child: Text('MB')),
                ],
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field(
                _minLength,
                strings.minimumLength,
                (text) => parseLength(text) != null,
                hint: strings.lengthHint,
              ),
              const SizedBox(width: 6),
              _field(
                _maxLength,
                strings.maximumLength,
                (text) => parseLength(text) != null,
                hint: strings.lengthHint,
              ),
            ],
          ),
          OutlinedButton.icon(
            onPressed: () => _pickDate(_from, (date) => _from = date),
            icon: const Icon(Icons.calendar_today_outlined, size: 16),
            label: Text(
              strings.addedFrom(_from == null ? '—' : dates.format(_from!)),
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _pickDate(_to, (date) => _to = date),
            icon: const Icon(Icons.calendar_today_outlined, size: 16),
            label: Text(
              strings.addedTo(_to == null ? '—' : dates.format(_to!)),
            ),
          ),
          TextButton.icon(
            onPressed: () => _apply(() {
              _minSize.clear();
              _maxSize.clear();
              _minLength.clear();
              _maxLength.clear();
              _format = null;
              _from = null;
              _to = null;
            }),
            icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
            label: Text(strings.clearFilters),
          ),
        ],
      ),
    );
  }
}
