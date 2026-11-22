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

## Offline transcription

Install FFmpeg and build the CPU-only whisper.cpp runtime as described in the [Windows setup guide](../../docs/development/windows-setup.hu.md). FFmpeg must be on `PATH`. The runtime is selected separately and is not bundled with the app.

1. Select **Models**, download a multilingual Whisper model, and choose the built `whisper-cli.exe` with **Choose runtime**. Select the downloaded model and click **Use model**.
2. Import an audio file or add a folder, then use the **Transcribe** action on the recording. The runtime converts audio to a temporary WAV and runs locally.
3. Use **View transcripts** on a recording to reopen saved transcript versions. Each version records the engine and model.

Models are downloaded from the source recommended by whisper.cpp and verified against its published SHA-1 checksums. The models and runtime are MIT licensed. On Windows, the archive is created at `%USERPROFILE%\Voice Trace` on first app launch. It contains `catalog.sqlite` for folder references and transcript versions, and Whisper model files in `Models`; **Open library** opens this folder. The selected runtime path remains in the user's application support directory, and the selected `whisper-cli.exe` itself remains at its chosen location. On other platforms, models and the runtime selection remain in the application support directory. Application data is not stored in the repository. FFmpeg licensing depends on the selected build and configuration.

### Moving data from the previous name

The rename does not automatically move existing data. To retain an existing Windows library, close both versions and back up the old `%USERPROFILE%\Voice Archive` folder. Before starting Voice Trace for the first time, copy its contents, including `catalog.sqlite` and `Models`, to `%USERPROFILE%\Voice Trace`. Keep the old folder and the original recordings in place: the catalog stores absolute paths. If the destination already contains data, back it up and reconcile it manually rather than overwriting either library. Select the runtime again in **Models**, as application support settings may use a different location after the rename. On other platforms, models and runtime settings may likewise need to be reselected or downloaded again.

Added folders are remembered and their immediate audio files are rescanned every five seconds; subfolders are not scanned. Individual file imports remain in memory only. Removing a folder or file from the library does not delete its source. FFmpeg requires temporary disk space for the converted WAV. The current runtime uses CPU; memory and disk usage can be substantial for larger models.

## VS Code tasks

From the repository workspace, open **Terminal > Run Task...** and choose one of these:

- `Voice Trace: Build Windows (Release)` creates the release executable.
- `Voice Trace: Run Windows (Debug)` builds and launches the app for development.

The build task is also the default build task, available with **Ctrl+Shift+B**. Both tasks expect `flutter` to be available on `PATH`.

## Verify

```powershell
flutter analyze
flutter test
flutter build windows
```

For an opt-in end-to-end test that downloads the tiny model and transcribes the public whisper.cpp sample, set `WHISPER_TEST_ROOT` to the built whisper.cpp source directory and run `flutter test test/transcription_test.dart`. This test requires internet for the model download, FFmpeg on `PATH`, and the compiled runtime.
