import 'package:flutter_test/flutter_test.dart';
import 'package:voice_archive/main.dart';

void main() {
  testWidgets('shows the audio library empty state', (tester) async {
    await tester.pumpWidget(const VoiceArchiveApp(initializeStorage: false));

    expect(find.text('VOICE ARCHIVE'), findsOneWidget);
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
}
