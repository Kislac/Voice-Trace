---
description: "Use when changing Voice Trace Windows Flutter app code or tests: preserve recordings, localized UI, theme semantics, and run focused Flutter checks."
applyTo: "apps/desktop/lib/**,apps/desktop/test/**,scripts/windows-build.ps1"
---

Follow the project rules in AGENTS.md. Keep shared behavior platform-independent and add Windows-specific behavior only where the current Windows app needs it.

For new or changed visible text, update the English and Hungarian ARB resources and regenerate localization before testing. Use semantic theme colors and check both light and dark states for UI changes.

Preserve original audio on every import, transcription, retry, and cleanup path. Keep STT engine behavior behind capabilities instead of assuming every provider supports the same features.

Run focused tests for the changed behavior, then run `flutter analyze` and `flutter test` from `apps/desktop`. The full suite includes an opt-in runtime integration test; do not enable its download-dependent mode by default. For Windows build changes, also run the Windows build task when the toolchain is available.