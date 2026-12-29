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

### GPU acceleration

Local Whisper transcription uses voice activity detection (the [Silero VAD v5.1.2 model converted for whisper.cpp](https://huggingface.co/ggml-org/whisper-vad), MIT, under 1 MB, downloaded once and checksum-verified) to skip silence and most noise, where Whisper tends to invent text. It reduces but does not eliminate invented text, and very quiet speech can be skipped. A recording without detected speech gets an empty transcript. If the model cannot be downloaded, transcription continues without it and the app says so. It is not used with a custom Whisper executable or for OpenAI transcription.

With an NVIDIA GPU, the **Models** dialog offers the official CUDA 12.4 build of the same whisper.cpp release (about 650 MB to download, 1.2 GB on disk). Once installed it is used for all local transcription until it is unchecked or removed; a custom Whisper executable takes precedence. The download is checksum-verified and each unpacked file is recorded. Before use the files are checked against that record, hashing them again only if their metadata changed; a package failing the check is not used and has to be downloaded again. The transcription queue keeps one `whisper-server` process, listening on the loopback interface only, so that the model is loaded once rather than for every file. Files are processed one at a time, and the CPU thread and parallel file settings do not apply. The server stops when the queue ends, and cannot outlive the app. If it fails, the queue reports this and continues on the CPU. The first GPU run can take about a minute longer while kernels are compiled for newer cards.

1. Select **Models**, optionally filter by language, and click an installed model's row to select it; use its information button to inspect supported languages. Download a model and click **Use model**. Downloads are checksum-verified, and verification is recorded beside the model. Existing models without a record, and models whose file metadata has changed, are verified in the background before use. Unchanged models reuse the recorded verification across restarts, including between queued transcriptions. Metadata is a performance shortcut, not a guarantee against undetected modifications that preserve file metadata; delete the model and download it again if you suspect corruption. A failed verification is reported. **Download all** downloads missing models sequentially after confirmation; existing files are checked when selected, not by opening the chooser. Downloaded models can be removed individually.
2. Use the button next to the model selector to open the default speech language dialog and confirm a language. Use **Add** to choose audio files or a folder, then use **Transcribe**. The dialog starts with the default model and language but allows either to be changed for that recording. Search for a spoken language by its English or native name, or choose automatic detection. The runtime converts audio to a temporary WAV and runs locally.
   In **Settings**, choose an automatic or manual Whisper CPU thread budget and up to four simultaneous files. Automatic uses the detected logical processor count minus one, with a minimum of one; one file runs at a time by default. The thread budget is divided between workers, and limits their number. Multiple Whisper processes can use substantially more RAM, and FFmpeg conversion also consumes resources. Changes apply to the next individual transcription or queue run; custom Whisper executables must support `-t`.
   The queue button shows processed/total for all retained jobs; open it for succeeded, failed, running and waiting counts and per-file progress. Pausing allows active files to finish, without starting more. Interrupted work remains available for explicit resumption.
   The queue window separates pending work from completed and failed jobs and provides resume and pause controls. Remove individual non-running jobs without deleting recordings or transcripts. Use the retry button to return a failed job to waiting, then resume the queue if it is stopped. Running jobs cannot be removed.
3. Use **View transcripts** on a recording to reopen saved transcript versions. Each version records the engine, model and language selection. New Whisper transcriptions also store and display segment start/end times; segments do not necessarily correspond to sentences. The original full transcript remains available in each timed version. With automatic detection, the detected language is saved when the runtime reports it; otherwise it is shown as unavailable. Older transcripts without language information are shown as unknown; older versions without timing remain readable without invented timestamps.

Use **Edit transcript** in a saved version to correct its full text. **Save as new version** adds a manual version; it does not overwrite the source version or the audio. The new text has no segment timestamps because the original alignment may no longer be accurate. The source version retains its original segments and remains available for playback and export.

**Identical files.** Each transcript records the SHA-256 fingerprint of its audio. Files with identical content, including moved or renamed copies, show the same transcripts, and one transcription run processes them only once. Fingerprints of existing transcripts are added in the background from the files still present; a file moved or changed before that cannot be matched.

**Deleting transcripts.** **Delete version** removes one saved version. **Delete transcripts** removes the versions of the chosen models from the selected files or a folder. Deletion cannot be undone and also applies to identical copies; audio files and exported files are not touched.

Models are downloaded from the source recommended by whisper.cpp and verified against its published SHA-1 checksums. The default model and speech language are remembered; per-recording choices do not change them. If a chosen model does not support the previous language, automatic detection is selected and a message is shown. Recordings with saved transcripts have a checked document icon; Whisper reports percentage progress during transcription, while audio conversion has an indeterminate indicator.

**Settings > Offline tools** allows overriding either executable or restoring automatic management. The custom Whisper executable must support the whisper.cpp CLI arguments and produce both text and JSON segment output (`-otxt` and `-oj`); arbitrary STT engines are not yet supported. Missing or invalid segment output is reported as an error rather than saving fabricated timestamps. An existing valid `whisper-runtime.txt` selection is retained as a custom override. User-selected executables are never deleted.

The managed Whisper package is [whisper.cpp b5454](https://github.com/ggml-org/whisper.cpp/releases/tag/b5454), corresponding to v1.9.5 (MIT). The managed FFmpeg package is [Gyan.dev 9.0.2 essentials](https://www.gyan.dev/ffmpeg/builds/), a GPLv3 build downloaded directly from its publisher. Distribution of FFmpeg binaries requires separate license compliance review; the binary is not committed to this repository. Versions are updated deliberately with the application, not automatically to an untested latest release.

## Local recording

On Windows, use **Normal Record** to start a normal recording and **Stop recording** to save it. The normal live dialog also offers **Discard recording**, which asks for confirmation before stopping and deleting only that new recording; canceling the confirmation continues recording. If stopping fails, its partial WAV is kept for recovery. Recordings are mono 16 kHz PCM WAV files, written and flushed to disk throughout capture. Saved recordings appear in the library and remain available on the next launch; incomplete files are retained after unexpected shutdowns. Windows microphone privacy settings must allow desktop apps to access the microphone. Recordings are not uploaded by default; online transcription requires explicit opt-in.

The initial recording root is `%USERPROFILE%\Voice Trace\Recordings`. New normal and VAR profiles default to its `Normal` and `VAR` subfolders respectively. Change the root under **Settings > Recording folder**, or choose a destination in either recording setup dialog; existing saved profiles and recordings are not moved. Previously used folders remain in the library. Naming and date-based subfolders are not configurable yet. A single WAV file has a roughly 37-hour size limit at this format; continuous multi-day recording and voice activation need segment rotation and separate behavior decisions.

Each normal and VAR recording setup can choose a different installed Whisper model for optional offline automatic transcription. The choice is saved with that mode's profile and does not change the app-wide default model. Previously saved profiles without a model continue to use the app-wide selection. Recording remains available without an installed model.

The sidebar has separate **Normal Record** and **VAR Record** buttons. Each starts from its last successfully used profile, or opens its setup dialog on first use; the adjacent settings icon always opens that mode's setup. If a saved microphone is unavailable, the system default is selected and the change is shown. The updated profile is saved only after recording starts successfully. The microphone can also be changed in the recording window without replacing saved audio; in VAR mode, a successful change closes the current segment and begins monitoring the new input. Losing a microphone during recording still stops that recording.

Live transcription and automatic transcription after recording are separate options in both recording setups; both use the selected offline model. When live transcription is enabled, the recording window shows a live transcript from separate, roughly 10-second PCM windows. The title row shows the recording state, transcription modes and selected model; the microphone level, waveform and independently scrolling transcript follow in that order. Until speech is recognized, the text area shows how much audio is waiting; once text arrives, only that text is shown. VAR previews include only audio written to triggered segments; short segments are submitted when they close. A slow model can leave gaps in the live transcript. When the recording stops, the available live text is saved as a unique `.live-*.txt` file in the archive and as a separate, reopenable transcript version (except when a normal recording is discarded). If automatic transcription after recording is enabled, the complete transcript is processed separately after each recording or VAR segment closes; each completed automatic job keeps its own transcript version in the database. No text file is written for it; use export when a file is needed. For live files saved by earlier versions, open the recording's transcripts and choose **Add live transcript file** to link the file from the archive to that recording. No online live transcription is available yet.

## Online transcription (OpenAI)

Under **Settings > OpenAI transcription**, enter your own OpenAI API key and save it. The key is kept in Windows Credential Manager-backed secure storage, not in the archive or recording profile. **Check connection** performs a model metadata request without sending audio or incurring a transcription charge; success confirms access to `gpt-transcribe`, but not available credits, quota, or permission to complete a paid request. Replacing or removing the key revokes the previous check. Do not share or commit API keys.

Only after a successful check can you choose **OpenAI gpt-transcribe (online)** as the transcription model when transcribing saved files, individually or in a batch, or opt in to **Transcribe saved recording with OpenAI (online)** in either recording setup. The latter is separate from the offline and live checkboxes; a normal recording is uploaded after stopping, and each completed VAR segment can be uploaded separately. The app sends audio directly to OpenAI's file transcription API and saves the returned text as a separate transcript version. No online live transcription or speaker timestamps are provided. The original WAV is never overwritten. The queue checks the saved key again before upload; failed jobs can be retried explicitly. Files above the API's 25 MB limit are left locally and show a failed job rather than being uploaded; splitting or compression is not implemented yet.

Settings displays **estimated local OpenAI spending** for successful in-app requests using the published `gpt-transcribe` guide price of $0.0045 per audio minute. It uses reported duration when available, otherwise the recorded WAV duration. This is not a credit balance or official invoice: pricing can change, failed/interrupted requests might still incur charges, and other apps' usage is excluded. Check the linked OpenAI usage and billing page for authoritative figures. Retrying an interrupted or failed paid request may charge again.

On Windows, the archive is created at `%USERPROFILE%\Voice Trace` on first app launch. It contains `VoiceTrace.sqlite` for folder references and transcript versions, and Whisper model files in `Models`; **Open library** opens this folder. Application data is not stored in the repository.

Voice Trace uses its own database and application support directory. Existing transcripts in this database are preserved when its schema is upgraded.

Added folders and individual files are remembered. Added folders are scanned recursively, without following symbolic links, and refreshed every five seconds. Select a folder in the tree to view its files; **Show files in subfolders** includes descendants and shows their relative folder. The right-hand library list defaults to newest modified files first; click the Name, Format, Size, Length or Added column header to sort by it, and click again to reverse the order. **Filters** narrows the list by format, size range (KB or MB), length range (seconds, `m:ss` or `h:mm:ss`) and added date; a red dot marks active filters, also while the panel is closed. Lengths are read from WAV headers, or with FFmpeg for other formats; files of unknown length are hidden by a length filter. Individually added files appear under their parent folder without adding other files in that folder. Drag the divider to resize the folder pane. Overlapping sources are shown once. Removing an added folder or individual file from the library does not delete its source or transcript versions. Inaccessible paths are reported.

Use the transcript search button beside the filename filter to search the full text of every saved transcript version across recordings. Results show the recording, version and matching excerpt; selecting a result opens that version in the transcript history. The filename filter remains separate.

Select one or more files using the checkboxes, or use **Select all files** to add every file currently listed (following the folder, subfolder checkbox, filename filter and filters); **Clear selection** unchecks everything, including files that are currently hidden. The **Transcribe** menu offers **Transcribe selected**, **Current Folder only** and **Current Folder with subfolders**. The folder options are independent of the display checkbox and search filter. The confirmation shows the scope and file count; choose one model and language for the batch. Files are processed sequentially, and each successful transcription creates a new version.

**Processing queue** shows per-file state, progress when available, and errors. When transcribing, several models can be checked: each file is transcribed with every checked model into its own version, model by model, and only languages all checked offline models support are offered. A single file with a single model is transcribed directly; anything more goes through the queue. The checked models are remembered until another default model is chosen. A failed file does not prevent later files from running. **Pause after current file** leaves remaining jobs waiting. The queue survives an app restart, but does not resume automatically; select **Resume queue** to continue. **Cancel** stops the running transcription and removes all waiting and running jobs; recordings and finished transcripts are kept. An interrupted file starts again, while completed jobs are not repeated. Once nothing is left waiting or running, completed jobs are removed from the queue; failed ones stay for retry until the next batch is queued. Resume an existing unfinished queue before starting another batch. Originals and prior transcript versions are preserved.

Each saved transcript version has an **Export transcript** action. Select TXT, JSON, SRT or VTT and choose a destination. TXT contains the original full text; JSON contains the full text and stored segments. SRT and VTT require timed segments with nonempty text and positive duration; they are unavailable for older untimed versions. Export failures are reported. Subtitle text is normalized to avoid blank cue separators, and VTT markup characters are escaped.

Existing destination files offer skip, save with a new name, or explicit overwrite; batch exports also offer **Overwrite all** for the remaining conflicts of that run. Exports cannot be saved inside the archive or application support directory (except the archive's `Exports` subfolder), or to a symbolic-link target.

The **Export Transcript** menu offers **Export selected** (checked files, independent of the current view and search), **Current Folder only** and **Current Folder with subfolders** (independent of the display filter). The dialog shows the scope, the number of files to be written and the destination folder. The destination defaults to the `Exports` folder next to the archive database; use **Browse** to choose another one, which is remembered. The export defaults to the latest version and also offers all versions or an individual version for each file. With all versions in JSON format, you can write one file per recording (default) or a separate file per version.

Folder exports preserve subfolders relative to the selected folder. Selected-file exports preserve paths relative to the common parent on each volume. When files span volumes or network shares, each root gets a separate `volume-<hash>` folder, using SHA-256 of the normalized, case-insensitive root path. Destination filenames are the original audio filename followed by `.v`, the transcript ID and the format extension; IDs distinguish versions even when text and model match; a combined JSON file is named `<audio filename>.json`. The confirmation shows files without transcripts and selected transcript versions without timing. Untimed versions are skipped for SRT/VTT; failures and skips are reported per file and version. The result window shows the number of exported transcripts and the destination folder as a clickable link; successfully exported files are not listed. While exporting, a progress window shows how many files are done. **Cancel export** stops before the next file and keeps files already written. **Run in background** closes the window; the **Exporting** button on the main screen reopens it, and the results appear when the export finishes. Closing the application stops the export. If nothing is eligible, exporting is disabled. Existing files offer skip, rename, overwrite or overwrite all. Missing or inaccessible source folders are reported by the library; export covers the files currently discovered by it.

### JSON export schema

The UTF-8 JSON object has `schema_version` (integer, currently `1`), `transcript_id` (integer), `source_name` (audio filename only, without its absolute path), `engine`, `model`, `created_at`, `selected_language`, `detected_language`, `text`, and `segments`. Language values are strings or `null` when unavailable. The creation time is the stored timestamp string, not a playback offset. `segments` is an array of objects with integer `start_ms` and `end_ms` offsets relative to the audio and a `text` string; it is empty for untimed transcripts. Speaker identifiers are not currently stored or exported.

When the audio file is still present, an `audio` object is added with `file_name`, `format`, `size_bytes`, `modified_at` (UTC) and `duration_ms` (`null` if FFmpeg is unavailable or cannot read it). A combined file has `schema_version`, `source_name`, `audio` and a `versions` array whose items hold `transcript_id` and the per-version fields above.

### Playback

Use the play button on a recording to open its player and start playback. Pause or resume, adjust the volume, and click the waveform to seek; the elapsed-time marker moves across it. The timeline also supports arrow keys and accessible increase/decrease actions. Playback controls stay visible while the transcript scrolls independently. Choose a transcript version; timed segments are highlighted during playback and can be clicked to seek. The player follows the active segment automatically; manual scrolling turns following off, and **Follow transcript** turns it back on. Individual words are not highlighted: word-level timing is not stored. Older untimed versions remain readable without invented timing; model segments are not necessarily sentences. Closing the player stops playback and waveform generation.

Playback uses the Windows audio-only `media_kit`/libmpv backend. Automatic loading of adjacent external subtitles is disabled; the player displays versions from the local archive instead. Waveform generation separately uses the configured or already installed FFmpeg, streams decoded mono audio and keeps a bounded number of peaks; it does not modify the source. It does not automatically download offline tools: install a model to install the managed tools, or configure FFmpeg under **Settings > Offline tools**. A waveform failure is shown without disabling playback or seeking on the empty timeline. Waveforms are regenerated when the player opens. Codec support depends on the bundled playback backend and FFmpeg; decoding errors are reported.

The Windows plugin downloads a pinned 2023 libmpv audio binary during its first build and verifies it with the plugin's MD5 check. Building on a fresh machine therefore requires network access. Binary redistribution and the bundled libmpv/FFmpeg components' license obligations require review before release. Verified sentence-level alignment remains unimplemented. FFmpeg transcription requires temporary disk space for the converted WAV; larger models can require substantial CPU, memory and disk.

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

To run the timestamp integration test with existing local tools and a sample, set `VOICE_TRACE_TEST_WHISPER`, `VOICE_TRACE_TEST_FFMPEG`, `VOICE_TRACE_TEST_MODEL`, and `VOICE_TRACE_TEST_SAMPLE` to the respective executable, model, and audio file paths, then run `flutter test test/transcription_test.dart`. This test does not download tools or models.

For the local waveform test, set `VOICE_TRACE_TEST_FFMPEG` to an FFmpeg executable and run `flutter test test/waveform_test.dart`. To also verify native playback, first build Windows, set `LIBMPV_LIBRARY_PATH` to the built `libmpv-2.dll`, then run `flutter test test/native_audio_playback_test.dart`. These tests generate temporary synthetic audio and do not use personal recordings.
