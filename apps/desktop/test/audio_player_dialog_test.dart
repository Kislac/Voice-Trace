import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voice_trace/audio_player_dialog.dart';
import 'package:voice_trace/l10n/app_localizations.dart';
import 'package:voice_trace/transcript_segment.dart';
import 'package:voice_trace/waveform.dart';

class FakePlayback implements AudioPlayback {
  final positions = StreamController<Duration>.broadcast();
  final durations = StreamController<Duration>.broadcast();
  final states = StreamController<bool>.broadcast();
  final failures = StreamController<String>.broadcast();
  final volumes = StreamController<double>.broadcast();
  Duration? sought;
  double? requestedVolume;
  bool disposed = false;
  int toggles = 0;
  bool? autoplay;
  @override
  Stream<Duration> get position => positions.stream;
  @override
  Stream<Duration> get duration => durations.stream;
  @override
  Stream<bool> get playing => states.stream;
  @override
  Stream<double> get volume => volumes.stream;
  @override
  Stream<String> get errors => failures.stream;
  @override
  Future<void> open(String path, {bool play = false}) async {
    autoplay = play;
    durations.add(const Duration(seconds: 10));
    states.add(play);
  }

  @override
  Future<void> toggle() async {
    toggles++;
  }

  @override
  Future<void> seek(Duration position) async {
    sought = position;
  }

  @override
  Future<void> setVolume(double volume) async {
    requestedVolume = volume;
    volumes.add(volume);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await positions.close();
    await durations.close();
    await states.close();
    await failures.close();
    await volumes.close();
  }
}

class FakeWaveform extends WaveformJob {
  bool cancelled = false;
  @override
  Future<List<double>> load(String executable, String audioPath) async => [
    0.2,
    0.8,
    0.4,
  ];
  @override
  void cancel() {
    cancelled = true;
  }
}

