import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';
import 'package:voice_trace/l10n/app_localizations.dart';
import 'package:voice_trace/language_dropdown.dart';
import 'package:voice_trace/main.dart';
import 'package:voice_trace/model_dialog.dart';
import 'package:voice_trace/local_recording.dart';
import 'package:voice_trace/recording_setup_dialog.dart';
import 'package:voice_trace/whisper_languages.dart';
import 'package:voice_trace/whisper_models.dart';

void main() {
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
        expect(find.text(strings.varPrebuffer(2)), findsOneWidget);
        expect(find.text(strings.varSilence(3)), findsOneWidget);
        expect(find.byType(Slider), findsNWidgets(3));
        await tester.tap(
          find.widgetWithText(FilledButton, strings.startRecording),
        );
        await tester.pumpAndSettle();
        expect(result, isA<VarProfile>());
        expect((result! as VarProfile).prebufferSeconds, 2);
        expect((result! as VarProfile).silenceSeconds, 3);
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
            find.text(strings.missingMicrophone('Old microphone')),
            findsWidgets,
          );
          expect(
            tester
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, strings.startRecording),
                )
                .onPressed,
            isNull,
          );
          await tester.ensureVisible(
            find.byType(DropdownButtonFormField<String?>),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byType(DropdownButtonFormField<String?>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Desk microphone').last);
          await tester.pumpAndSettle();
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
    expect(result?.model.id, 'tiny');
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
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Whisper large-v3').last);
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
      expect(result?.model.id, 'large-v3');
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
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Whisper tiny').last);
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
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Whisper large-v3'),
        matching: find.byTooltip('Supported languages'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Whisper large-v3 - Supported languages'), findsOneWidget);
    expect(find.text('Afrikaans - Afrikaans'), findsOneWidget);
  });

  testWidgets('model dialog lists existing files without hashing them', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'voice_trace_model_ui_',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/${whisperModels.first.filename}')
        .writeAsStringSync('invalid model');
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
    expect(find.byTooltip('Select tiny'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('Select tiny'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNotNull,
    );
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
    expect(find.text('Quick Record'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Quick Record'),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('Open library'), findsOneWidget);
    expect(find.text('Models'), findsOneWidget);
    expect(find.text('Select model'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Automatic'), findsOneWidget);
    for (final (label, selection) in [
      ('Models', 'Select model'),
      ('Language', 'Automatic'),
    ]) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.byType(OutlinedButton),
      );
      final textWidth = [
        tester.getSize(find.text(label)).width,
        tester.getSize(find.text(selection)).width,
      ].reduce((first, second) => first > second ? first : second);
      expect(tester.getSize(button).width, lessThan(textWidth + 76));
    }
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Import audio'), findsOneWidget);
    expect(find.text('Add folder'), findsOneWidget);
    expect(
      tester
          .widget<MenuItemButton>(
            find.widgetWithText(MenuItemButton, 'Import audio'),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<MenuItemButton>(
            find.widgetWithText(MenuItemButton, 'Add folder'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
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
