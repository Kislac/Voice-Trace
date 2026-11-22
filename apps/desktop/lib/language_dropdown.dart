import 'package:material_ui/material_ui.dart';

import 'whisper_languages.dart';

class LanguageDropdown extends StatefulWidget {
  const LanguageDropdown({
    super.key,
    required this.languages,
    required this.label,
    required this.specialValue,
    required this.specialLabel,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    this.controller,
  });

  final List<WhisperLanguage> languages;
  final String label;
  final String specialValue;
  final String specialLabel;
  final String selected;
  final ValueChanged<String> onSelected;
  final bool enabled;
  final TextEditingController? controller;

  @override
  State<LanguageDropdown> createState() => _LanguageDropdownState();
}

class _LanguageDropdownState extends State<LanguageDropdown> {
  final _focus = FocusNode();
  late TextEditingController _controller;
  late String _selected;

  String get _selectedLabel {
    if (_selected == widget.specialValue) return widget.specialLabel;
    for (final language in widget.languages) {
      if (language.code == _selected) return language.label;
    }
    return widget.specialLabel;
  }

  @override
  void initState() {
    super.initState();
    _selected = widget.selected;
    _controller =
        widget.controller ?? TextEditingController(text: _selectedLabel);
    _focus.addListener(_handleFocus);
  }

  void _handleFocus() {
    if (_focus.hasFocus) {
      _controller.clear();
    } else {
      _controller.text = _selectedLabel;
    }
  }

  @override
  void didUpdateWidget(LanguageDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected ||
        (widget.selected == widget.specialValue &&
            widget.specialLabel != oldWidget.specialLabel)) {
      _selected = widget.selected;
      if (_controller.text != _selectedLabel && !_focus.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_focus.hasFocus) _controller.text = _selectedLabel;
        });
      }
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_handleFocus);
    _focus.dispose();
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) {
      if (_focus.hasFocus && _controller.text == _selectedLabel) {
        _controller.clear();
      }
    },
    child: DropdownMenu<String>(
      controller: _controller,
      focusNode: _focus,
      label: Text(widget.label),
      enabled: widget.enabled,
      enableFilter: true,
      requestFocusOnTap: true,
      menuHeight: 300,
      expandedInsets: EdgeInsets.zero,
      filterCallback: (entries, filter) {
        final query = filter.trim().toLowerCase();
        return entries
            .where(
              (entry) =>
                  entry.label.toLowerCase().contains(query) ||
                  entry.value == query,
            )
            .toList();
      },
      dropdownMenuEntries: [
        DropdownMenuEntry(
          value: widget.specialValue,
          label: widget.specialLabel,
        ),
        for (final language in widget.languages)
          DropdownMenuEntry(value: language.code, label: language.label),
      ],
      onSelected: (value) {
        if (value != null) {
          _selected = value;
          widget.onSelected(value);
        }
      },
    ),
  );
}
