# Voice-Trace

Voice Trace is a planned cross-platform application for recording and archiving audio, transcribing speech, and managing transcript versions. The initial development focus is a desktop application for Windows and Linux, while preserving a path to Android, iOS, and macOS.

Flutter and Dart are selected for the cross-platform application shell and shared app logic. Windows is the first development target. The local user archive and SQLite catalog are recorded in [ADR 0002](docs/decisions/0002-local-archive-storage.hu.md); Windows x64 Whisper and FFmpeg runtimes are downloaded automatically as described in the [desktop README](apps/desktop/README.md).

## Documentation

- [Requirements index (Hungarian)](requirements/README.hu.md)
- [Requirements baseline v0.7 (Hungarian)](requirements/requirements-v0.7.hu.md)
- [Requirements discussion summary (Hungarian)](requirements/discussion-context.hu.md)
- [Repository structure (Hungarian)](docs/architecture/repository-structure.hu.md)
- [Flutter and Dart architecture decision (Hungarian)](docs/decisions/0001-flutter-dart-platform.hu.md)
- [PC application design (Hungarian)](docs/architecture/pc-application-design.hu.md)
- [Proposed development sequence (Hungarian)](docs/development/development-sequence.hu.md)
- [Versioning and Git development strategy (Hungarian)](docs/development/versioning-and-git-workflow.hu.md)
- [Windows development environment setup (Hungarian)](docs/development/windows-setup.hu.md)
- [Free Hungarian-capable STT models (Hungarian)](docs/research/free-stt-models.hu.md)