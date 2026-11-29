# Voice Trace Desktop

The first Voice Trace application target is a Windows desktop app built with Flutter and Dart. Linux and macOS desktop project folders are included for future builds.

## Run on Windows

Install the prerequisites in [the Windows development setup guide](../../docs/development/windows-setup.hu.md), then run these commands from this directory:

```powershell
flutter pub get
powershell -ExecutionPolicy Bypass -File ..\..\scripts\windows-build.ps1
```

The Windows development script passes the current Git branch and commit to the
application. They are shown in the **About** dialog together with the version,
build identifier, and channel.

Use **Settings** to choose a light or dark theme and an English or Hungarian
interface. Both choices apply immediately and last until the app closes. The
interface language is independent of the language detected in recordings.
Translations are maintained in `lib/l10n/app_*.arb`; Flutter generates the
localization API during the build.
Run `flutter gen-l10n` after editing translation files before running tests.

## Offline transcription

On Windows x64, the app automatically downloads the pinned CPU-only whisper.cpp runtime and FFmpeg when a Whisper model is first downloaded or selected. Internet access is needed for the initial downloads; subsequent transcription is offline. The tools are installed in the application support directory and their downloaded archives are verified with pinned SHA-256 checksums. The FFmpeg download is approximately 109 MiB, in addition to the model and temporary disk space.

1. Select **Models**, optionally filter by language, and select a model to inspect its supported languages. Download a model and click **Use model**. **Download all** downloads missing models sequentially after confirmation. Downloaded models can be removed individually.
2. Use the button next to the model selector to open the default speech language dialog and confirm a language. Import an audio file or add a folder, then use **Transcribe**. The dialog starts with the default model and language but allows either to be changed for that recording. Search for a spoken language by its English or native name, or choose automatic detection. The runtime converts audio to a temporary WAV and runs locally.
3. Use **View transcripts** on a recording to reopen saved transcript versions. Each version records the engine, model and language selection. With automatic detection, the detected language is saved when the runtime reports it; otherwise it is shown as unavailable. Older transcripts without language information are shown as unknown.

Models are downloaded from the source recommended by whisper.cpp and verified against its published SHA-1 checksums. The default model and speech language are remembered; per-recording choices do not change them. If a chosen model does not support the previous language, automatic detection is selected and a message is shown. Recordings with saved transcripts have a checked document icon; Whisper reports percentage progress during transcription, while audio conversion has an indeterminate indicator.

**Settings > Offline tools** allows overriding either executable or restoring automatic management. The custom Whisper executable must be compatible with the whisper.cpp CLI arguments; arbitrary STT engines are not yet supported. An existing valid `whisper-runtime.txt` selection is retained as a custom override. User-selected executables are never deleted.

The managed Whisper package is [whisper.cpp b5454](https://github.com/ggml-org/whisper.cpp/releases/tag/b5454), corresponding to v1.9.5 (MIT). The managed FFmpeg package is [Gyan.dev 9.0.2 essentials](https://www.gyan.dev/ffmpeg/builds/), a GPLv3 build downloaded directly from its publisher. Distribution of FFmpeg binaries requires separate license compliance review; the binary is not committed to this repository. Versions are updated deliberately with the application, not automatically to an untested latest release.

## Local recording

On Windows, use **Record** to capture the default microphone and **Stop recording** to finish. Recordings are mono 16 kHz PCM WAV files, written and flushed to disk throughout capture. They appear in the library after stopping and remain available on the next launch; incomplete files are retained after unexpected shutdowns. Windows microphone privacy settings must allow desktop apps to access the microphone. The app does not upload recordings.

The initial recording folder is `%USERPROFILE%\Voice Trace\Recordings`. Change it under **Settings > Recording folder**, or restore the default there. Changing the folder does not move or delete existing recordings; previously used folders remain in the library. Naming and date-based subfolders are not configurable yet. A single WAV file has a roughly 37-hour size limit at this format; continuous multi-day recording and voice activation need segment rotation and separate behavior decisions.

On Windows, the archive is created at `%USERPROFILE%\Voice Trace` on first app launch. It contains `VoiceTrace.sqlite` for folder references and transcript versions, and Whisper model files in `Models`; **Open library** opens this folder. Application data is not stored in the repository.

Voice Trace uses its own database and application support directory. Existing transcripts in this database are preserved when its schema is upgraded.

Added folders are remembered and their immediate audio files are rescanned every five seconds; subfolders are not scanned. Individual file imports remain in memory only. Removing a folder or file from the library does not delete its source. FFmpeg requires temporary disk space for the converted WAV. The current runtime uses CPU; memory and disk usage can be substantial for larger models.

## VS Code tasks

From the repository workspace, open **Terminal > Run Task...** and choose one of these:

- `Voice Trace: Build Windows (Release)` creates the release executable.
- `Voice Trace: Run Windows (Debug)` builds and launches the app for development.
- `Voice Trace: Analyze` and `Voice Trace: Test` run Flutter checks from this directory.
- `Voice Trace: Verify` runs both checks in sequence.
- `Voice Trace: New Feature Branch` asks for a lowercase hyphenated name, fetches
	`origin`, and creates the next `feature/Vxxx-<name>` branch from `origin/main`.
	It requires a clean working tree and working GitHub authentication.

The build task is also the default build task, available with **Ctrl+Shift+B**. Both tasks expect `flutter` to be available on `PATH`.

## Verify

```powershell
flutter analyze
flutter test
flutter build windows
```

For an opt-in end-to-end test that downloads the tiny model and transcribes the public whisper.cpp sample, set `WHISPER_TEST_ROOT` to the built whisper.cpp source directory and run `flutter test test/transcription_test.dart`. This test requires internet for the model download, FFmpeg on `PATH`, and the compiled runtime.
