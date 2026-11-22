import 'package:material_ui/material_ui.dart';

import 'whisper_languages.dart';

class LanguageDropdown extends StatelessWidget {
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
  Widget build(BuildContext context) => DropdownMenu<String>(
    initialSelection: selected,
    controller: controller,
    label: Text(label),
    enabled: enabled,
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
      DropdownMenuEntry(value: specialValue, label: specialLabel),
      for (final language in languages)
        DropdownMenuEntry(value: language.code, label: language.label),
    ],
    onSelected: (value) {
      if (value != null) onSelected(value);
    },
  );
}
