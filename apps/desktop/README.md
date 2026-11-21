# Voice Archive Desktop

The first Voice Archive application target is a Windows desktop app built with Flutter and Dart. Linux and macOS desktop project folders are included for future builds.

## Run on Windows

Install the prerequisites in [the Windows development setup guide](../../docs/development/windows-setup.hu.md), then run these commands from this directory:

```powershell
flutter pub get
flutter run -d windows
```

The current first slice lets you choose multiple audio files and inspect them in an in-memory list. It does not yet persist the list or transcribe audio. Removing an item only removes its in-app reference; it does not delete the source file.

## Verify

```powershell
flutter analyze
flutter test
flutter build windows
```