void main() {
  testWidgets(
    'playback, seek, segment highlighting and versions work in both themes and languages',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final locale in [const Locale('en'), const Locale('hu')]) {
        for (final brightness in [Brightness.light, Brightness.dark]) {
          final player = FakePlayback();
          final waveform = FakeWaveform();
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
                body: AudioPlayerDialog(
                  path: 'example.wav',
                  name: 'example.wav',
                  playbackFactory: () => player,
                  waveformFactory: () => waveform,
                  ffmpeg: () async => 'ffmpeg',
                  transcripts: [
                    {
                      'engine': 'engine',
                      'model': 'new',
                      'createdAt': '2026-01-01',
                      'text': 'full',
                      'segments': const [
                        TranscriptSegment(
                          startMs: 1000,
                          endMs: 3000,
                          text: 'first segment',
                        ),
                        TranscriptSegment(
                          startMs: 3000,
                          endMs: 5000,
                          text: 'second segment',
                        ),
                      ],
                    },
                    {
                      'engine': 'legacy',
                      'model': 'old',
                      'createdAt': '2025-01-01',
                      'text': 'legacy text',
                      'segments': const <TranscriptSegment>[],
                    },
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(player.autoplay, isTrue);
          await tester.tap(find.byIcon(Icons.pause));
          expect(player.toggles, 1);
          player.positions.add(const Duration(milliseconds: 1500));
          await tester.pump();
          final first = find
              .ancestor(
                of: find.text('first segment'),
                matching: find.byType(Material),
              )
              .first;
          final material = tester.widget<Material>(first);
          final context = tester.element(first);
          final colors = Theme.of(context).colorScheme;
          expect(material.color, colors.primary);
          final foreground = tester
              .widget<Text>(find.text('first segment'))
              .style!
              .color!;
          final l1 = foreground.computeLuminance();
          final l2 = colors.primary.computeLuminance();
          expect(
            (l1 > l2 ? (l1 + 0.05) / (l2 + 0.05) : (l2 + 0.05) / (l1 + 0.05)),
            greaterThanOrEqualTo(4.5),
          );
          final time = tester.getTopLeft(find.text('00:00:01 – 00:00:03'));
          final text = tester.getTopLeft(find.text('first segment'));
          expect((time.dy - text.dy).abs(), lessThan(2));
          expect(time.dx, lessThan(text.dx));
          await tester.tap(find.text('second segment'));
          expect(player.sought, const Duration(seconds: 3));
          await tester.tap(find.byType(Slider));
          expect(player.requestedVolume, inInclusiveRange(45, 55));
          final waveformCanvas = find.byWidgetPredicate(
            (widget) =>
                widget is CustomPaint &&
                widget.painter != null &&
                widget.painter.runtimeType.toString() == '_WaveformPainter',
          );
          await tester.tapAt(
            tester.getTopLeft(waveformCanvas) +
                Offset(tester.getSize(waveformCanvas).width * 0.75, 35),
          );
          expect(player.sought!.inMilliseconds, inInclusiveRange(7400, 7600));
          await tester.tap(find.byType(DropdownButtonFormField<int>));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining('legacy / old').last);
          await tester.pumpAndSettle();
          expect(find.text('legacy text'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          expect(player.disposed, isTrue);
          expect(waveform.cancelled, isTrue);
        }
      }
    },
  );

  testWidgets(
    'manual scroll pauses following and enabling it returns to the current segment',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = FakePlayback();
      final segments = [
        for (var i = 0; i < 80; i++)
          TranscriptSegment(
            startMs: i * 1000,
            endMs: (i + 1) * 1000,
            text: 'segment $i',
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AudioPlayerDialog(
              path: 'example.wav',
              name: 'example.wav',
              playbackFactory: () => player,
              waveformFactory: FakeWaveform.new,
              ffmpeg: () async => 'ffmpeg',
              transcripts: [
                {
                  'engine': 'test',
                  'model': 'model',
                  'createdAt': 'date',
                  'text': 'full',
                  'segments': segments,
                },
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder follow = find.widgetWithText(FilterChip, 'Follow transcript');
      expect(tester.widget<FilterChip>(follow).selected, isTrue);
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final waveform = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter != null &&
            widget.painter.runtimeType.toString() == '_WaveformPainter',
      );
      final originalWaveformPosition = tester.getTopLeft(waveform);
      player.positions.add(const Duration(seconds: 45));
      await tester.pump();
      await tester.pumpAndSettle();
      final followedOffset = scrollable.position.pixels;
      expect(followedOffset, greaterThan(500));
      expect(tester.getTopLeft(waveform), originalWaveformPosition);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, 180),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(follow).selected, isFalse);
      final manualOffset = scrollable.position.pixels;
      expect(manualOffset, lessThan(followedOffset));
      expect(tester.getTopLeft(waveform), originalWaveformPosition);
      player.positions.add(const Duration(seconds: 60));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, closeTo(manualOffset, 0.1));
      await tester.tap(follow);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(follow).selected, isTrue);
      expect(scrollable.position.pixels, greaterThan(followedOffset));
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(SingleChildScrollView)),
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(follow).selected, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'waveform failure leaves playback available and errors are shown',
    (tester) async {
      final player = FakePlayback();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AudioPlayerDialog(
              path: 'example.wav',
              name: 'example.wav',
              transcripts: const [],
              playbackFactory: () => player,
              ffmpeg: () async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Waveform unavailable'), findsOneWidget);
      expect(player.autoplay, isTrue);
      await tester.tap(find.byIcon(Icons.pause));
      expect(player.toggles, 1);
      final canvas = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter != null && widget.painter.runtimeType.toString() == '_WaveformPainter',
      );
      await tester.tapAt(tester.getTopLeft(canvas) + Offset(tester.getSize(canvas).width * 0.25, 30));
      expect(player.sought!.inMilliseconds, inInclusiveRange(2400, 2600));
      player.failures.add('decoder failed');
      await tester.pump();
      expect(find.textContaining('decoder failed'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
