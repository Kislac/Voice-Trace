import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'l10n/app_localizations.dart';
import 'transcript_segment.dart';
import 'waveform.dart';

abstract class AudioPlayback {
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<bool> get playing;
  Stream<String> get errors;
  Future<void> open(String path, {bool play = false});
  Future<void> toggle();
  Future<void> seek(Duration position);
  Future<void> dispose();
}

class MediaKitPlayback implements AudioPlayback {
  factory MediaKitPlayback() {
    MediaKit.ensureInitialized();
    return MediaKitPlayback._(Player());
  }
  MediaKitPlayback._(this._player);
  final Player _player;
  @override
  Stream<Duration> get position => _player.stream.position;
  @override
  Stream<Duration> get duration => _player.stream.duration;
  @override
  Stream<bool> get playing => _player.stream.playing;
  @override
  Stream<String> get errors => _player.stream.error;
  @override
  Future<void> open(String path, {bool play = false}) =>
      _player.open(Media(File(path).uri.toString()), play: play);
  @override
  Future<void> toggle() => _player.playOrPause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> dispose() => _player.dispose();
}

class AudioPlayerDialog extends StatefulWidget {
  const AudioPlayerDialog({
    super.key,
    required this.path,
    required this.name,
    required this.transcripts,
    required this.ffmpeg,
    this.playbackFactory = MediaKitPlayback.new,
    this.waveformFactory = WaveformJob.new,
  });

  final String path;
  final String name;
  final List<Map<String, dynamic>> transcripts;
  final Future<String?> Function() ffmpeg;
  final AudioPlayback Function() playbackFactory;
  final WaveformJob Function() waveformFactory;

  @override
  State<AudioPlayerDialog> createState() => _AudioPlayerDialogState();
}

