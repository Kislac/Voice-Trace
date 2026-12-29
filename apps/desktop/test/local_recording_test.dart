import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:voice_trace/local_recording.dart';

void main() {
  test('online recording opt-in is separate and defaults to off', () {
    final old = RecordingProfile.decode(
      '{"directory":"recordings","namePattern":"test",'
      '"autoTranscribe":true,"offlineModelId":"tiny"}',
    );
    expect(old.onlineTranscribe, isFalse);
    final normal = RecordingProfile(
      directory: 'recordings',
      namePattern: 'test',
      onlineTranscribe: true,
    );
    expect(RecordingProfile.decode(normal.encode()).onlineTranscribe, isTrue);
    final voiceActivated = VarProfile(
      directory: 'recordings',
      namePattern: 'test',
      onlineTranscribe: true,
    );
    expect(VarProfile.decode(voiceActivated.encode()).onlineTranscribe, isTrue);
    expect(() => RecordingProfile.decode(
      '{"directory":"recordings","namePattern":"test",'
      '"onlineTranscribe":"true"}',
    ), throwsFormatException);
  });

  test('new recording modes default to separate subfolders', () {
    final root = Directory(p.join('library', 'Recordings'));
    final normal = recordingModeDirectory(root, voiceActivated: false);
    final varFolder = recordingModeDirectory(root, voiceActivated: true);
    expect(normal.path, p.join(root.path, 'Normal'));
    expect(varFolder.path, p.join(root.path, 'VAR'));
    expect(normal.path, isNot(varFolder.path));
  });

  test('VAR keeps two seconds before trigger and three seconds of trailing silence', () {
    final segmenter = VarSegmenter(
      threshold: 0.1,
      prebufferMilliseconds: 2000,
      silenceSeconds: 3,
    );
    Uint8List quiet(int value) => Uint8List.fromList(
      List.generate(32000, (index) => index.isEven ? value : 0),
    );
    final first = quiet(1);
    final second = quiet(2);
    final third = quiet(3);
    expect(segmenter.process(first).bytes, isNull);
    segmenter.process(second);
    segmenter.process(third);
    expect(segmenter.bufferedBytes, 64000);
    final started = segmenter.process(Uint8List.fromList([0, 64]));
    expect(started.started, isTrue);
    expect(started.bytes!.length, 64002);
    expect(started.bytes!.sublist(0, 2), [2, 0]);
    expect(started.bytes!.sublist(32000, 32002), [3, 0]);
    expect(started.bytes!.sublist(64000), [0, 64]);
    expect(segmenter.process(quiet(0)).ended, isFalse);
    expect(segmenter.process(quiet(0)).ended, isFalse);
    final closed = segmenter.process(quiet(0));
    expect(closed.ended, isTrue);
    expect(closed.bytes!.length, 32000);
    final next = segmenter.process(Uint8List.fromList([0, 64]));
    expect(next.started, isTrue);
    expect(next.bytes, [0, 64]);
  });

  test('VAR threshold and silence time can change while monitoring', () {
    final segmenter = VarSegmenter(
      threshold: 0.9,
      prebufferMilliseconds: 1000,
      silenceSeconds: 3,
    );
    expect(segmenter.process(Uint8List.fromList([0, 64])).started, isFalse);
    segmenter.threshold = 0.4;
    expect(segmenter.process(Uint8List.fromList([0, 64])).started, isTrue);
    segmenter.silenceSeconds = 1;
    expect(segmenter.process(Uint8List(32000)).ended, isTrue);
    expect(segmenter.bufferedBytes, 0);
  });

  test('VAR discards empty input and bounds large quiet blocks', () {
    final segmenter = VarSegmenter(
      threshold: 0.1,
      prebufferMilliseconds: 1000,
      silenceSeconds: 3,
    );
    for (var index = 0; index < 100; index++) {
      segmenter.process(Uint8List(0));
    }
    expect(segmenter.bufferedBytes, 0);
    segmenter.process(Uint8List(320000));
    expect(segmenter.bufferedBytes, 32000);
    expect(segmenter.process(Uint8List.fromList([0, 64])).bytes!.length, 32002);
  });

  test('VAR supports zero and 3000 millisecond prebuffers', () {
    final noBuffer = VarSegmenter(
      threshold: 0.1,
      prebufferMilliseconds: 0,
      silenceSeconds: 3,
    );
    noBuffer.process(Uint8List(32000));
    expect(noBuffer.bufferedBytes, 0);
    expect(noBuffer.process(Uint8List.fromList([0, 64])).bytes, [0, 64]);

    final maxBuffer = VarSegmenter(
      threshold: 0.1,
      prebufferMilliseconds: 3000,
      silenceSeconds: 3,
    );
    maxBuffer.process(Uint8List(128000));
    expect(maxBuffer.bufferedBytes, 96000);
    expect(maxBuffer.process(Uint8List.fromList([0, 64])).bytes!.length, 96002);
    expect(
      () => VarSegmenter(
        threshold: 0.1,
        prebufferMilliseconds: 3001,
        silenceSeconds: 3,
      ),
      throwsRangeError,
    );
  });

  test(
    'VAR profile persists independently with validated activation settings',
    () {
      final profile = VarProfile(
        directory: 'recordings',
        namePattern: 'VAR-[00001]',
        microphoneId: 'desk-input',
        autoTranscribe: true,
        offlineModelId: 'small',
        threshold: 0.25,
        prebufferMilliseconds: 2000,
        silenceSeconds: 3,
      );
      final loaded = VarProfile.decode(profile.encode());
      expect(loaded.threshold, 0.25);
      expect(loaded.prebufferMilliseconds, 2000);
      expect(loaded.silenceSeconds, 3);
      expect(loaded.microphoneId, 'desk-input');
      expect(loaded.autoTranscribe, isTrue);
      expect(loaded.offlineModelId, 'small');
      expect(
        VarProfile.decode(
          '{"directory":"a","namePattern":"VAR","threshold":0.15,"prebufferMilliseconds":1000,"silenceSeconds":3}',
        ).autoTranscribe,
        isFalse,
      );
      expect(
        const VarProfile(
          directory: 'a',
          namePattern: 'VAR',
        ).prebufferMilliseconds,
        1000,
      );
      expect(
        VarProfile.decode(
          '{"directory":"a","namePattern":"VAR","threshold":0.15,"prebufferSeconds":2,"silenceSeconds":3}',
        ).prebufferMilliseconds,
        2000,
      );
      expect(
        () => VarProfile.decode(
          '{"directory":"a","namePattern":"VAR","threshold":0,"prebufferMilliseconds":2000,"silenceSeconds":3}',
        ),
        throwsRangeError,
      );
      expect(
        () => VarProfile.decode(
          '{"directory":"a","namePattern":"VAR","threshold":0.005,"prebufferMilliseconds":2000,"silenceSeconds":3}',
        ),
        throwsRangeError,
      );
      expect(
        () => VarProfile.decode(
          '{"directory":"a","namePattern":"VAR","threshold":0.15,"prebufferMilliseconds":2000,"silenceSeconds":31}',
        ),
        throwsRangeError,
      );
    },
  );

  test(
    'VAR monitoring writes only triggered, separate recoverable WAV segments',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_var_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final recorder = _TestAudioRecorder();
      final closedSegments = <String>[];
      final previewBytes = <int>[];
      late final VoiceActivatedRecording session;
      session = VoiceActivatedRecording(
        VarProfile(
          directory: directory.path,
          namePattern: 'VAR-[00001]',
          threshold: 0.1,
        ),
        recorder: recorder,
        onRecordedPcm: (bytes) => previewBytes.addAll(bytes),
        onSegmentChanged: () {
          if (session.currentPath != null) return;
          final path = session.lastSegmentPath!;
          final bytes = File(path).readAsBytesSync();
          expect(
            ByteData.sublistView(bytes).getUint32(40, Endian.little),
            bytes.length - 44,
          );
          closedSegments.add(path);
        },
      );
      await session.start();
      recorder.samples.add(Uint8List(32000));
      recorder.samples.add(Uint8List(32000));
      expect(directory.listSync(), isEmpty);
      expect(previewBytes, isEmpty);
      expect(session.currentPath, isNull);
      recorder.samples.add(Uint8List.fromList([0, 64]));
      final firstPath = session.currentPath!;
      expect(session.segmentCount, 1);
      expect(
        ByteData.sublistView(File(firstPath).readAsBytesSync())
            .getUint32(40, Endian.little),
        32002,
      );
      for (var index = 0; index < 3; index++) {
        recorder.samples.add(Uint8List(32000));
      }
      expect(session.currentPath, isNull);
      final firstLength = File(firstPath).lengthSync();
      expect(firstLength, 44 + 32002 + 96000);
      expect(previewBytes.length, firstLength - 44);
      expect(session.lastSegmentPath, firstPath);
      expect(closedSegments, [firstPath]);
      expect(
        session.lastSegmentDuration,
        greaterThan(const Duration(seconds: 3)),
      );
      recorder.samples.add(Uint8List.fromList([0, 64]));
      final secondPath = session.currentPath!;
      expect(secondPath, isNot(firstPath));
      expect(session.segmentCount, 2);
      await session.stop();
      await session.dispose();
      expect(closedSegments, [firstPath, secondPath]);
      expect(File(firstPath).lengthSync(), firstLength);
      expect(File(secondPath).lengthSync(), 46);
      expect(previewBytes.length, firstLength - 44 + 2);
    },
  );

  test('VAR interruption preserves the active segment', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_var_stop_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final recorder = _TestAudioRecorder();
    RecordStop? interruption;
    final session = VoiceActivatedRecording(
      VarProfile(directory: directory.path, namePattern: 'VAR', threshold: 0.1),
      recorder: recorder,
      onUnexpectedStop: (event) => interruption = event,
    );
    await session.start();
    recorder.samples.add(Uint8List.fromList([0, 64]));
    final path = session.currentPath!;
    recorder.stopped.add(
      const RecordStop(reason: RecordStopReason.routeChange),
    );
    expect(interruption?.reason, RecordStopReason.routeChange);
    await expectLater(session.stop(), throwsStateError);
    await session.dispose();
    expect(
      ByteData.sublistView(File(path).readAsBytesSync())
          .getUint32(40, Endian.little),
      2,
    );
  });

  test('VAR session changes threshold and silence time without restarting microphone', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_var_tune_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final recorder = _TestAudioRecorder();
    final session = VoiceActivatedRecording(
      VarProfile(directory: directory.path, namePattern: 'VAR', threshold: 0.9),
      recorder: recorder,
    );
    await session.start();
    recorder.samples.add(Uint8List.fromList([0, 64]));
    expect(session.segmentCount, 0);
    session.setThreshold(0.4);
    recorder.samples.add(Uint8List.fromList([0, 64]));
    expect(session.segmentCount, 1);
    session.setSilenceSeconds(1);
    recorder.samples.add(Uint8List(32000));
    expect(session.currentPath, isNull);
    expect(recorder.config?.device, isNull);
    await session.stop();
    await session.dispose();
  });

  test(
    'VAR microphone switch closes the previous segment and keeps monitoring',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_var_switch_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final recorder = _TestAudioRecorder();
      final session = VoiceActivatedRecording(
        VarProfile(
          directory: directory.path,
          namePattern: 'VAR',
          threshold: 0.4,
        ),
        recorder: recorder,
      );
      await session.start();
      recorder.samples.add(Uint8List.fromList([0, 64]));
      final firstPath = session.currentPath!;
      await session.switchMicrophone(
        const InputDevice(id: 'desk-input', label: 'Desk microphone'),
      );
      expect(session.lastSegmentPath, firstPath);
      expect(session.currentPath, isNull);
      expect(recorder.config?.device?.id, 'desk-input');
      recorder.samples.add(Uint8List.fromList([0, 64]));
      expect(session.segmentCount, 2);
      await session.stop();
      await session.dispose();
      expect((await File(firstPath).readAsBytes()).sublist(44), [0, 64]);
    },
  );

  test('failed VAR microphone switch keeps the active segment open', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_var_restore_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final recorder = _TestAudioRecorder()..failDeviceId = 'desk-input';
    final session = VoiceActivatedRecording(
      VarProfile(directory: directory.path, namePattern: 'VAR', threshold: 0.4),
      recorder: recorder,
    );
    await session.start();
    recorder.samples.add(Uint8List.fromList([0, 64]));
    final path = session.currentPath!;
    await expectLater(
      session.switchMicrophone(
        const InputDevice(id: 'desk-input', label: 'Desk microphone'),
      ),
      throwsStateError,
    );
    expect(session.currentPath, path);
    recorder.samples.add(Uint8List.fromList([0, 64]));
    await session.stop();
    await session.dispose();
    expect((await File(path).readAsBytes()).sublist(44), [0, 64, 0, 64]);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  const recorderChannel = MethodChannel('com.llfbandit.record/messages');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(recorderChannel, (_) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(recorderChannel, null);
  });

  test(
    'selected microphone writes a new WAV without replacing an old take',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_input_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final oldFile = File(
        '${directory.path}${Platform.pathSeparator}Meeting.wav',
      );
      await oldFile.writeAsString('keep');
      final recorder = _TestAudioRecorder();
      final recording = WavRecording(
        directory,
        namePattern: 'Meeting',
        microphoneId: 'desk-input',
        recorder: recorder,
      );
      final file = await recording.start();
      expect(file.path, endsWith('Meeting-2.wav'));
      expect(recorder.config?.device?.id, 'desk-input');
      expect(recorder.config?.audioRouteChange, AudioRouteChangeMode.stop);
      recorder.samples.add(Uint8List.fromList([0, 64, 0, 128]));
      expect(recording.level.value, 1);
      expect(recording.recordedDuration, greaterThan(Duration.zero));
      await recording.stop();
      await recording.dispose();
      expect(await oldFile.readAsString(), 'keep');
      final bytes = await file.readAsBytes();
      expect(ByteData.sublistView(bytes).getUint32(40, Endian.little), 4);
      expect(bytes.sublist(44), [0, 64, 0, 128]);
    },
  );

  test('discard removes only the current successfully stopped WAV', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_discard_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final previous = File(
      '${directory.path}${Platform.pathSeparator}Meeting.wav',
    );
    await previous.writeAsString('keep');
    final recording = WavRecording(
      directory,
      namePattern: 'Meeting',
      recorder: _TestAudioRecorder(),
    );
    final current = await recording.start();
    expect(await current.exists(), isTrue);
    await recording.discard();
    await recording.dispose();
    expect(await current.exists(), isFalse);
    expect(await previous.readAsString(), 'keep');
  });

  test(
    'normal recording switches microphone without reopening its WAV',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_switch_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final recorder = _TestAudioRecorder();
      final recording = WavRecording(directory, recorder: recorder);
      final file = await recording.start();
      recorder.samples.add(Uint8List.fromList([0, 64]));
      await recording.switchMicrophone(
        const InputDevice(id: 'desk-input', label: 'Desk microphone'),
      );
      expect(recorder.config?.device?.id, 'desk-input');
      recorder.samples.add(Uint8List.fromList([0, 32]));
      await recording.stop();
      await recording.dispose();
      expect((await file.readAsBytes()).sublist(44), [0, 64, 0, 32]);
      expect(directory.listSync().whereType<File>(), hasLength(1));
    },
  );

  test('failed microphone switch restores the normal stream and WAV', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_restore_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final recorder = _TestAudioRecorder()..failDeviceId = 'desk-input';
    final recording = WavRecording(directory, recorder: recorder);
    final file = await recording.start();
    recorder.samples.add(Uint8List.fromList([0, 64]));
    await expectLater(
      recording.switchMicrophone(
        const InputDevice(id: 'desk-input', label: 'Desk microphone'),
      ),
      throwsStateError,
    );
    recorder.samples.add(Uint8List.fromList([0, 32]));
    await recording.stop();
    await recording.dispose();
    expect((await file.readAsBytes()).sublist(44), [0, 64, 0, 32]);
  });

  test('normal recording stays paused across a microphone switch', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_paused_switch_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final recorder = _TestAudioRecorder();
    final recording = WavRecording(directory, recorder: recorder);
    await recording.start();
    await recording.pause();
    await recording.switchMicrophone(
      const InputDevice(id: 'desk-input', label: 'Desk microphone'),
    );
    expect(recorder.pauseCount, 2);
    await recording.resume();
    await recording.stop();
    await recording.dispose();
  });

  test(
    'failed discard leaves the partial WAV available for recovery',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_failed_discard_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final recorder = _TestAudioRecorder();
      final recording = WavRecording(directory, recorder: recorder);
      final file = await recording.start();
      recorder.samples.add(Uint8List.fromList([1, 2]));
      recorder.stopped.add(
        const RecordStop(reason: RecordStopReason.routeChange),
      );
      await expectLater(recording.discard(), throwsStateError);
      expect(await file.exists(), isTrue);
      await recording.dispose();
    },
  );

  test('missing selected microphone creates no recording file', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_missing_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final recording = WavRecording(
      directory,
      microphoneId: 'missing',
      recorder: _TestAudioRecorder(),
    );
    await expectLater(recording.start(), throwsStateError);
    expect(directory.listSync(), isEmpty);
    await recording.dispose();
  });

  test('live transcription preference is independent and old profiles retain live preview', () {
    const profile = RecordingProfile(
      directory: 'recordings',
      namePattern: 'Meeting',
      liveTranscribe: true,
    );
    final restored = RecordingProfile.decode(profile.encode());
    expect(restored.liveTranscribe, isTrue);
    expect(restored.autoTranscribe, isFalse);
    expect(
      RecordingProfile.decode(
        '{"directory":"recordings","namePattern":"Meeting","autoTranscribe":true}',
      ).liveTranscribe,
      isTrue,
    );
  });

  test('capture failure preserves the WAV and reports interruption', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_interrupt_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final recorder = _TestAudioRecorder();
    RecordStop? interruption;
    final recording = WavRecording(
      directory,
      recorder: recorder,
      onUnexpectedStop: (event) => interruption = event,
    );
    final file = await recording.start();
    recorder.samples.add(Uint8List.fromList([1, 2]));
    recorder.stopped.add(
      const RecordStop(reason: RecordStopReason.routeChange),
    );
    expect(interruption?.reason, RecordStopReason.routeChange);
    await expectLater(recording.stop(), throwsStateError);
    await recording.dispose();
    expect(
      ByteData.sublistView(await file.readAsBytes())
          .getUint32(40, Endian.little),
      2,
    );
  });

  test('pause resumes writing the same WAV file', () async {
    final directory = await Directory.systemTemp.createTemp(
      'voice_trace_pause_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final recorder = _TestAudioRecorder();
    final captured = <Uint8List>[];
    final recording = WavRecording(
      directory,
      recorder: recorder,
      onPcm: captured.add,
    );
    final file = await recording.start();
    recorder.samples.add(Uint8List.fromList([1, 2]));
    await recording.pause();
    expect(recording.level.value, 0);
    await recording.resume();
    recorder.samples.add(Uint8List.fromList([3, 4]));
    await recording.stop();
    await recording.dispose();
    expect(file.readAsBytesSync().sublist(44), [1, 2, 3, 4]);
    expect(captured, [
      [1, 2],
      [3, 4],
    ]);
    expect(directory.listSync().whereType<File>(), hasLength(1));
  });

  test(
    'PCM stream error reports failure without deleting saved samples',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice_trace_stream_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final recorder = _TestAudioRecorder();
      RecordStop? interruption;
      final recording = WavRecording(
        directory,
        recorder: recorder,
        onUnexpectedStop: (event) => interruption = event,
      );
      final file = await recording.start();
      recorder.samples.add(Uint8List.fromList([1, 2]));
      recorder.samples.addError(StateError('input failed'));
      expect(interruption?.reason, RecordStopReason.error);
      await expectLater(recording.stop(), throwsStateError);
      await recording.dispose();
      expect(
        ByteData.sublistView(await file.readAsBytes())
            .getUint32(40, Endian.little),
        2,
      );
    },
  );

  test('microphone level follows signed 16-bit PCM peaks', () {
    expect(WavRecording.peakLevel(Uint8List.fromList([0, 0])), 0);
    expect(WavRecording.peakLevel(Uint8List.fromList([0, 64])), 0.5);
    expect(WavRecording.peakLevel(Uint8List.fromList([0, 128])), 1);
  });

  test('live waveform retains 60 seconds of smoothed PCM levels', () {
    final waveform = LiveRecordingWaveform();
    addTearDown(waveform.dispose);
    waveform.addPcm(Uint8List.fromList([0]));
    waveform.addPcm(
      Uint8List.fromList([
        64,
        ...List.generate(319, (_) => [0, 64]).expand((pair) => pair),
      ]),
    );
    expect(waveform.value.single, closeTo(0.325, 0.001));
    waveform.addPcm(
      Uint8List.fromList(List.generate(640, (index) => index.isEven ? 0 : 64)),
    );
    expect(waveform.value.last, closeTo(0.43875, 0.001));
    for (
      var index = 0;
      index < LiveRecordingWaveform.maxColumns + 10;
      index++
    ) {
      waveform.addPcm(Uint8List(640));
    }
    expect(waveform.value, hasLength(LiveRecordingWaveform.maxColumns));
    expect(waveform.value.every((level) => level == 0), isTrue);
    waveform.reset();
    expect(waveform.value, isEmpty);
  });

  test('live waveform marks VAR starts and stops in sample time', () {
    final waveform = LiveRecordingWaveform();
    addTearDown(waveform.dispose);
    waveform.startSegment(1);
    waveform.addPcm(Uint8List(32000));
    waveform.endSegment();
    waveform.startSegment(2);
    expect(waveform.totalColumns, 50);
    expect(waveform.segments.value.first.start, 0);
    expect(waveform.segments.value.first.end, 50);
    expect(waveform.segments.value.last.number, 2);
    expect(waveform.segments.value.last.start, 50);
    expect(waveform.segments.value.last.end, isNull);
    waveform.reset();
    expect(waveform.segments.value, isEmpty);
  });

  test('recording profile names files locally and rejects unsafe paths', () {
    final profile = RecordingProfile(
      directory: 'recordings',
      namePattern: 'Meeting-[YYYY-MM-DD]_[HH-MM-SS]-[00001]',
    );
    expect(RecordingProfile.decode(profile.encode()).directory, 'recordings');
    expect(RecordingProfile.decode(profile.encode()).autoTranscribe, isFalse);
    expect(RecordingProfile.decode(profile.encode()).offlineModelId, isNull);
    final selected = RecordingProfile(
      directory: 'recordings',
      namePattern: 'Meeting',
      microphoneId: 'input-1',
      microphoneName: 'Desk microphone',
      autoTranscribe: true,
      offlineModelId: 'base',
    );
    expect(RecordingProfile.decode(selected.encode()).microphoneId, 'input-1');
    expect(RecordingProfile.decode(selected.encode()).autoTranscribe, isTrue);
    expect(RecordingProfile.decode(selected.encode()).offlineModelId, 'base');
    expect(
      () => RecordingProfile.decode(
        '{"directory":"a","namePattern":"x","offlineModelId":false}',
      ),
      throwsFormatException,
    );
    expect(
      () => RecordingProfile.decode(
        '{"directory":"a","namePattern":"x","autoTranscribe":"yes"}',
      ),
      throwsFormatException,
    );
    expect(
      RecordingProfile.decode(selected.encode()).microphoneName,
      'Desk microphone',
    );
    expect(
      () => RecordingProfile.decode('{"namePattern":"x"}'),
      throwsFormatException,
    );
    expect(
      () => RecordingProfile.decode('{"directory":"a","namePattern":"../x"}'),
      throwsFormatException,
    );
    expect(
      profile.fileName(DateTime(2026, 11, 29, 14, 3, 5), 2),
      'Meeting-2026-11-29_14-03-05-00002',
    );
    expect(
      () => const RecordingProfile(
        directory: '.',
        namePattern: '../escape',
      ).fileName(DateTime.now(), 1),
      throwsFormatException,
    );
  });

  test(
    'writes recoverable WAV headers and PCM data during recording',
    () async {
      final root = await Directory.systemTemp.createTemp('voice_trace_wav_');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/recording.wav');
      final output = await file.open(mode: FileMode.write);
      try {
        final writer = WavFileWriter(output);
        writer.write(Uint8List(0));
        writer.write(Uint8List.fromList([1, 2, 3, 4]));
        final bytes = await file.readAsBytes();
        final data = ByteData.sublistView(bytes);
        expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
        expect(data.getUint32(4, Endian.little), 40);
        expect(data.getUint16(22, Endian.little), 1);
        expect(data.getUint32(24, Endian.little), 16000);
        expect(data.getUint32(40, Endian.little), 4);
        expect(bytes.sublist(44), [1, 2, 3, 4]);
        writer.write(Uint8List.fromList([5, 6]));
        expect(
          ByteData.sublistView(await file.readAsBytes())
              .getUint32(40, Endian.little),
          6,
        );
      } finally {
        await output.close();
      }
    },
  );

  test(
    'recovers truncated WAV to a separate file without changing the source',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'voice_trace_recover_',
      );
      addTearDown(() => root.delete(recursive: true));
      final source = File('${root.path}/take.wav');
      final output = await source.open(mode: FileMode.write);
      final writer = WavFileWriter(output);
      output.writeFromSync(Uint8List(44));
      writer.write(Uint8List.fromList([1, 2, 3, 4]));
      await output.writeFrom([5, 6, 7]);
      await output.close();
      final original = await source.readAsBytes();

      expect(await isRecoverableWavRecording(source), isTrue);
      expect(await source.readAsBytes(), original);
      final first = await recoverWavRecording(source);
      expect(first, isNotNull);
      expect(first!.path, endsWith('take-recovered.wav'));
      final bytes = await first.readAsBytes();
      expect(ByteData.sublistView(bytes).getUint32(4, Endian.little), 42);
      expect(ByteData.sublistView(bytes).getUint32(40, Endian.little), 6);
      expect(bytes.sublist(44), [1, 2, 3, 4, 5, 6]);
      expect(await source.readAsBytes(), original);
      expect(await recoverWavRecording(first), isNull);
      expect(await isRecoverableWavRecording(first), isFalse);

      final second = await recoverWavRecording(source);
      expect(second!.path, endsWith('take-recovered-2.wav'));
      expect(await source.readAsBytes(), original);
    },
  );

  test('does not recover complete or unrecognized recordings', () async {
    final root = await Directory.systemTemp.createTemp('voice_trace_valid_');
    addTearDown(() => root.delete(recursive: true));
    final source = File('${root.path}/take.wav');
    final output = await source.open(mode: FileMode.write);
    output.writeFromSync(Uint8List(44));
    WavFileWriter(output).write(Uint8List.fromList([1, 2]));
    await output.close();
    expect(await recoverWavRecording(source), isNull);

    final original = await source.readAsBytes();
    final malformed = Uint8List.fromList(original);
    malformed[34] = 8;
    await source.writeAsBytes(malformed);
    await expectLater(
      recoverWavRecording(source),
      throwsA(isA<FormatException>()),
    );
    expect(await source.readAsBytes(), malformed);
    expect(await root.list().length, 1);
  });

  test(
    'recording directory defaults locally and persists an override',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'voice_trace_recording_',
      );
      addTearDown(() => root.delete(recursive: true));
      final preference = RecordingDirectoryPreference(
        Directory('${root.path}/settings'),
        Directory('${root.path}/Voice Trace/Recordings'),
      );
      expect(
        (await preference.load()).path,
        endsWith('Voice Trace/Recordings'),
      );
      final selected = Directory('${root.path}/custom');
      await preference.save(selected);
      expect((await preference.load()).path, selected.path);
      await preference.save(null);
      expect((await preference.load()).path, preference.defaultDirectory.path);
    },
  );
}

class _TestAudioRecorder extends AudioRecorder {
  final samples = StreamController<Uint8List>.broadcast(sync: true);
  final stopped = StreamController<RecordStop>.broadcast(sync: true);
  RecordConfig? config;
  String? failDeviceId;
  int pauseCount = 0;

  @override
  Future<bool> hasPermission({bool request = true}) async => true;

  @override
  Future<List<InputDevice>> listInputDevices() async => [
    const InputDevice(id: 'desk-input', label: 'Desk microphone'),
  ];

  @override
  Stream<RecordStop> onStopped() => stopped.stream;

  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    if (failDeviceId != null && config.device?.id == failDeviceId) {
      throw StateError('Could not start microphone.');
    }
    this.config = config;
    return samples.stream;
  }

  @override
  Future<void> pause() async {
    pauseCount++;
  }

  @override
  Future<void> resume() async {}

  @override
  Future<String?> stop() async {
    stopped.add(const RecordStop(reason: RecordStopReason.stop));
    return null;
  }

  @override
  Future<void> dispose() async {
    await samples.close();
    await stopped.close();
  }
}
