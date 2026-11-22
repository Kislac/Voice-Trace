import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voice_trace/l10n/app_localizations.dart';
import 'package:voice_trace/main.dart';
import 'package:voice_trace/model_dialog.dart';

void main() {
  testWidgets('shows the audio library empty state', (tester) async {
    await tester.pumpWidget(const VoiceTraceApp(initializeStorage: false));

    expect(find.text('VOICE TRACE'), findsOneWidget);
    expect(find.text('Audio library'), findsNWidgets(2));
    expect(find.text('No recordings yet'), findsOneWidget);
    expect(find.text('Choose audio files'), findsOneWidget);
    expect(find.text('Open library'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    expect(find.text('Version'), findsOneWidget);
    expect(find.text('0.1.0'), findsOneWidget);
    expect(find.text('Branch'), findsOneWidget);
  });

  testWidgets('changes language and theme without losing the library state', (
    tester,
  ) async {
    await tester.pumpWidget(const VoiceTraceApp(initializeStorage: false));
    await tester.enterText(find.byType(EditableText), 'example');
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
    expect(find.text('Futtatókörnyezet kiválasztása'), findsOneWidget);
    expect(find.byTooltip('Modell letöltése'), findsNWidgets(5));
    expect(find.text('Mégse'), findsOneWidget);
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