class _AudioPlayerDialogState extends State<AudioPlayerDialog> {
  AudioPlayback? _player;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  late final WaveformJob _waveform = widget.waveformFactory();
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _opening = true;
  Object? _playerError;
  Object? _waveformError;
  bool _ffmpegMissing = false;
  bool _waveformLoading = true;
  List<double>? _peaks;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _open();
    _loadWaveform();
  }

  Future<void> _open() async {
    try {
      final player = widget.playbackFactory();
      _player = player;
      _subscriptions.addAll([
        player.position.listen((value) {
          if (mounted) setState(() => _position = value);
        }),
        player.duration.listen((value) {
          if (mounted) setState(() => _duration = value);
        }),
        player.playing.listen((value) {
          if (mounted) setState(() => _playing = value);
        }),
        player.errors.listen((value) {
          if (mounted) setState(() => _playerError = value);
        }),
      ]);
      await player.open(widget.path, play: true);
      if (mounted) setState(() => _opening = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _playerError = error;
          _opening = false;
        });
      }
    }
  }

  Future<void> _loadWaveform() async {
    try {
      final ffmpeg = await widget.ffmpeg();
      if (ffmpeg == null) {
        if (mounted) {
          setState(() {
            _ffmpegMissing = true;
            _waveformLoading = false;
          });
        }
        return;
      }
      final peaks = await _waveform.load(ffmpeg, widget.path);
      if (mounted) {
        setState(() {
          _peaks = peaks;
          _waveformLoading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _waveformError = error;
          _waveformLoading = false;
        });
      }
    }
  }

  Future<void> _command(Future<void> Function(AudioPlayback) action) async {
    final player = _player;
    if (player == null) return;
    try {
      await action(player);
    } catch (error) {
      if (mounted) setState(() => _playerError = error);
    }
  }

  @override
  void dispose() {
    _waveform.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    final player = _player;
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final transcript = widget.transcripts.isEmpty
        ? null
        : widget.transcripts[_version];
    final segments = transcript?['segments'] as List<TranscriptSegment>?;
    final durationMs = _duration.inMilliseconds;
    final fraction = durationMs > 0
        ? (_position.inMilliseconds / durationMs).clamp(0.0, 1.0)
        : 0.0;
    return AlertDialog(
      title: Text(
        strings.playerTitle(widget.name),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: 700,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_playerError != null)
                Text(
                  strings.playerError('$_playerError'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Row(
                children: [
                  IconButton(
                    tooltip: _playing ? strings.pauseAudio : strings.playAudio,
                    onPressed: _opening || _playerError != null
                        ? null
                        : () => _command((player) => player.toggle()),
                    icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                  ),
                  Text('${_time(_position)} / ${_time(_duration)}'),
                ],
              ),
              if (_waveformLoading)
                const LinearProgressIndicator()
              else if (_ffmpegMissing)
                Text(
                  strings.waveformMissing,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else if (_waveformError != null)
                Text(
                  strings.waveformError('$_waveformError'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else
                SizedBox(
                  height: 76,
                  child: LayoutBuilder(
                    builder: (context, constraints) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: durationMs <= 0 || _playerError != null
                          ? null
                          : (details) {
                              final value =
                                  (details.localPosition.dx /
                                          constraints.maxWidth)
                                      .clamp(0.0, 1.0);
                              _command(
                                (player) => player.seek(
                                  Duration(
                                    milliseconds: (value * durationMs).round(),
                                  ),
                                ),
                              );
                            },
                      child: CustomPaint(
                        painter: _WaveformPainter(
                          _peaks!,
                          fraction,
                          Theme.of(context).colorScheme,
                        ),
                      ),
                    ),
                  ),
                ),
              Slider(
                value: fraction,
                semanticFormatterCallback: (value) =>
                    _time(Duration(milliseconds: (value * durationMs).round())),
                onChanged: durationMs <= 0 || _playerError != null
                    ? null
                    : (value) => _command(
                        (player) => player.seek(
                          Duration(milliseconds: (value * durationMs).round()),
                        ),
                      ),
              ),
              if (transcript == null)
                Text(strings.noTranscripts)
              else ...[
                DropdownButtonFormField<int>(
                  initialValue: _version,
                  decoration: InputDecoration(
                    labelText: strings.playerTranscriptVersion,
                  ),
                  items: [
                    for (var i = 0; i < widget.transcripts.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          '${widget.transcripts[i]['engine']} / ${widget.transcripts[i]['model']} — ${widget.transcripts[i]['createdAt']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _version = value);
                  },
                ),
                if (segments == null || segments.isEmpty) ...[
                  Text(strings.noTranscriptTiming),
                  SelectableText(transcript['text'] as String),
                ] else ...[
                  Text(strings.segmentTimingNote),
                  ExpansionTile(
                    title: Text(strings.fullTranscript),
                    children: [SelectableText(transcript['text'] as String)],
                  ),
                  for (final segment in segments)
                    ListTile(
                      selected:
                          _position.inMilliseconds >= segment.startMs &&
                          _position.inMilliseconds < segment.endMs,
                      title: Text(segment.text),
                      subtitle: Text(
                        '${_time(Duration(milliseconds: segment.startMs))} – ${_time(Duration(milliseconds: segment.endMs))}',
                      ),
                      onTap: _opening || _playerError != null
                          ? null
                          : () => _command(
                              (player) => player.seek(
                                Duration(milliseconds: segment.startMs),
                              ),
                            ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.close),
        ),
      ],
    );
  }
}

String _time(Duration duration) {
  final hours = duration.inHours.toString().padLeft(2, '0');
  final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return '$hours:$minutes:$seconds';
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter(this.peaks, this.fraction, this.colors);
  final List<double> peaks;
  final double fraction;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final played = Paint()
      ..color = colors.primary
      ..strokeWidth = 2;
    final remaining = Paint()
      ..color = colors.outline
      ..strokeWidth = 2;
    final columns = math.max(1, (size.width / 3).floor());
    for (var i = 0; i < columns; i++) {
      final start = (i * peaks.length / columns).floor();
      final end = math
          .max(start + 1, ((i + 1) * peaks.length / columns).ceil())
          .clamp(0, peaks.length);
      var peak = 0.0;
      for (var j = start; j < end; j++) {
        peak = math.max(peak, peaks[j]);
      }
      final height = math.max(1.0, peak * size.height / 2);
      final x = (i + 0.5) * size.width / columns;
      canvas.drawLine(
        Offset(x, size.height / 2 - height),
        Offset(x, size.height / 2 + height),
        i / columns <= fraction ? played : remaining,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) =>
      oldDelegate.peaks != peaks ||
      oldDelegate.fraction != fraction ||
      oldDelegate.colors != colors;
}
