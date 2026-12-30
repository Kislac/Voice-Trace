import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse, ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:crypto/crypto.dart';
import 'package:voice_trace/runtime_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:voice_trace/archive_library.dart';
import 'package:voice_trace/folder_transcript_export.dart';
import 'package:voice_trace/l10n/app_localizations.dart';
import 'package:voice_trace/language_dropdown.dart';
import 'package:voice_trace/live_transcription.dart';
import 'package:voice_trace/local_recording.dart';
import 'package:voice_trace/main.dart';
import 'package:voice_trace/model_dialog.dart';
import 'package:voice_trace/openai_settings.dart';
import 'package:voice_trace/recording_setup_dialog.dart';
import 'package:voice_trace/transcript_delete_dialog.dart';
import 'package:voice_trace/transcript_export.dart';
import 'package:voice_trace/transcript_segment.dart';
import 'package:voice_trace/transcription_settings.dart';
import 'package:voice_trace/whisper_languages.dart';
import 'package:voice_trace/whisper_models.dart';

void main() {
  testWidgets('OpenAI settings require a saved and checked key', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: OpenAiSettings(archive: null)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No key saved'), findsOneWidget);
    final check = find.widgetWithText(OutlinedButton, 'Check connection');
    expect(tester.widget<OutlinedButton>(check).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'test-secret');
    await tester.pump();
    await tester.tap(find.text('Save key'));
    await tester.pumpAndSettle();
    expect(find.text('Key saved; connection not checked'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(check).onPressed, isNotNull);
    expect(find.text('test-secret'), findsNothing);
    await tester.tap(find.byTooltip('Remove saved key'));
    await tester.pumpAndSettle();
    expect(find.text('No key saved'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(check).onPressed, isNull);
  });

  testWidgets('VAR indicator distinguishes monitoring from active recording', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: RecordingStatusIndicator(recording: false)),
    );
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(home: RecordingStatusIndicator(recording: true)),
    );
    expect(find.byIcon(Icons.circle), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(
      const MaterialApp(home: RecordingStatusIndicator(recording: false)),
    );
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);
  });

  testWidgets('library detects incomplete WAV and recovers a separate copy', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory temporary;
    late Directory archiveDir;
    late Directory supportDir;
    late File source;
    late List<int> original;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp(
        'voice_trace_recovery_ui_',
      );
      archiveDir = Directory(p.join(temporary.path, 'archive'));
      supportDir = Directory(p.join(temporary.path, 'support'));
      await supportDir.create();
      source = File(p.join(archiveDir.path, 'Recordings', 'interrupted.wav'));
      await source.parent.create(recursive: true);
      final output = await source.open(mode: FileMode.write);
      final writer = WavFileWriter(output);
      writer.write(Uint8List.fromList([1, 2]));
      await output.writeFrom([3, 4]);
      await output.close();
      original = await source.readAsBytes();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(archiveDirectory: archiveDir, supportDirectory: supportDir),
    );
    Future<void> waitFor(Finder finder) async {
      for (var index = 0; index < 100 && finder.evaluate().isEmpty; index++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    await waitFor(find.text('1 incomplete WAV recording can be recovered'));
    expect(find.text('Recover copy'), findsOneWidget);
    await tester.tap(find.text('Recover copy'));
    await waitFor(find.text('interrupted-recovered.wav'));
    expect(find.text('interrupted-recovered.wav'), findsOneWidget);
    final recovered = File(
      p.join(source.parent.path, 'interrupted-recovered.wav'),
    );
    await tester.runAsync(() async {
      expect(await source.readAsBytes(), original);
      expect(await isRecoverableWavRecording(recovered), isFalse);
    });
  });

  testWidgets(
    'live VAR dialog can hide and reopen while controls remain active',
    (tester) async {
      final waveform = LiveRecordingWaveform();
      final recording = VoiceActivatedRecording(
        const VarProfile(directory: 'recordings', namePattern: 'VAR'),
      );
      final preview = ValueNotifier(const LiveTranscriptPreview());
      recording.level.value = 0.5;
      addTearDown(waveform.dispose);
      addTearDown(recording.level.dispose);
      addTearDown(preview.dispose);
      final thresholds = <double>[];
      final silenceTimes = <int>[];
      var stops = 0;
      var saves = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => LiveRecordingDialog(
                    waveform: waveform,
                    startedAt: DateTime.now(),
                    microphoneName: 'Rapoo Camera',
                    currentPath: () => null,
                    recordedDuration: () => Duration.zero,
                    isPaused: () => false,
                    isBusy: () => false,
                    onStop: () async {
                      stops++;
                      return true;
                    },
                    onPause: () async {},
                    varRecording: recording,
                    offlineTranscriptionModel: 'tiny',
                    livePreview: preview,
                    onThresholdChanged: thresholds.add,
                    onSilenceChanged: silenceTimes.add,
                    onVarSettingsSaved: () => saves++,
                  ),
                ),
                child: const Text('Reopen recording'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Reopen recording'));
      await tester.pumpAndSettle();
      expect(find.text('Input: 50%'), findsOneWidget);
      expect(find.text('VAR'), findsOneWidget);
      expect(find.text('Live waveform'), findsNothing);
      expect(find.text('Discard recording'), findsNothing);
      expect(find.byTooltip('Offline transcription'), findsOneWidget);
      expect(find.byTooltip('Transcription model: tiny'), findsOneWidget);
      expect(find.text('Live transcript preview'), findsNothing);
      expect(find.text('Using model: tiny'), findsNothing);
      expect(
        find.byKey(const ValueKey('recording-state-icon')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.mic_none_outlined), findsOneWidget);
      final waveformView = find.byKey(const ValueKey('live-waveform'));
      final previewSection = find.byKey(
        const ValueKey('live-transcript-preview'),
      );
      expect(
        tester.getTopLeft(waveformView).dy,
        greaterThan(tester.getBottomLeft(find.text('Input: 50%')).dy),
      );
      expect(
        tester.getTopLeft(previewSection).dy,
        greaterThan(tester.getBottomLeft(waveformView).dy),
      );
      preview.value = const LiveTranscriptPreview(
        backlog: Duration(seconds: 12),
      );
      await tester.pump();
      expect(
        find.text('Audio waiting for transcription: 12 s'),
        findsOneWidget,
      );
      preview.value = const LiveTranscriptPreview(
        text: 'Interim words',
        processing: true,
        skippedAudio: true,
        backlog: Duration(seconds: 12),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: previewSection,
          matching: find.text('Interim words'),
        ),
        findsOneWidget,
      );
      expect(find.text('Audio waiting for transcription: 12 s'), findsNothing);
      expect(find.textContaining('skipped in this preview'), findsNothing);
      expect(find.text('Transcribing a short audio window...'), findsNothing);
      expect(
        find.text('A complete transcript is processed after recording ends.'),
        findsNothing,
      );
      await tester.ensureVisible(find.byType(Slider).first);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Slider).first, const Offset(70, 0));
      await tester.ensureVisible(find.byType(Slider).last);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Slider).last, const Offset(50, 0));
      await tester.pump();
      expect(thresholds, isNotEmpty);
      expect(silenceTimes, isNotEmpty);
      expect(saves, 2);
      await tester.ensureVisible(find.byTooltip('Hide recording window'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hide recording window'));
      await tester.pumpAndSettle();
      expect(stops, 0);
      expect(find.byKey(const ValueKey('live-waveform')), findsNothing);
      await tester.tap(find.text('Reopen recording'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('live-waveform')), findsOneWidget);
      expect(find.text('Interim words'), findsOneWidget);
      final waveformTop = tester.getTopLeft(
        find.byKey(const ValueKey('live-waveform')),
      );
      preview.value = LiveTranscriptPreview(
        text:
            'Interim words ${List.filled(200, 'continued speech').join(' ')} final words',
      );
      await tester.pumpAndSettle();
      final transcriptScroll = tester.widget<SingleChildScrollView>(
        find.byKey(const ValueKey('live-transcript-scroll')),
      );
      expect(transcriptScroll.controller!.offset, greaterThan(0));
      expect(
        transcriptScroll.controller!.offset,
        transcriptScroll.controller!.position.maxScrollExtent,
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('live-waveform'))),
        waveformTop,
      );
      expect(
        tester.getBottomLeft(find.byKey(const ValueKey('live-waveform'))).dy,
        lessThan(tester.view.physicalSize.height),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('normal live dialog confirms discard separately from stop', (
    tester,
  ) async {
    final waveform = LiveRecordingWaveform();
    final recording = WavRecording(Directory('recordings'));
    addTearDown(waveform.dispose);
    addTearDown(recording.level.dispose);
    var paused = false;
    var stops = 0;
    var discards = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => LiveRecordingDialog(
                  waveform: waveform,
                  startedAt: DateTime.now(),
                  microphoneName: 'Rapoo Camera',
                  currentPath: () => p.join('recordings', 'take.wav'),
                  recordedDuration: () => Duration.zero,
                  isPaused: () => paused,
                  isBusy: () => false,
                  onStop: () async {
                    stops++;
                    return true;
                  },
                  onDiscard: () async {
                    discards++;
                    return true;
                  },
                  onPause: () async => paused = !paused,
                  normalRecording: recording,
                ),
              ),
              child: const Text('Open recording'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open recording'));
    await tester.pumpAndSettle();
    expect(find.text('take.wav'), findsOneWidget);
    expect(find.text('Recording'), findsOneWidget);
    final title = find.text('Normal recording');
    final statusIcon = find.byKey(const ValueKey('recording-state-icon'));
    expect(
      tester.getTopLeft(statusIcon).dx,
      greaterThan(tester.getTopRight(title).dx),
    );
    expect(
      tester.getTopLeft(find.text('Recording')).dx,
      greaterThan(tester.getTopRight(statusIcon).dx),
    );
    expect(
      find.descendant(of: statusIcon, matching: find.byIcon(Icons.circle)),
      findsOneWidget,
    );
    expect(find.byTooltip('Transcription off'), findsOneWidget);
    expect(find.byTooltip('No transcription model selected'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-waveform')), findsOneWidget);
    expect(find.text('Live waveform'), findsNothing);
    await tester.ensureVisible(find.text('Pause'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Paused'), findsOneWidget);
    expect(
      find.descendant(
        of: statusIcon,
        matching: find.byIcon(Icons.pause_circle_filled),
      ),
      findsOneWidget,
    );
    final pausedStatus = tester.widget<Text>(find.text('Paused'));
    expect(
      pausedStatus.style?.color,
      RecordingStatusColors.of(tester.element(find.text('Paused'))).paused,
    );
    await tester.tap(find.text('Discard recording'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Discard this recording? Its audio will be permanently deleted.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep recording'));
    await tester.pumpAndSettle();
    expect(discards, 0);
    expect(stops, 0);
    await tester.tap(find.text('Discard recording'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Discard recording'));
    await tester.pumpAndSettle();
    expect(discards, 1);
    expect(stops, 0);
    await tester.tap(find.text('Stop recording'));
    await tester.pump();
    expect(stops, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('live recording can switch microphones in normal and VAR modes', (
    tester,
  ) async {
    for (final voiceActivated in [false, true]) {
      final waveform = LiveRecordingWaveform();
      final normal = WavRecording(Directory('recordings'));
      final varRecording = VoiceActivatedRecording(
        const VarProfile(directory: 'recordings', namePattern: 'VAR'),
      );
      final selected = <String?>[];
      var fail = false;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => LiveRecordingDialog(
                    waveform: waveform,
                    startedAt: DateTime.now(),
                    microphoneName: null,
                    currentPath: () => null,
                    recordedDuration: () => Duration.zero,
                    isPaused: () => false,
                    isBusy: () => false,
                    onStop: () async => true,
                    onPause: () async {},
                    normalRecording: voiceActivated ? null : normal,
                    varRecording: voiceActivated ? varRecording : null,
                    loadInputDevices: () async => [
                      const InputDevice(
                        id: 'desk-input',
                        label: 'Desk microphone',
                      ),
                    ],
                    onMicrophoneChanged: (device) async {
                      if (fail) throw StateError('Input unavailable');
                      selected.add(device?.id);
                    },
                  ),
                ),
                child: const Text('Open recording'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open recording'));
      await tester.pumpAndSettle();
      final selector = find.byType(DropdownButtonFormField<String?>);
      await tester.ensureVisible(selector);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Desk microphone').last);
      await tester.pumpAndSettle();
      expect(selected, ['desk-input']);
      expect(
        tester.widget<DropdownButtonFormField<String?>>(selector).initialValue,
        'desk-input',
      );
      fail = true;
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('System default microphone').last);
      await tester.pumpAndSettle();
      expect(selected, ['desk-input']);
      expect(
        tester.widget<DropdownButtonFormField<String?>>(selector).initialValue,
        'desk-input',
      );
      expect(find.textContaining('Input unavailable'), findsOneWidget);
      fail = false;
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('System default microphone').last);
      await tester.pumpAndSettle();
      expect(selected, ['desk-input', null]);
      await tester.pumpWidget(const SizedBox.shrink());
      waveform.dispose();
      normal.level.dispose();
      varRecording.level.dispose();
    }
  });

  for (final locale in const [Locale('en'), Locale('hu')]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'waveform markers and transcript layout $locale $brightness',
        (tester) async {
          const recorderChannel = MethodChannel(
            'com.llfbandit.record/messages',
          );
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(recorderChannel, (_) async => null);
          addTearDown(
            () => TestDefaultBinaryMessengerBinding
                .instance
                .defaultBinaryMessenger
                .setMockMethodCallHandler(recorderChannel, null),
          );
          tester.view.physicalSize = const Size(1200, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final waveform = LiveRecordingWaveform();
          final recording = VoiceActivatedRecording(
            const VarProfile(directory: 'recordings', namePattern: 'VAR'),
          );
          addTearDown(waveform.dispose);
          addTearDown(recording.level.dispose);
          waveform.addPcm(Uint8List(20 * 800 * 2));
          waveform.startSegment(1);
          waveform.addPcm(Uint8List(20 * 800 * 2));
          waveform.endSegment();
          waveform.addPcm(Uint8List(20 * 800 * 2));
          final colors = ColorScheme.fromSeed(
            seedColor: Colors.teal,
            brightness: brightness,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(colorScheme: colors),
              locale: locale,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: LiveRecordingDialog(
                  waveform: waveform,
                  startedAt: DateTime.now(),
                  microphoneName: 'Test microphone',
                  currentPath: () => null,
                  recordedDuration: () => Duration.zero,
                  isPaused: () => false,
                  isBusy: () => false,
                  onStop: () async => true,
                  onPause: () async {},
                  varRecording: recording,
                  offlineTranscriptionModel: 'tiny',
                ),
              ),
            ),
          );
          final isHungarian = locale.languageCode == 'hu';
          final boundary = find.byKey(const ValueKey('live-waveform'));
          expect(find.byType(SegmentedButton<bool>), findsNothing);
          expect(
            find.byTooltip(
              isHungarian ? 'Offline átírás' : 'Offline transcription',
            ),
            findsOneWidget,
          );
          expect(
            find.byTooltip(
              isHungarian
                  ? 'Átírási modell: tiny'
                  : 'Transcription model: tiny',
            ),
            findsOneWidget,
          );
          expect(
            find.text(
              isHungarian ? '60 másodperccel ezelőtt' : '60 seconds ago',
            ),
            findsNothing,
          );
          expect(
            tester
                .getTopLeft(
                  find.byKey(const ValueKey('live-transcript-preview')),
                )
                .dy,
            greaterThan(tester.getBottomLeft(boundary).dy),
          );

          Future<void> expectMarker(double column, Color color) async {
            final render = tester.renderObject<RenderRepaintBoundary>(boundary);
            final matches = await tester.runAsync(() async {
              final image = await render.toImage();
              final bytes = (await image.toByteData(
                format: ImageByteFormat.rawRgba,
              ))!;
              final x =
                  (image.width *
                          (column +
                              LiveRecordingWaveform.maxColumns -
                              waveform.totalColumns) /
                          LiveRecordingWaveform.maxColumns)
                      .round();
              final expected = color.toARGB32();
              final result = List.generate(5, (offset) => x + offset - 2).any((
                pixel,
              ) {
                final index = (100 * image.width + pixel) * 4;
                return bytes.getUint8(index) == (expected >> 16) & 0xff &&
                    bytes.getUint8(index + 1) == (expected >> 8) & 0xff &&
                    bytes.getUint8(index + 2) == expected & 0xff;
              });
              image.dispose();
              return result;
            });
            expect(matches, isTrue);
          }

          await expectMarker(50, colors.tertiary);
          await expectMarker(100, colors.error);
          final render = tester.renderObject<RenderRepaintBoundary>(boundary);
          final axisTickVisible = await tester.runAsync(() async {
            final image = await render.toImage();
            final bytes = (await image.toByteData(
              format: ImageByteFormat.rawRgba,
            ))!;
            final tickX =
                (image.width *
                        (LiveRecordingWaveform.maxColumns -
                            waveform.totalColumns) /
                        LiveRecordingWaveform.maxColumns)
                    .round();
            final outline = colors.outline.toARGB32();
            final visible = List.generate(5, (offset) => tickX + offset - 2)
                .any((pixel) {
                  final index = (110 * image.width + pixel) * 4;
                  return (bytes.getUint8(index) - ((outline >> 16) & 0xff))
                              .abs() +
                          (bytes.getUint8(index + 1) - ((outline >> 8) & 0xff))
                              .abs() +
                          (bytes.getUint8(index + 2) - (outline & 0xff)).abs() <
                      90;
                });
            image.dispose();
            return visible;
          });
          expect(axisTickVisible, isTrue);
          waveform.addPcm(Uint8List(800 * 2));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 25));
          await expectMarker(50, colors.tertiary);
          await expectMarker(100, colors.error);
        },
      );
    }
  }

  test('exit waits for recording shutdown and cancels on failure', () async {
    final closing = Completer<bool>();
    var stoppedVar = false;
    expect(
      await requestRecordingExit(busy: true, stopNormal: () async => true),
      AppExitResponse.cancel,
    );

    final decision = requestRecordingExit(
      busy: false,
      stopNormal: () => closing.future,
      stopVar: () async {
        stoppedVar = true;
        return true;
      },
    );
    expect(stoppedVar, isFalse);
    closing.complete(true);
    expect(await decision, AppExitResponse.exit);
    expect(stoppedVar, isTrue);

    expect(
      await requestRecordingExit(
        busy: false,
        stopNormal: () async => false,
        stopVar: () async => throw StateError('VAR must not stop'),
      ),
      AppExitResponse.cancel,
    );
    expect(
      await requestRecordingExit(busy: false, stopVar: () async => false),
      AppExitResponse.cancel,
    );
  });

  testWidgets('idle application responds to exit request', (tester) async {
    await tester.pumpWidget(const VoiceTraceApp(initializeStorage: false));
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('VAR monitoring settings apply threshold and silence live', (
    tester,
  ) async {
    final level = ValueNotifier<double>(0.2);
    addTearDown(level.dispose);
    VarProfile? result;
    final thresholds = <double>[];
    final silenceTimes = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showDialog<VarProfile>(
                context: context,
                builder: (context) => VarMonitoringDialog(
                  profile: const VarProfile(
                    directory: 'recordings',
                    namePattern: 'VAR',
                  ),
                  level: level,
                  onThresholdChanged: thresholds.add,
                  onSilenceChanged: silenceTimes.add,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Activation threshold: 15%'), findsOneWidget);
    expect(find.text('Close after: 3 seconds of silence'), findsOneWidget);
    await tester.drag(find.byType(Slider).first, const Offset(70, 0));
    await tester.drag(find.byType(Slider).last, const Offset(50, 0));
    await tester.pumpAndSettle();
    expect(thresholds, isNotEmpty);
    expect(silenceTimes, isNotEmpty);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(result?.threshold, thresholds.last);
    expect(result?.silenceSeconds, silenceTimes.last);
  });

  testWidgets('VAR setup uses separate defaults in both languages and themes', (
    tester,
  ) async {
    for (final locale in [const Locale('en'), const Locale('hu')]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        RecordingProfile? result;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: ThemeData(brightness: brightness),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async =>
                      result = await showDialog<RecordingProfile>(
                        context: context,
                        builder: (context) => RecordingSetupDialog(
                          voiceActivated: true,
                          initialProfile: const VarProfile(
                            directory: 'C:\\Recordings',
                            namePattern: 'VAR-[00001]',
                          ),
                          defaultDirectory: Directory('C:\\Recordings'),
                          loadInputDevices: () async => [
                            const InputDevice(
                              id: 'desk-input',
                              label: 'Desk microphone',
                            ),
                          ],
                        ),
                      ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final strings = lookupAppLocalizations(locale);
        expect(find.text(strings.varRecording), findsOneWidget);
        expect(find.text(strings.varThreshold(15)), findsOneWidget);
        expect(find.text(strings.inputLevelPercent(0)), findsOneWidget);
        expect(find.text(strings.varPrebuffer(1000)), findsOneWidget);
        expect(find.text(strings.varSilence(3)), findsOneWidget);
        expect(find.byType(Slider), findsNWidgets(3));
        await tester.tap(
          find.widgetWithText(FilledButton, strings.startRecording),
        );
        await tester.pumpAndSettle();
        expect(result, isA<VarProfile>());
        expect((result! as VarProfile).prebufferMilliseconds, 1000);
        expect((result! as VarProfile).silenceSeconds, 3);
        expect(result!.autoTranscribe, isFalse);
      }
    }
  });

  testWidgets('offline and online recording opt-ins are independent', (
    tester,
  ) async {
    for (final locale in [const Locale('en'), const Locale('hu')]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        for (final voiceActivated in [false, true]) {
          RecordingProfile? result;
          String? modelName;
          var onlineVerified = false;
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              theme: ThemeData(brightness: brightness),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async =>
                        result = await showDialog<RecordingProfile>(
                          context: context,
                          builder: (context) => RecordingSetupDialog(
                            voiceActivated: voiceActivated,
                            offlineModelName: modelName,
                            offlineModels: modelName == null
                                ? []
                                : ['tiny', 'base'],
                            onlineAvailable: onlineVerified,
                            initialProfile: voiceActivated
                                ? const VarProfile(
                                    directory: 'C:\\Recordings',
                                    namePattern: 'VAR',
                                  )
                                : const RecordingProfile(
                                    directory: 'C:\\Recordings',
                                    namePattern: 'Recording',
                                  ),
                            defaultDirectory: Directory('C:\\Recordings'),
                            loadInputDevices: () async => [
                              const InputDevice(
                                id: 'desk',
                                label: 'Desk microphone',
                              ),
                            ],
                          ),
                        ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          final strings = lookupAppLocalizations(locale);
          final checkbox = find.widgetWithText(
            CheckboxListTile,
            strings.autoTranscribeRecording,
          );
          final liveCheckbox = find.widgetWithText(
            CheckboxListTile,
            strings.liveTranscribeRecording,
          );
          final onlineCheckbox = find.widgetWithText(
            CheckboxListTile,
            strings.onlineTranscribeRecording,
          );
          await tester.ensureVisible(checkbox);
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
          expect(tester.widget<CheckboxListTile>(checkbox).onChanged, isNull);
          expect(
            tester.widget<CheckboxListTile>(liveCheckbox).onChanged,
            isNull,
          );
          expect(tester.widget<CheckboxListTile>(onlineCheckbox).onChanged,
              isNull);
          expect(
            find.text(strings.autoTranscribeRequiresModel),
            findsOneWidget,
          );
          await tester.tap(find.text(strings.cancel));
          await tester.pumpAndSettle();

          modelName = 'tiny';
          onlineVerified = true;
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(checkbox);
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
          expect(tester.widget<CheckboxListTile>(liveCheckbox).value, isFalse);
            expect(tester.widget<CheckboxListTile>(onlineCheckbox).value,
              isFalse);
          expect(
            find.text(strings.autoTranscribeModel('tiny')),
            findsOneWidget,
          );
          await tester.ensureVisible(find.text(strings.whisperModel('tiny')));
          await tester.tap(find.text(strings.whisperModel('tiny')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(strings.whisperModel('base')).last);
          await tester.pumpAndSettle();
          expect(
            find.text(strings.autoTranscribeModel('base')),
            findsOneWidget,
          );
          await tester.ensureVisible(liveCheckbox);
          await tester.pumpAndSettle();
          await tester.tap(liveCheckbox);
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(liveCheckbox).value, isTrue);
          expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
          await tester.tap(checkbox);
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(checkbox).value, isTrue);
            await tester.ensureVisible(onlineCheckbox);
            await tester.pumpAndSettle();
            await tester.tap(onlineCheckbox);
            await tester.pumpAndSettle();
            expect(tester.widget<CheckboxListTile>(onlineCheckbox).value,
              isTrue);
          await tester.tap(
            find.widgetWithText(FilledButton, strings.startRecording),
          );
          await tester.pumpAndSettle();
          expect(result?.autoTranscribe, isTrue);
          expect(result?.liveTranscribe, isTrue);
          expect(result?.offlineModelId, 'base');
          expect(result?.onlineTranscribe, isTrue);
        }
      }
    }
  });

  testWidgets(
    'normal recording setup validates names in both languages and themes',
    (tester) async {
      for (final locale in [const Locale('en'), const Locale('hu')]) {
        for (final brightness in [Brightness.light, Brightness.dark]) {
          RecordingProfile? result;
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              theme: ThemeData(brightness: brightness),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async =>
                        result = await showDialog<RecordingProfile>(
                          context: context,
                          builder: (context) => RecordingSetupDialog(
                            initialProfile: const RecordingProfile(
                              directory: 'C:\\Recordings',
                              namePattern: RecordingProfile.defaultPattern,
                              microphoneId: 'missing-input',
                              microphoneName: 'Old microphone',
                            ),
                            defaultDirectory: Directory('C:\\Recordings'),
                            loadInputDevices: () async => [
                              const InputDevice(
                                id: 'desk-input',
                                label: 'Desk microphone',
                              ),
                            ],
                          ),
                        ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          final strings = lookupAppLocalizations(locale);
          expect(find.text(strings.normalRecording), findsOneWidget);
          expect(find.text(strings.recordingWavFormat), findsOneWidget);
          expect(
            find.text(strings.microphoneFallback('Old microphone')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<DropdownButtonFormField<String?>>(
                  find.byType(DropdownButtonFormField<String?>),
                )
                .initialValue,
            isNull,
          );
          expect(
            tester
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, strings.startRecording),
                )
                .onPressed,
            isNotNull,
          );
          await tester.ensureVisible(
            find.byType(DropdownButtonFormField<String?>),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byType(DropdownButtonFormField<String?>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Desk microphone').last);
          await tester.pumpAndSettle();
          expect(
            find.text(strings.microphoneFallback('Old microphone')),
            findsNothing,
          );
          await tester.enterText(find.byType(TextField), 'bad/name');
          await tester.pumpAndSettle();
          expect(find.text(strings.invalidRecordingName), findsOneWidget);
          expect(
            tester
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, strings.startRecording),
                )
                .onPressed,
            isNull,
          );
          await tester.enterText(find.byType(TextField), 'Meeting-[00001]');
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(FilledButton, strings.startRecording),
          );
          await tester.pumpAndSettle();
          expect(result?.namePattern, 'Meeting-[00001]');
          expect(result?.microphoneId, 'desk-input');
          expect(result?.microphoneName, 'Desk microphone');
        }
      }
    },
  );

  testWidgets('VAR setup replaces an unavailable saved microphone', (
    tester,
  ) async {
    VarProfile? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showDialog<VarProfile>(
                context: context,
                builder: (context) => RecordingSetupDialog(
                  voiceActivated: true,
                  initialProfile: const VarProfile(
                    directory: 'C:\\Recordings',
                    namePattern: 'VAR-[00001]',
                    microphoneId: 'old-input',
                    microphoneName: 'Old microphone',
                  ),
                  defaultDirectory: Directory('C:\\Recordings'),
                  loadInputDevices: () async => [
                    const InputDevice(
                      id: 'desk-input',
                      label: 'Desk microphone',
                    ),
                  ],
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Old microphone is unavailable. System default microphone selected.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Record'));
    await tester.pumpAndSettle();
    expect(result?.microphoneId, isNull);
    expect(result?.microphoneName, isNull);
    expect(result?.namePattern, 'VAR-[00001]');
  });

  testWidgets('batch version choices are localized in both themes', (
    tester,
  ) async {
    const timed = ExportTranscript(
      id: 2,
      sourceName: 'a.wav',
      engine: 'test',
      model: 'new',
      createdAt: '2026-01-02',
      text: 'new',
      segments: [TranscriptSegment(startMs: 1, endMs: 2, text: 'word')],
    );
    const old = ExportTranscript(
      id: 1,
      sourceName: 'a.wav',
      engine: 'test',
      model: 'old',
      createdAt: '2026-01-01',
      text: 'old',
      segments: [],
    );
    for (final locale in [const Locale('en'), const Locale('hu')]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: ThemeData(brightness: brightness),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: FolderExportDialog(
                key: ValueKey('$locale-$brightness'),
                scope: 'scope',
                selectedFiles: false,
                destination: r'C:\exports',
                pickDirectory: (_) async => null,
                sources: const [
                  BatchExportSource(
                    audioPath: r'C:\audio\a.wav',
                    versions: [timed, old],
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final all = locale.languageCode == 'hu'
            ? 'Összes verzió'
            : 'All versions';
        final individual = locale.languageCode == 'hu'
            ? 'Választás fájlonként'
            : 'Choose per file';
        await tester.tap(
          find.byType(DropdownButtonFormField<BatchVersionMode>),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(all).last);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            locale.languageCode == 'hu'
                ? 'Időzítés nélküli átiratok'
                : 'Transcripts without timing',
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.byType(DropdownButtonFormField<BatchVersionMode>),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(individual).last);
        await tester.pumpAndSettle();
        expect(find.textContaining('test / new'), findsOneWidget);
      }
    }
  });

  testWidgets('selected export supports all versions and per-file selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory temporary;
    late Directory archiveDir;
    late Directory support;
    late Directory target;
    late String first;
    late String second;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp('selected_export_ui_');
      archiveDir = Directory(p.join(temporary.path, 'archive'));
      support = await Directory(p.join(temporary.path, 'support')).create();
      target = await Directory(p.join(temporary.path, 'dest')).create();
      final root = await Directory(p.join(temporary.path, 'recordings'))
          .create();
      final sub = await Directory(p.join(root.path, 'sub')).create();
      first = p.join(root.path, 'a.wav');
      second = p.join(sub.path, 'b.wav');
      await File(first).writeAsString('audio a');
      await File(second).writeAsString('audio b');
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.saveFolders([root.path]);
      await archive.saveTranscript(
        audioPath: first,
        engine: 'test',
        model: 'a-old',
        text: 'a old',
      );
      await archive.saveTranscript(
        audioPath: first,
        engine: 'test',
        model: 'a-new',
        text: 'a new',
        segments: const [
          TranscriptSegment(startMs: 100, endMs: 300, text: 'a timed'),
        ],
      );
      await archive.saveTranscript(
        audioPath: second,
        engine: 'test',
        model: 'b-old',
        text: 'b old',
        segments: const [
          TranscriptSegment(startMs: 100, endMs: 300, text: 'b timed'),
        ],
      );
      await archive.saveTranscript(
        audioPath: second,
        engine: 'test',
        model: 'b-new',
        text: 'b new',
      );
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(
        archiveDirectory: archiveDir,
        supportDirectory: support,
        exportFolderPicker: () async => target.path,
      ),
    );
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump(const Duration(milliseconds: 300));
    }

    await waitFor(find.text('a.wav'));
    for (final name in ['a.wav', 'b.wav']) {
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is Checkbox && widget.semanticLabel == 'Select $name',
        ),
      );
      await tester.pump();
    }
    await tester.tap(find.text('Export Transcript'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export selected (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Latest version'), findsOneWidget);
    expect(find.text('Files to export: 2'), findsOneWidget);
    expect(find.text(p.join(archiveDir.path, 'Exports')), findsOneWidget);
    await tester.tap(find.text('Browse…'));
    await tester.pumpAndSettle();
    expect(find.text(target.path), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<BatchVersionMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All versions').last);
    await tester.pumpAndSettle();
    expect(find.text('One file per recording'), findsOneWidget);
    expect(find.text('Files to export: 2'), findsOneWidget);
    expect(
      find.textContaining(
        'Transcripts without timing (skipped for SRT/VTT): 2.',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byType(DropdownButtonFormField<TranscriptExportFormat>),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('SRT').last);
    await tester.pumpAndSettle();
    expect(find.text('One file per recording'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Export'));
    await waitFor(find.text('Run in background'));
    await tester.tap(find.text('Run in background'));
    await tester.pumpAndSettle();
    expect(find.byType(ExportProgressDialog), findsNothing);
    await tester.tap(find.textContaining('Exporting '));
    await tester.pumpAndSettle();
    expect(find.byType(ExportProgressDialog), findsOneWidget);
    await waitFor(find.text('Selected-file export results'));
    expect(find.byType(ExportProgressDialog), findsNothing);
    expect(find.text('2 transcripts exported.'), findsOneWidget);
    expect(find.textContaining('Skipped: no timing.'), findsNWidgets(2));
    final firstFiles = await tester.runAsync(
      () => target
          .list(recursive: true)
          .where((entity) => entity is File)
          .toList(),
    );
    expect(firstFiles, hasLength(2));
    expect(
      firstFiles!.any((file) => p.basename(p.dirname(file.path)) == 'sub'),
      isTrue,
    );
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();
    Future<void> exportChosenVersion({
      required String rememberedMode,
      required String rememberedFormat,
    }) async {
      await tester.tap(find.text('Export Transcript'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export selected (2)'));
      await waitFor(find.byType(FolderExportDialog));
      // The browsed folder is remembered for the next export.
      expect(find.text(target.path), findsOneWidget);
      // So are the options of the last started export.
      expect(find.text(rememberedMode), findsOneWidget);
      expect(find.text(rememberedFormat), findsOneWidget);
      await tester.tap(
        find.byType(DropdownButtonFormField<TranscriptExportFormat>),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('JSON').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<BatchVersionMode>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose per file').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(first)));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('test / a-old').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Export'));
    }

    await exportChosenVersion(
      rememberedMode: 'All versions',
      rememberedFormat: 'SRT',
    );
    await waitFor(find.text('Selected-file export results'));
    expect(find.text('2 transcripts exported.'), findsOneWidget);
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();
    await exportChosenVersion(
      rememberedMode: 'Choose per file',
      rememberedFormat: 'JSON',
    );
    await waitFor(find.text('Overwrite all'));
    await tester.tap(find.text('Cancel export').last);
    await waitFor(find.text('Selected-file export results'));
    expect(find.textContaining('Export cancelled.'), findsOneWidget);
    expect(find.byType(ExportProgressDialog), findsNothing);
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();
    await exportChosenVersion(
      rememberedMode: 'Choose per file',
      rememberedFormat: 'JSON',
    );
    await waitFor(find.text('Overwrite all'));
    await tester.tap(find.text('Overwrite all'));
    await waitFor(find.text('Selected-file export results'));
    expect(find.text('2 transcripts exported.'), findsOneWidget);
    final jsonFiles = await tester.runAsync(() async {
      final files = await target
          .list(recursive: true)
          .where((entity) => entity is File && entity.path.endsWith('.json'))
          .toList();
      return Future.wait(
        files.map(
          (file) async =>
              jsonDecode(await File(file.path).readAsString())
                  as Map<String, dynamic>,
        ),
      );
    });
    expect(
      jsonFiles!.map((item) => item['text']),
      containsAll(['a old', 'b new']),
    );
    expect(await tester.runAsync(() => File(first).readAsString()), 'audio a');
  });

  testWidgets('exports the latest folder transcripts recursively', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory temporary;
    late Directory archiveDir;
    late Directory supportDir;
    late Directory destination;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp('folder_export_ui_');
      final source = await Directory(p.join(temporary.path, 'recordings'))
          .create();
      final child = await Directory(p.join(source.path, 'child')).create();
      archiveDir = Directory(p.join(temporary.path, 'archive'));
      supportDir = await Directory(p.join(temporary.path, 'support')).create();
      destination = await Directory(p.join(temporary.path, 'export')).create();
      final first = File(p.join(source.path, 'first.wav'));
      final second = File(p.join(child.path, 'second.wav'));
      final missing = File(p.join(child.path, 'missing.wav'));
      for (final file in [first, second, missing]) {
        // Identical content would share transcripts.
        await file.writeAsString('audio ${p.basename(file.path)}');
      }
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.saveFolders([source.path]);
      await archive.saveTranscript(
        audioPath: first.path,
        engine: 'test',
        model: 'model',
        text: 'old',
      );
      await archive.saveTranscript(
        audioPath: first.path,
        engine: 'test',
        model: 'model',
        text: 'latest',
      );
      await archive.saveTranscript(
        audioPath: second.path,
        engine: 'test',
        model: 'model',
        text: 'second',
      );
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(
        archiveDirectory: archiveDir,
        supportDirectory: supportDir,
        exportFolderPicker: () async => destination.path,
      ),
    );
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump(const Duration(milliseconds: 300));
    }

    await waitFor(find.text('recordings'));
    await tester.tap(find.text('recordings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export Transcript'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Current Folder only'));
    await waitFor(find.textContaining('Files without transcripts:'));
    expect(
      find.textContaining('Files without transcripts: 0.'),
      findsOneWidget,
    );
    expect(find.text('Files to export: 1'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export Transcript'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Current Folder with subfolders'));
    await waitFor(find.textContaining('Files without transcripts: 1.'));
    expect(
      find.textContaining(
        'Transcripts without timing (skipped for SRT/VTT): 2.',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byType(DropdownButtonFormField<TranscriptExportFormat>),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('SRT').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing can be exported'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Export'),
    );
    expect(continueButton.onPressed, isNull);
    await tester.tap(
      find.byType(DropdownButtonFormField<TranscriptExportFormat>),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Browse…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Export'));
    await waitFor(find.text('Folder export results'));
    expect(find.text('2 transcripts exported.'), findsOneWidget);
    expect(find.textContaining('Skipped: no transcript.'), findsOneWidget);
    expect(find.textContaining('.wav.v'), findsNothing);
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    String? opened;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (
      call,
    ) async {
      if (call.method == 'launch') {
        opened = (call.arguments as Map)['url'] as String;
      }
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        launcher,
        null,
      ),
    );
    await tester.tap(find.widgetWithText(TextButton, destination.path));
    await tester.pumpAndSettle();
    expect(opened, Uri.file(destination.path).toString());
    final files = await tester.runAsync(
      () async => destination
          .list(recursive: true)
          .where((entity) => entity is File)
          .toList(),
    );
    expect(files, hasLength(2));
    final jsonFiles = await tester.runAsync(
      () async => Future.wait(
        files!.map(
          (file) async =>
              jsonDecode(await File(file.path).readAsString())
                  as Map<String, dynamic>,
        ),
      ),
    );
    expect(
      jsonFiles!.map((item) => item['text']),
      containsAll(['latest', 'second']),
    );
    expect(
      files!.any((file) => p.basename(p.dirname(file.path)) == 'child'),
      isTrue,
    );
  });

  testWidgets('export formats respect timing in both languages and themes', (
    tester,
  ) async {
    for (final locale in [const Locale('en'), const Locale('hu')]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        for (final hasTiming in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              theme: ThemeData(brightness: brightness),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: TranscriptExportDialog(
                  key: ValueKey('$locale-$brightness-$hasTiming'),
                  hasTiming: hasTiming,
                ),
              ),
            ),
          );
          expect(find.text('JSON'), findsOneWidget);
          expect(
            find.text(
              locale.languageCode == 'hu'
                  ? 'Az SRT és VTT szegmensidőzítést igényel. Ehhez a verzióhoz TXT vagy JSON használható.'
                  : 'SRT and VTT require segment timing. Use TXT or JSON for this version.',
            ),
            hasTiming ? findsNothing : findsOneWidget,
          );
          await tester.tap(
            find.byType(DropdownButtonFormField<TranscriptExportFormat>),
          );
          await tester.pumpAndSettle();
          final items = tester
              .widgetList<DropdownMenuItem<TranscriptExportFormat>>(
                find.byType(DropdownMenuItem<TranscriptExportFormat>),
              );
          for (final format in TranscriptExportFormat.values) {
            expect(
              items.where((item) => item.value == format).last.enabled,
              hasTiming || !exportRequiresTiming(format),
            );
          }
          await tester.tapAt(const Offset(5, 5));
          await tester.pumpAndSettle();
        }
      }
    }
  });

  testWidgets('exports a chosen transcript version and handles conflicts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory temporary;
    late Directory archiveDir;
    late Directory supportDir;
    late String audioPath;
    late String destination;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp(
        'voice_trace_export_ui_',
      );
      archiveDir = Directory(p.join(temporary.path, 'archive'));
      supportDir = Directory(p.join(temporary.path, 'support'));
      await supportDir.create();
      audioPath = p.join(temporary.path, 'source.wav');
      await File(audioPath).writeAsString('original audio');
      destination = p.join(temporary.path, 'output.json');
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.addIndividualFiles([audioPath]);
      await archive.saveTranscript(
        audioPath: audioPath,
        engine: 'legacy',
        model: 'old',
        text: 'older text',
      );
      await archive.saveTranscript(
        audioPath: audioPath,
        engine: 'test',
        model: 'model',
        text: 'full text',
        segments: const [
          TranscriptSegment(startMs: 200, endMs: 1500, text: 'hello'),
        ],
      );
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(
        archiveDirectory: archiveDir,
        supportDirectory: supportDir,
        exportDestinationPicker: (format, suggestedName) async => destination,
      ),
    );
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump(const Duration(milliseconds: 300));
    }

    await waitFor(find.byTooltip('Transcript available'));
    await tester.tap(find.byTooltip('Transcript available'));
    await waitFor(find.text('test / model'));
    await tester.tap(find.text('test / model'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export transcript'));
    await tester.pumpAndSettle();
    expect(find.text('JSON'), findsOneWidget);
    await tester.tap(find.text('Choose save location'));
    await waitFor(find.textContaining('Transcript exported to'));
    expect(find.textContaining('Transcript exported to'), findsOneWidget);
    final first = await tester.runAsync(
      () async =>
          jsonDecode(await File(destination).readAsString())
              as Map<String, dynamic>,
    );
    expect(first!['source_name'], 'source.wav');
    expect(first['segments'], hasLength(1));
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('legacy / old'));
    await tester.pumpAndSettle();
    expect(find.text('Export transcript'), findsNWidgets(2));
    destination = p.join(temporary.path, 'legacy.json');
    final legacyTile = find.ancestor(
      of: find.text('legacy / old'),
      matching: find.byType(ExpansionTile),
    );
    await tester.tap(
      find.descendant(of: legacyTile, matching: find.text('Export transcript')),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('SRT and VTT require segment timing'),
      findsOneWidget,
    );
    await tester.tap(find.text('Choose save location'));
    await waitFor(find.textContaining('Transcript exported to'));
    final oldVersion = await tester.runAsync(
      () async =>
          jsonDecode(await File(destination).readAsString())
              as Map<String, dynamic>,
    );
    expect(oldVersion!['text'], 'older text');
    expect(oldVersion['segments'], isEmpty);
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('legacy / old'));
    await tester.pumpAndSettle();
    destination = p.join(temporary.path, 'output.json');

    await tester.runAsync(() => File(destination).writeAsString('existing'));
    await tester.tap(find.text('Export transcript'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose save location'));
    await waitFor(find.text('File already exists'));
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(
      await tester.runAsync(() => File(destination).readAsString()),
      'existing',
    );

    await tester.tap(find.text('Export transcript'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose save location'));
    await waitFor(find.text('File already exists'));
    await tester.tap(find.text('Overwrite'));
    await waitFor(find.textContaining('Transcript exported to'));
    final overwritten = await tester.runAsync(
      () async =>
          jsonDecode(await File(destination).readAsString())
              as Map<String, dynamic>,
    );
    expect(overwritten!['text'], 'full text');
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Export transcript'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose save location'));
    await waitFor(find.text('File already exists'));
    expect(find.text('File already exists'), findsOneWidget);
    await tester.tap(find.text('Save with a new name'));
    await waitFor(find.textContaining('Transcript exported to'));
    expect(
      await tester.runAsync(
        () => File(p.join(temporary.path, 'output (1).json')).exists(),
      ),
      isTrue,
    );
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();

    destination = p.join(archiveDir.path, 'protected.json');
    await tester.tap(find.text('Export transcript'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose save location'));
    await waitFor(find.textContaining('Could not export transcript'));
    expect(find.textContaining('application archive'), findsOneWidget);
    expect(
      await tester.runAsync(() => File(audioPath).readAsString()),
      'original audio',
    );
  });

  testWidgets('shows legacy text and timed segments in transcript versions', (
    tester,
  ) async {
    late Directory temporary;
    late Directory archiveDir;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp(
        'voice_trace_timed_ui_',
      );
      archiveDir = Directory(p.join(temporary.path, 'archive'));
      final audio = File(p.join(temporary.path, 'sample.wav'));
      await audio.writeAsString('audio');
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.addIndividualFiles([audio.path]);
      await archive.saveTranscript(
        audioPath: audio.path,
        engine: 'legacy',
        model: 'old',
        text: 'old text',
      );
      await archive.saveTranscript(
        audioPath: audio.path,
        engine: 'timed',
        model: 'new',
        text: 'full text',
        segments: const [
          TranscriptSegment(startMs: 1200, endMs: 3450, text: 'segment text'),
        ],
      );
      await archive.saveTranscript(
        audioPath: audio.path,
        engine: 'live',
        model: 'tiny',
        text: 'Live preview words',
      );
      await archive.saveTranscript(
        audioPath: audio.path,
        engine: 'silent',
        model: 'clip',
        text: '',
      );
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(archiveDirectory: archiveDir, supportDirectory: temporary),
    );
    for (
      var i = 0;
      i < 50 && find.byTooltip('Transcript available').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.tap(find.byTooltip('Transcript available'));
    for (
      var i = 0;
      i < 50 && find.text('timed / new').evaluate().isEmpty;
      i++
    ) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(find.text('Add live transcript file'), findsOneWidget);
    await tester.tap(find.text('timed / new'));
    await tester.pumpAndSettle();
    expect(find.text('00:00:01.200 – 00:00:03.450'), findsOneWidget);
    expect(
      find.text(
        'Timestamps indicate model segments, not necessarily sentences.',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('legacy / old'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('legacy / old'));
    await tester.pumpAndSettle();
    expect(
      find.text('No segment timing is available for this transcript.'),
      findsOneWidget,
    );
    expect(find.text('old text'), findsOneWidget);
    await tester.ensureVisible(find.text('Live transcript preview'));
    await tester.tap(find.text('Live transcript preview'));
    await tester.pumpAndSettle();
    expect(find.text('Live preview words'), findsOneWidget);
    await tester.ensureVisible(find.text('silent / clip'));
    await tester.tap(find.text('silent / clip'));
    await tester.pumpAndSettle();
    expect(find.text('No speech was recognized.'), findsOneWidget);
  });

  testWidgets('manual correction preserves the timed original version', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory temporary;
    late Directory archiveDir;
    late String audioPath;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp('voice_trace_edit_ui_');
      archiveDir = Directory(p.join(temporary.path, 'archive'));
      audioPath = p.join(temporary.path, 'sample.wav');
      await File(audioPath).writeAsString('audio');
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.addIndividualFiles([audioPath]);
      await archive.saveTranscript(
        audioPath: audioPath,
        engine: 'whisper.cpp',
        model: 'tiny',
        text: 'Original recognized words',
        segments: const [
          TranscriptSegment(startMs: 1200, endMs: 3450, text: 'Original words'),
        ],
      );
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(archiveDirectory: archiveDir, supportDirectory: temporary),
    );
    for (
      var index = 0;
      index < 80 && find.byTooltip('Transcript available').evaluate().isEmpty;
      index++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.tap(find.byTooltip('Transcript available'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('whisper.cpp / tiny'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit transcript'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('edited version has no timestamps'),
      findsOneWidget,
    );
    final editor = find.descendant(
      of: find.byType(AlertDialog).last,
      matching: find.byType(TextFormField),
    );
    await tester.enterText(editor, 'Corrected transcript');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save as new version'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Save as new version'));
    await tester.pumpAndSettle();
    final versions = await tester.runAsync(() async {
      final archive = await ArchiveLibrary.open(archiveDir);
      try {
        return await archive.loadTranscriptsFor(audioPath);
      } finally {
        await archive.close();
      }
    });
    expect(versions, hasLength(2));
    await tester.pump();
    expect(
      find.text('manual / tiny'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((widget) => widget.data)
          .where((text) => text?.contains('tiny') ?? false)
          .join(' | '),
    );
    expect(find.text('Corrected transcript'), findsOneWidget);
    expect(versions![0]['text'], 'Corrected transcript');
    expect(versions[0]['segments'], isEmpty);
    expect(versions[1]['text'], 'Original recognized words');
    expect(versions[1]['segments'], hasLength(1));
  });

  testWidgets('restores an interrupted queue without starting it', (
    tester,
  ) async {
    late Directory temporary;
    late Directory archiveDir;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp(
        'voice_trace_queue_ui_',
      );
      archiveDir = Directory(p.join(temporary.path, 'archive'));
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.enqueueTranscriptions(
        audioPaths: [
          'interrupted.wav',
          'pending.wav',
          'done.wav',
          'failed.wav',
        ],
        model: 'tiny',
        language: 'auto',
      );
      final jobs = await archive.loadTranscriptionJobs();
      await archive.startTranscriptionJob(jobs[0].id);
      await archive.startTranscriptionJob(jobs[2].id);
      await archive.completeTranscriptionJob(
        id: jobs[2].id,
        engine: 'test',
        text: 'done',
      );
      await archive.startTranscriptionJob(jobs[3].id);
      await archive.failTranscriptionJob(jobs[3].id, 'failure');
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(archiveDirectory: archiveDir, supportDirectory: temporary),
    );
    for (
      var i = 0;
      i < 50 && find.text('Resume queue').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.text('Resume queue'), findsOneWidget);
    expect(find.text('Pause after active files'), findsNothing);
    expect(find.text(' (2 / 4 processed, 50.00% · 2 pending)'), findsOneWidget);
    await tester.tap(find.text('Processing queue'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '2 / 4 processed (50.00%) · 1 succeeded · 1 failed · 0 running · 2 waiting',
      ),
      findsOneWidget,
    );
    expect(find.text('interrupted.wav'), findsOneWidget);
    expect(find.text('pending.wav'), findsOneWidget);
    expect(find.text('tiny / auto · Waiting'), findsNWidgets(2));
  });

  testWidgets('cancel removes unfinished jobs and keeps finished ones', (
    tester,
  ) async {
    final temporary = Directory.systemTemp.createTempSync(
      'voice_trace_queue_cancel_',
    );
    final archiveDir = Directory(p.join(temporary.path, 'archive'));
    await tester.runAsync(() async {
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.enqueueTranscriptions(
        audioPaths: ['waiting.wav', 'failed.wav'],
        model: 'tiny',
        language: 'auto',
      );
      final jobs = await archive.loadTranscriptionJobs();
      await archive.startTranscriptionJob(jobs[1].id);
      await archive.failTranscriptionJob(jobs[1].id, 'failure');
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(archiveDirectory: archiveDir, supportDirectory: temporary),
    );
    Future<void> waitUntil(bool Function() done) async {
      for (var i = 0; i < 50 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    await waitUntil(() => find.text('Resume queue').evaluate().isNotEmpty);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await waitUntil(() => find.text('Resume queue').evaluate().isEmpty);
    expect(find.text('Resume queue'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
    expect(
      find.text(' (1 / 1 processed, 100.00% · 0 pending)'),
      findsOneWidget,
    );
  });

  testWidgets('queue percentage uses the Hungarian number format', (
    tester,
  ) async {
    final temporary = await tester.runAsync(
      () => Directory.systemTemp.createTemp('voice_trace_queue_hu_'),
    );
    final archiveDir = Directory(p.join(temporary!.path, 'archive'));
    await tester.runAsync(() async {
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.enqueueTranscriptions(
        audioPaths: ['done.wav', 'pending1.wav', 'pending2.wav'],
        model: 'tiny',
        language: 'auto',
      );
      final job = (await archive.loadTranscriptionJobs()).first;
      await archive.startTranscriptionJob(job.id);
      await archive.completeTranscriptionJob(
        id: job.id,
        engine: 'test',
        text: 'done',
      );
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('hu'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: AudioLibraryPage(
          archiveDirectory: archiveDir,
          supportDirectory: temporary,
          themeMode: ThemeMode.light,
          locale: const Locale('hu'),
          onThemeLoaded: (_) {},
          onThemeChanged: (_) {},
          onLocaleChanged: (_) {},
        ),
      ),
    );
    for (var i = 0; i < 50 && find.text('Feldolgozási sor').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(
      find.text(' (1 / 3 feldolgozva, 33,33% · 2 hátravan)'),
      findsOneWidget,
    );
    await tester.tap(find.text('Feldolgozási sor'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '1 / 3 feldolgozva (33,33%) · 1 sikeres · 0 sikertelen · 0 folyamatban · 2 várakozik',
      ),
      findsOneWidget,
    );
  });

  testWidgets('queue window removes jobs, retries failures and resumes', (
    tester,
  ) async {
    final temporary = Directory.systemTemp.createTempSync(
      'voice_trace_queue_actions_',
    );
    final archiveDir = Directory(p.join(temporary.path, 'archive'));
    await tester.runAsync(() async {
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.enqueueTranscriptions(
        audioPaths: ['remove.wav', 'retry.wav'],
        model: 'tiny',
        language: 'auto',
      );
      final jobs = await archive.loadTranscriptionJobs();
      await archive.startTranscriptionJob(jobs[1].id);
      await archive.failTranscriptionJob(jobs[1].id, 'initial error');
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(archiveDirectory: archiveDir, supportDirectory: temporary),
    );
    for (
      var i = 0;
      i < 50 && find.text('Resume queue').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.tap(find.text('Processing queue'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting and running (1)'), findsOneWidget);
    expect(find.text('Completed and failed (1)'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'remove.wav'),
        matching: find.byTooltip('Remove from queue'),
      ),
    );
    for (
      var i = 0;
      i < 50 && find.text('remove.wav').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.text('remove.wav'), findsNothing);
    await tester.tap(find.byTooltip('Return failed job to queue'));
    for (
      var i = 0;
      i < 50 && find.text('Waiting and running (1)').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.text('Completed and failed (0)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Resume queue'));
    for (
      var i = 0;
      i < 100 && find.textContaining('missing or corrupted').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.textContaining('missing or corrupted'), findsOneWidget);
    expect(find.text('Completed and failed (1)'), findsOneWidget);
  });

  testWidgets(
    'browses persisted folders and individual files without duplicates',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Directory temporary;
      late Directory archiveDir;
      await tester.runAsync(() async {
        temporary = await Directory.systemTemp.createTemp('voice_trace_ui_');
        final root = await Directory(p.join(temporary.path, 'recordings'))
            .create();
        final child = await Directory(p.join(root.path, 'child')).create();
        final singleFolder = await Directory(
          p.join(temporary.path, 'individual'),
        ).create();
        final rootAudio = File(p.join(root.path, 'root.wav'));
        final childAudio = File(p.join(child.path, 'nested.wav'));
        final singleAudio = File(p.join(singleFolder.path, 'chosen.wav'));
        final excludedAudio = File(p.join(singleFolder.path, 'excluded.wav'));
        for (final file in [
          rootAudio,
          childAudio,
          singleAudio,
          excludedAudio,
        ]) {
          await file.writeAsString('audio');
        }
        archiveDir = Directory(p.join(temporary.path, 'archive'));
        final archive = await ArchiveLibrary.open(archiveDir);
        final modelDirectory = WhisperModelStore.directoryForApplicationData(
          Platform.isWindows ? archiveDir : temporary,
        );
        await modelDirectory.create(recursive: true);
        await WhisperModelStore(modelDirectory)
            .fileFor(whisperModels.first)
            .writeAsString('test');
        await archive.saveFolders([root.path, child.path]);
        await archive.addIndividualFiles([rootAudio.path, singleAudio.path]);
        await archive.close();
      });
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => temporary.delete(recursive: true));
      });

      await tester.pumpWidget(
        VoiceTraceApp(
          archiveDirectory: archiveDir,
          supportDirectory: temporary,
        ),
      );
      for (
        var i = 0;
        i < 50 && find.text('recordings').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.text('recordings'), findsOneWidget);
      expect(find.text('root.wav'), findsOneWidget);
      expect(find.text('nested.wav'), findsOneWidget);
      expect(find.text('chosen.wav'), findsOneWidget);
      expect(find.text('excluded.wav'), findsNothing);
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is Checkbox && widget.semanticLabel == 'Select root.wav',
        ),
      );
      await tester.pump();
      final transcribeMenu = find.descendant(
        of: find.byWidgetPredicate((widget) => widget is PopupMenuButton),
        matching: find.text('Transcribe'),
      );
      await tester.tap(transcribeMenu);
      await tester.pumpAndSettle();
      expect(find.text('Transcribe selected (1)'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.text('recordings'));
      await tester.pump();
      expect(find.text('root.wav'), findsOneWidget);
      expect(find.text('nested.wav'), findsNothing);
      expect(find.text('chosen.wav'), findsNothing);
      await tester.tap(transcribeMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Current Folder only'));
      for (
        var i = 0;
        i < 20 && find.textContaining('Folder (direct):').evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Current Folder only:'), findsOneWidget);
      expect(
        tester.widget<Text>(find.textContaining('Current Folder only:')).data,
        contains('1 file'),
      );
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.tap(transcribeMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Current Folder with subfolders'));
      for (
        var i = 0;
        i < 20 &&
            find
                .textContaining('Current Folder with subfolders:')
                .evaluate()
                .isEmpty;
        i++
      ) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Current Folder with subfolders:'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.textContaining('Current Folder with subfolders:'),
            )
            .data,
        contains('2 files'),
      );
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.tap(transcribeMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transcribe selected (1)'));
      for (
        var i = 0;
        i < 20 && find.textContaining('Selected files').evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.textContaining('Selected files')).data,
        contains('1 file'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Transcribe'));
      for (
        var i = 0;
        i < 50 && find.text('Processing queue').evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Processing queue'));
      for (
        var i = 0;
        i < 50 && find.textContaining('Failed').evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed'), findsOneWidget);
      expect(find.textContaining('missing or corrupted'), findsOneWidget);
      await tester.tap(find.text('Close').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show files in subfolders'));
      await tester.pump();
      expect(find.text('nested.wav'), findsOneWidget);
      expect(find.text('child'), findsOneWidget);
      await tester.tap(find.byTooltip('Show files in subfolders'));
      await tester.pump();
      expect(find.text('nested.wav'), findsNothing);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      Finder folderCheckbox(String name) => find.byWidgetPredicate(
        (widget) =>
            widget is Checkbox &&
            widget.semanticLabel == 'Select folder $name',
      );
      await tester.tap(folderCheckbox('child'));
      await tester.pumpAndSettle();
      expect(find.text('root.wav'), findsOneWidget);
      expect(find.text('nested.wav'), findsOneWidget);
      expect(find.text('chosen.wav'), findsNothing);
      await tester.tap(transcribeMenu);
      await tester.pumpAndSettle();
      expect(find.text('Selected folders only'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(folderCheckbox('recordings'));
      await tester.pumpAndSettle();
      expect(find.text('root.wav'), findsNothing);
      expect(find.text('nested.wav'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.text('recordings'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('root.wav'), findsOneWidget);
      expect(find.text('nested.wav'), findsOneWidget);
      await tester.tap(find.text('Audio library').first);
      await tester.pump();
      expect(find.text('chosen.wav'), findsOneWidget);
      await tester.tap(find.text('Select all files'));
      await tester.pump();
      await tester.tap(transcribeMenu);
      await tester.pumpAndSettle();
      expect(find.text('Transcribe selected (3)'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('Import audio'), findsOneWidget);
      expect(find.text('Add folder'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'audio library sorts newest by default and switches to name or time',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Directory temporary;
      late Directory archiveDir;
      await tester.runAsync(() async {
        temporary = await Directory.systemTemp.createTemp(
          'voice_trace_sort_ui_',
        );
        archiveDir = Directory(p.join(temporary.path, 'archive'));
        final audio = await Directory(p.join(temporary.path, 'audio')).create();
        final archive = await ArchiveLibrary.open(archiveDir);
        for (final (name, year) in [
          ('zeta.wav', 2024),
          ('alpha.wav', 2025),
          ('beta.wav', 2026),
        ]) {
          final file = File(p.join(audio.path, name));
          await file.writeAsString('audio');
          await file.setLastModified(DateTime(year));
          await archive.addIndividualFiles([file.path]);
        }
        await archive.close();
      });
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => temporary.delete(recursive: true));
      });
      await tester.pumpWidget(
        VoiceTraceApp(
          archiveDirectory: archiveDir,
          supportDirectory: temporary,
        ),
      );
      for (
        var index = 0;
        index < 80 && find.text('beta.wav').evaluate().isEmpty;
        index++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      void expectOrder(List<String> names) {
        final positions = names
            .map((name) => tester.getTopLeft(find.text(name)).dy)
            .toList();
        expect(positions, orderedEquals(positions.toList()..sort()));
      }

      expectOrder(['beta.wav', 'alpha.wav', 'zeta.wav']);
      for (final (header, cell) in [
        ('Name', 'beta.wav'),
        ('Format', 'WAV'),
        ('Size', '5 B'),
        ('Length', '—'),
      ]) {
        expect(
          tester.getTopLeft(find.text(header)).dx,
          tester.getTopLeft(find.text(cell).first).dx,
          reason: '$header column is misaligned',
        );
      }
      Future<void> sortBy(String column) async {
        await tester.tap(find.byTooltip('Sort by $column'));
        await tester.pumpAndSettle();
      }

      await sortBy('Added');
      expectOrder(['zeta.wav', 'alpha.wav', 'beta.wav']);
      await sortBy('Name');
      expectOrder(['alpha.wav', 'beta.wav', 'zeta.wav']);
      await sortBy('Name');
      expectOrder(['zeta.wav', 'beta.wav', 'alpha.wav']);

      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Size from'),
        '1000',
      );
      await tester.pumpAndSettle();
      expect(find.text('beta.wav'), findsNothing);
      expect(find.text('No matching files'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('beta.wav'), findsOneWidget);
    },
  );

  testWidgets('record buttons and settings open distinct recording setups', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory temporary;
    late Directory archiveDir;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp('voice_trace_mode_ui_');
      archiveDir = Directory(p.join(temporary.path, 'archive'));
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(archiveDirectory: archiveDir, supportDirectory: temporary),
    );
    for (
      var index = 0;
      index < 80 &&
          tester
                  .widget<FilledButton>(
                    find.widgetWithText(FilledButton, 'Normal Record'),
                  )
                  .onPressed ==
              null;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(find.text('Quick Record'), findsNothing);
    expect(find.text('New recording'), findsNothing);
    expect(find.text('VAR Record'), findsOneWidget);
    expect(find.byTooltip('Normal recording settings'), findsOneWidget);
    expect(find.byTooltip('VAR recording settings'), findsOneWidget);
    final resizeHandle = find.bySemanticsLabel('Resize folder pane');
    await tester.drag(resizeHandle, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(resizeHandle).dx, 236);
    expect(
      tester
          .renderObject<RenderParagraph>(find.text('Normal Record'))
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 13),
          ),
      hasLength(1),
    );
    expect(tester.getRect(find.text('Normal Record')).height, greaterThan(12));
    await tester.tap(find.text('Normal Record'));
    for (
      var index = 0;
      index < 80 && find.byType(RecordingSetupDialog).evaluate().isEmpty;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(
      find.text(p.join(archiveDir.path, 'Recordings', 'Normal')),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(AlertDialog)).width, greaterThan(600));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('VAR recording settings'));
    for (
      var index = 0;
      index < 80 && find.byType(RecordingSetupDialog).evaluate().isEmpty;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(
      find.text(p.join(archiveDir.path, 'Recordings', 'VAR')),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(AlertDialog)).width, greaterThan(600));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('VAR Record'));
    for (
      var index = 0;
      index < 80 && find.byType(RecordingSetupDialog).evaluate().isEmpty;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(find.byType(RecordingSetupDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Normal recording settings'));
    for (
      var index = 0;
      index < 80 && find.byType(RecordingSetupDialog).evaluate().isEmpty;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(find.byType(RecordingSetupDialog), findsOneWidget);
  });

  testWidgets('transcript search opens the matching saved version', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory temporary;
    late Directory archiveDir;
    await tester.runAsync(() async {
      temporary = await Directory.systemTemp.createTemp(
        'voice_trace_search_ui_',
      );
      archiveDir = Directory(p.join(temporary.path, 'archive'));
      final audio = File(p.join(temporary.path, 'sample.wav'));
      await audio.writeAsString('audio');
      final archive = await ArchiveLibrary.open(archiveDir);
      await archive.addIndividualFiles([audio.path]);
      await archive.saveTranscript(
        audioPath: audio.path,
        engine: 'test',
        model: 'old',
        text: 'Earlier phrase to find',
      );
      await archive.saveTranscript(
        audioPath: audio.path,
        engine: 'test',
        model: 'new',
        text: 'Newer unrelated phrase',
      );
      await archive.close();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(archiveDirectory: archiveDir, supportDirectory: temporary),
    );
    final searchButton = find.ancestor(
      of: find.byTooltip('Search transcripts'),
      matching: find.byType(IconButton),
    );
    for (
      var index = 0;
      index < 80 && tester.widget<IconButton>(searchButton).onPressed == null;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.tap(searchButton);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search transcripts'),
      'earlier',
    );
    await tester.pumpAndSettle();
    expect(find.text('sample.wav'), findsWidgets);
    expect(find.textContaining('Earlier phrase to find'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'sample.wav').last);
    await tester.pumpAndSettle();
    expect(find.text('test / old'), findsOneWidget);
    expect(find.text('Earlier phrase to find'), findsOneWidget);
    expect(find.text('Newer unrelated phrase'), findsNothing);
  });

  testWidgets(
    'default language dialog confirms changes and supports cancellation',
    (tester) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await showDialog<String>(
                  context: context,
                  builder: (context) => DefaultLanguageDialog(
                    languages: whisperLanguages,
                    initialLanguage: result ?? 'auto',
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'magyar');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hungarian - Magyar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'magyar');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hungarian - Magyar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use language'));
      await tester.pumpAndSettle();
      expect(result, 'hu');
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'automatic');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Automatic detection'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use language'));
      await tester.pumpAndSettle();
      expect(result, 'auto');
    },
  );

  testWidgets('default language dialog is localized in both themes', (
    tester,
  ) async {
    for (final locale in [const Locale('en'), const Locale('hu')]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: ThemeData(brightness: brightness),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DefaultLanguageDialog(
                languages: whisperLanguages,
                initialLanguage: 'auto',
              ),
            ),
          ),
        );
        final strings = lookupAppLocalizations(locale);
        expect(find.text(strings.defaultSpeechLanguage), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          strings.automaticDetection,
        );
        expect(find.text(strings.useLanguage), findsOneWidget);
      }
    }
  });

  testWidgets('language search restores the selected value when abandoned', (
    tester,
  ) async {
    Widget picker(
      String selected, {
      String autoLabel = 'Automatic detection',
    }) => MaterialApp(
      home: Scaffold(
        body: LanguageDropdown(
          languages: whisperLanguages,
          label: 'Language',
          specialValue: 'auto',
          specialLabel: autoLabel,
          selected: selected,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pumpWidget(picker('hu'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Hungarian - Magyar',
    );
    await tester.tap(find.byType(TextField));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextField), 'unmatched');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Hungarian - Magyar',
    );
    await tester.pumpWidget(picker('auto'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Automatic detection',
    );
    await tester.pumpWidget(
      picker('auto', autoLabel: 'Automatikus felismerés'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Automatikus felismerés',
    );
    expect(tester.takeException(), isNull);
  });
  test('labels legacy, manual and detected transcript languages', () {
    for (final locale in [const Locale('en'), const Locale('hu')]) {
      final strings = lookupAppLocalizations(locale);
      expect(
        transcriptLanguageLabel(strings, null, null),
        strings.transcriptLanguageUnknown,
      );
      expect(
        transcriptLanguageLabel(strings, 'auto', null),
        strings.transcriptLanguageAutoUnknown,
      );
      expect(
        transcriptLanguageLabel(strings, 'auto', 'hu'),
        strings.transcriptLanguageAuto('Hungarian - Magyar'),
      );
      expect(
        transcriptLanguageLabel(strings, 'en', null),
        strings.transcriptLanguageManual('English - English'),
      );
    }
  });

  testWidgets('speech language search requires a selection', (tester) async {
    TranscriptionSelection? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await showDialog<TranscriptionSelection>(
                    context: context,
                    builder: (context) =>
                        SpeechLanguageDialog(model: whisperModels.first),
                  ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Automatic detection'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Transcribe'));
    await tester.pumpAndSettle();
    expect(result?.language, 'auto');
    expect(result?.modelIds, ['tiny']);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextField), 'hunga');
    await tester.pumpAndSettle();
    expect(find.text('Hungarian - Magyar'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'magyar');
    await tester.pumpAndSettle();
    expect(find.text('Hungarian - Magyar'), findsOneWidget);
    expect(find.text('English - English'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Transcribe'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Hungarian - Magyar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Transcribe'));
    await tester.pumpAndSettle();
    expect(result?.language, 'hu');
  });

  testWidgets(
    'per-file settings start with defaults and allow model and language overrides',
    (tester) async {
      TranscriptionSelection? result;
      final tiny = whisperModels.first;
      final large = whisperModels.last;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await showDialog<TranscriptionSelection>(
                      context: context,
                      builder: (context) => SpeechLanguageDialog(
                        model: tiny,
                        models: [tiny, large],
                        initialLanguage: 'hu',
                      ),
                    ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Whisper tiny'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Hungarian - Magyar',
      );
      await tester.tap(find.text('Whisper large-v3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Whisper tiny'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Hungarian - Magyar',
      );
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'cantonese');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cantonese - 粵語'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Transcribe'));
      await tester.pumpAndSettle();
      expect(result?.modelIds, ['large-v3']);
      expect(result?.language, 'yue');

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Whisper tiny'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Hungarian - Magyar',
      );
    },
  );

  testWidgets('queues several models, including OpenAI, for many files', (
    tester,
  ) async {
    TranscriptionSelection? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showDialog<TranscriptionSelection>(
                  context: context,
                  builder: (context) => SpeechLanguageDialog(
                    model: whisperModels.first,
                    models: [whisperModels.first, whisperModels.last],
                    onlineAvailable: true,
                    fileCount: 3,
                  ),
                ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All offline models'));
    await tester.tap(find.text('OpenAI gpt-transcribe (online)'));
    await tester.pumpAndSettle();
    expect(find.text('Files: 3 × models: 3 = 9 transcriptions'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Transcribe'));
    await tester.pumpAndSettle();
    expect(result?.modelIds, ['tiny', 'large-v3', 'gpt-transcribe']);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Whisper tiny'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Transcribe'))
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'switching to an incompatible model selects automatic detection',
    (tester) async {
      final tiny = whisperModels.first;
      final large = whisperModels.last;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SpeechLanguageDialog(
              model: large,
              models: [tiny, large],
              initialLanguage: 'yue',
            ),
          ),
        ),
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Cantonese - 粵語',
      );
      await tester.tap(find.text('Whisper tiny'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Automatic detection',
      );
      expect(
        find.textContaining('does not support the previous language'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Transcribe'),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('filters models and opens their language list', (tester) async {
    final directory = Directory.systemTemp.createTempSync(
      'voice_trace_language_ui_',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ModelDialog(
              modelDirectory: directory,
              settingsDirectory: directory,
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Whisper tiny'), findsOneWidget);
    await tester.tap(find.byType(TextField));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextField), '粵語');
    await tester.pumpAndSettle();
    expect(find.text('Cantonese - 粵語'), findsOneWidget);
    await tester.tap(find.text('Cantonese - 粵語'));
    await tester.pumpAndSettle();
    expect(find.text('Whisper tiny'), findsNothing);
    expect(find.text('Whisper large-v3'), findsOneWidget);
    await tester.tap(find.byTooltip('Supported languages'));
    await tester.pumpAndSettle();
    expect(find.text('Whisper large-v3 - Supported languages'), findsOneWidget);
    expect(find.text('Afrikaans - Afrikaans'), findsOneWidget);
  });

  testWidgets('model row selects and invalid files are checked on use', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'voice_trace_models_select_',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    WhisperModelStore(directory)
        .fileFor(whisperModels.first)
        .writeAsStringSync('invalid');
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ModelDialog(
              modelDirectory: directory,
              settingsDirectory: directory,
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(
      find.text(
        'New or changed model files are verified when selected for use.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Whisper tiny'));
    await tester.pumpAndSettle();
    expect(find.text('Whisper tiny - Supported languages'), findsNothing);
    expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Use model'))
          .onPressed,
      isNotNull,
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Use model'));
      for (
        var i = 0;
        i < 50 &&
            find.textContaining('missing or corrupted').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('missing or corrupted'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Use model'))
          .onPressed,
      isNull,
    );
    expect(find.byTooltip('Download model'), findsNWidgets(5));
  });

  testWidgets('shows model download percentage when known', (tester) async {
    for (final locale in [const Locale('en'), const Locale('hu')]) {
      Future<void> showProgress(double? progress) => tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ModelDownloadProgress(progress: progress)),
        ),
      );

      await showProgress(0.42);
      expect(find.text('42%'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.42,
      );
      await showProgress(null);
      expect(find.text('42%'), findsNothing);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
    }
  });

  testWidgets('deletes only the versions of the checked models', (tester) async {
    Set<int>? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<Set<int>>(
              context: context,
              builder: (context) => DeleteTranscriptsDialog(
                scope: 'Selected files',
                models: {
                  'whisper.cpp / tiny': DeletableTranscripts()
                    ..ids.addAll([1, 2])
                    ..files.addAll(['a', 'b']),
                  'openai / gpt-transcribe': DeletableTranscripts()
                    ..ids.add(3)
                    ..files.add('a'),
                },
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final delete = find.widgetWithText(FilledButton, 'Delete');
    expect(tester.widget<FilledButton>(delete).onPressed, isNull);
    await tester.tap(find.text('whisper.cpp / tiny'));
    await tester.pump();
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(result, {1, 2});
  });

  testWidgets('shows determinate and indeterminate transcription progress', (
    tester,
  ) async {
    Future<void> showProgress(double? progress) => tester.pumpWidget(
      MaterialApp(
        locale: const Locale('hu'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TranscriptionProgressIndicator(progress: progress),
        ),
      ),
    );

    await showProgress(null);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await showProgress(0.42);
    expect(find.text('42%'), findsOneWidget);
    expect(find.byTooltip('Átírás: 42%'), findsOneWidget);
  });

  testWidgets('distinguishes transcript status in both themes and languages', (
    tester,
  ) async {
    var presses = 0;
    for (final locale in [const Locale('en'), const Locale('hu')]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: ThemeData(brightness: brightness),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Row(
                children: [
                  TranscriptStatusButton(
                    hasTranscript: true,
                    onPressed: () => presses++,
                  ),
                  TranscriptStatusButton(
                    hasTranscript: false,
                    onPressed: () => presses++,
                  ),
                ],
              ),
            ),
          ),
        );
        final strings = lookupAppLocalizations(locale);
        expect(find.byTooltip(strings.transcriptAvailable), findsOneWidget);
        expect(find.byTooltip(strings.noTranscripts), findsOneWidget);
        expect(find.byIcon(Icons.task_outlined), findsOneWidget);
        expect(find.byIcon(Icons.description_outlined), findsOneWidget);
        await tester.tap(find.byTooltip(strings.transcriptAvailable));
        await tester.tap(find.byTooltip(strings.noTranscripts));
      }
    }
    expect(presses, 8);
  });

  testWidgets('shows the audio library empty state', (tester) async {
    await tester.pumpWidget(const VoiceTraceApp(initializeStorage: false));

    expect(find.text('VOICE TRACE'), findsOneWidget);
    expect(find.text('Audio library'), findsNWidgets(2));
    expect(find.text('No recordings yet'), findsOneWidget);
    expect(find.text('Choose audio files'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Normal Record'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'VAR Record'), findsOneWidget);
    expect(find.byTooltip('Normal recording settings'), findsOneWidget);
    expect(find.byTooltip('VAR recording settings'), findsOneWidget);
    expect(find.text('Quick Record'), findsNothing);
    expect(find.text('Open library'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.byTooltip('Default speech language'), findsOneWidget);
    expect(find.byType(LanguageDropdown), findsNothing);

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    expect(find.text('Version'), findsOneWidget);
    expect(find.text('Kis László'), findsOneWidget);
    expect(find.text('https://github.com/Kislac/Voice-Trace'), findsOneWidget);
    expect(find.text('0.1.0'), findsOneWidget);
    expect(find.text('Branch'), findsOneWidget);
  });

  testWidgets('opens the repository and reports launch failures', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    String? launchedUrl;
    var launchSucceeds = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'launch') return null;
          launchedUrl = (call.arguments as Map)['url'] as String;
          return launchSucceeds;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    await tester.pumpWidget(const VoiceTraceApp(initializeStorage: false));
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    final link = find.widgetWithText(
      TextButton,
      'https://github.com/Kislac/Voice-Trace',
    );
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(launchedUrl, 'https://github.com/Kislac/Voice-Trace');

    launchSucceeds = false;
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(
      find.text('Could not open the repository in a browser.'),
      findsOneWidget,
    );
  });

  testWidgets('changes language and theme without losing the library state', (
    tester,
  ) async {
    await tester.pumpWidget(const VoiceTraceApp(initializeStorage: false));
    await tester.enterText(find.byType(EditableText).last, 'example');
    await tester.pump();
    expect(find.text('No matching files'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark').last);
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Settings').last)).brightness,
      Brightness.dark,
    );

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Magyar').last);
    await tester.pumpAndSettle();
    expect(find.text('Beállítások'), findsWidgets);
    expect(find.text('Sötét'), findsOneWidget);
    await tester.tap(find.text('Bezárás'));
    await tester.pumpAndSettle();
    expect(find.text('Nincs találat'), findsOneWidget);
    expect(find.text('example'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('Nincs találat'))).brightness,
      Brightness.dark,
    );

    await tester.tap(find.text('Beállítások'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Magyar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('No matching files'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('No matching files'))).brightness,
      Brightness.light,
    );
  });

  testWidgets('persists transcription performance settings from the dialog', (
    tester,
  ) async {
    final temporary = Directory.systemTemp.createTempSync(
      'voice_trace_performance_ui_',
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temporary.delete(recursive: true));
    });
    await tester.pumpWidget(
      VoiceTraceApp(
        archiveDirectory: Directory(p.join(temporary.path, 'archive')),
        supportDirectory: temporary,
      ),
    );
    final openLibrary = find.widgetWithText(OutlinedButton, 'Open library');
    for (
      var i = 0;
      i < 50 && tester.widget<OutlinedButton>(openLibrary).onPressed == null;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.tap(find.text('Settings'));
    final parallel = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<int> &&
          widget.decoration.labelText == 'Files processed simultaneously',
    );
    for (
      var i = 0;
      i < 50 &&
          (parallel.evaluate().isEmpty ||
              tester.widget<DropdownButtonFormField<int>>(parallel).onChanged ==
                  null);
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(parallel);
    await tester.tap(parallel);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2').last);
    await tester.pump();
    for (
      var i = 0;
      i < 50 &&
          tester.widget<DropdownButtonFormField<int>>(parallel).initialValue !=
              2;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    final saved = await tester.runAsync(
      () => TranscriptionSettingsStore(temporary).load(),
    );
    expect(saved!.parallelFiles, 2);
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pump();
    for (
      var i = 0;
      i < 50 &&
          tester.widget<DropdownButtonFormField<int>>(parallel).initialValue !=
              2;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(
      tester.widget<DropdownButtonFormField<int>>(parallel).initialValue,
      2,
    );
  });

  testWidgets('localizes the model dialog in Hungarian', (tester) async {
    final directory = Directory(
      '${Directory.systemTemp.path}/voice_trace_ui_test',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('hu'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ModelDialog(
            modelDirectory: directory,
            settingsDirectory: directory,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Offline Whisper modellek'), findsOneWidget);
    expect(find.text('Összes letöltése'), findsOneWidget);
    expect(find.byTooltip('Modell letöltése'), findsNWidgets(5));
    expect(find.text('Mégse'), findsOneWidget);
  });

  testWidgets('confirms bulk download without starting on cancel', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'voice_trace_models_ui_',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ModelDialog(
              modelDirectory: directory,
              settingsDirectory: directory,
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download all'));
    await tester.pumpAndSettle();
    expect(find.textContaining('GiB is required'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(directory.listSync(), isEmpty);
  });

  testWidgets('removing a selected model immediately clears the selection', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'voice_trace_models_ui_',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final model = whisperModels.first;
    final file = WhisperModelStore(directory).fileFor(model);
    file.writeAsStringSync('corrupted model');
    var removed = false;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ModelDialog(
              modelDirectory: directory,
              settingsDirectory: directory,
              selection: WhisperSelection(model),
              onSelectionRemoved: () async {
                removed = true;
              },
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Remove model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove').last);
      await tester.pump(const Duration(milliseconds: 300));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(removed, isTrue);
    expect(file.existsSync(), isFalse);
  });

  testWidgets('switches and removes the installed GPU package', (tester) async {
    final directory = Directory.systemTemp.createTempSync(
      'voice_trace_gpu_ui_',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final package = Directory(
      '${directory.path}/runtimes/${whisperGpuRuntimePackage.id}',
    )..createSync(recursive: true);
    File('${package.path}/whisper-cli.exe').createSync();
    File('${package.path}/verified.json').writeAsStringSync(
      jsonEncode({
        'files': {
          'whisper-cli.exe': {'sha256': sha256.convert(const []).toString()},
        },
      }),
    );
    final store = TranscriptionSettingsStore(directory);

    // File access only completes outside the fake clock.
    Future<void> act(Future<void> Function() action) async {
      await tester.runAsync(() async {
        await action();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();
    }

    await act(
      () => tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ModelDialog(
              modelDirectory: directory,
              settingsDirectory: directory,
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.check_box), findsOneWidget);

    await act(() => tester.tap(find.byTooltip('Use GPU acceleration')));
    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
    expect((await tester.runAsync(store.load))!.useGpu, isFalse);

    await act(() => tester.tap(find.byTooltip('Use GPU acceleration')));
    expect((await tester.runAsync(store.load))!.useGpu, isTrue);

    await act(() async {
      await tester.tap(find.byTooltip('Remove GPU package'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove').last);
      await tester.pump(const Duration(milliseconds: 300));
    });
    expect(package.existsSync(), isFalse);
  });

  testWidgets('uses readable semantic colors in both themes', (tester) async {
    await tester.pumpWidget(const VoiceTraceApp(initializeStorage: false));
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    for (final theme in [app.theme!, app.darkTheme!]) {
      final colors = theme.colorScheme;
      for (final pair in [
        (colors.onSurface, colors.surface),
        (colors.onSurfaceVariant, colors.surface),
        (colors.onSecondaryContainer, colors.secondaryContainer),
        (colors.onError, colors.error),
        (colors.error, colors.surface),
      ]) {
        final first = pair.$1.computeLuminance();
        final second = pair.$2.computeLuminance();
        final lighter = first > second ? first : second;
        final darker = first > second ? second : first;
        expect((lighter + 0.05) / (darker + 0.05), greaterThanOrEqualTo(4.5));
      }
    }
  });

  test('formats plural messages for both languages', () {
    final english = lookupAppLocalizations(const Locale('en'));
    final hungarian = lookupAppLocalizations(const Locale('hu'));
    expect(english.fileCount(1), '1 file');
    expect(english.fileCount(2), '2 files');
    expect(hungarian.fileCount(1), '1 fájl');
    expect(hungarian.fileCount(2), '2 fájl');
    expect(hungarian.filesFailed(2), '2 fájl nem olvasható.');
  });
}
