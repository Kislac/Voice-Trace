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
  });
}
