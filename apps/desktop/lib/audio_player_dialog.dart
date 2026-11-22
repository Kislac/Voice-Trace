import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'l10n/app_localizations.dart';
import 'transcript_segment.dart';
import 'waveform.dart';

abstract class AudioPlayback {
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<bool> get playing;
  Stream<double> get volume;
  Stream<String> get errors;
  Future<void> open(String path, {bool play = false});
  Future<void> toggle();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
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
  Stream<double> get volume => _player.stream.volume;
  @override
  Stream<String> get errors => _player.stream.error;
  @override
  Future<void> open(String path, {bool play = false}) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) {
      throw UnsupportedError('Native audio playback is unavailable');
    }
    await platform.setProperty('sub-auto', 'no');
    if (await platform.getProperty('sub-auto') != 'no') {
      throw StateError('Could not disable external subtitle loading');
    }
    await _player.open(Media(File(path).uri.toString()), play: play);
  }

  @override
  Future<void> toggle() => _player.playOrPause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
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
  double _volume = 100;
  bool _opening = true;
  Object? _playerError;
  Object? _waveformError;
  bool _ffmpegMissing = false;
  bool _waveformLoading = true;
  List<double>? _peaks;
  int _version = 0;
  bool _followTranscript = true;
  final GlobalKey _activeSegmentKey = GlobalKey();

  int? _activeSegmentIndex(Duration position) {
    if (widget.transcripts.isEmpty) return null;
    final segments =
        widget.transcripts[_version]['segments'] as List<TranscriptSegment>?;
    if (segments == null) return null;
    final milliseconds = position.inMilliseconds;
    final index = segments.indexWhere(
      (segment) =>
          milliseconds >= segment.startMs && milliseconds < segment.endMs,
    );
    return index < 0 ? null : index;
  }

  void _followActiveSegment() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_followTranscript) return;
      final target = _activeSegmentKey.currentContext;
      if (target != null) {
        unawaited(
          Scrollable.ensureVisible(
            target,
            alignment: 0.5,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  void _stopFollowing() {
    if (_followTranscript) setState(() => _followTranscript = false);
  }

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
          if (mounted) {
            final changed =
                _activeSegmentIndex(_position) != _activeSegmentIndex(value);
            setState(() => _position = value);
            if (changed && _followTranscript) _followActiveSegment();
          }
        }),
        player.duration.listen((value) {
          if (mounted) setState(() => _duration = value);
        }),
        player.playing.listen((value) {
          if (mounted) setState(() => _playing = value);
        }),
        player.volume.listen((value) {
          if (mounted) setState(() => _volume = value.clamp(0, 100));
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
    final activeIndex = _activeSegmentIndex(_position);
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
        height: math.max(200, MediaQuery.sizeOf(context).height * 0.65),
        child: Column(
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
                const Spacer(),
                Icon(Icons.volume_up, semanticLabel: strings.playerVolume),
                SizedBox(
                  width: 150,
                  child: Slider(
                    value: _volume,
                    min: 0,
                    max: 100,
                    semanticFormatterCallback: (value) =>
                        strings.playerVolumeValue(value.round()),
                    onChanged: _opening || _playerError != null
                        ? null
                        : (value) {
                            setState(() => _volume = value);
                            _command((player) => player.setVolume(value));
                          },
                  ),
                ),
              ],
            ),
            _WaveformTimeline(
              peaks: _peaks,
              fraction: fraction,
              position: _position,
              duration: _duration,
              enabled: durationMs > 0 && !_opening && _playerError == null,
              onSeek: (value) => _command(
                (player) => player.seek(
                  Duration(milliseconds: (value * durationMs).round()),
                ),
              ),
            ),
            if (_waveformLoading)
              Text(strings.waveformLoading)
            else if (_ffmpegMissing || _waveformError != null)
            Tooltip(
              message: _ffmpegMissing
                    ? strings.waveformMissing
                    : strings.waveformError('$_waveformError'),
              child: Text(
                _ffmpegMissing
                    ? strings.waveformMissing
                    : strings.waveformError('$_waveformError'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            Expanded(
              child: Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
                    _stopFollowing();
                  }
                },
                child: NotificationListener<UserScrollNotification>(
                  onNotification: (notification) {
                    if (notification.direction != ScrollDirection.idle) {
                      _stopFollowing();
                    }
                    return false;
                  },
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (transcript == null)
                          Text(strings.noTranscripts)
                        else ...[
                          DropdownButtonFormField<int>(
                            initialValue: _version,
                            decoration: InputDecoration(
                              labelText: strings.playerTranscriptVersion,
                            ),
                            items: [
                              for (
                                var i = 0;
                                i < widget.transcripts.length;
                                i++
                              )
                                DropdownMenuItem(
                                  value: i,
                                  child: Text(
                                    '${widget.transcripts[i]['engine']} / ${widget.transcripts[i]['model']} — ${widget.transcripts[i]['createdAt']}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _version = value);
                                if (_followTranscript) _followActiveSegment();
                              }
                            },
                          ),
                          if (segments == null || segments.isEmpty) ...[
                            Text(strings.noTranscriptTiming),
                            SelectableText(transcript['text'] as String),
                          ] else ...[
                            Text(strings.segmentTimingNote),
                            ExpansionTile(
                              title: Text(strings.fullTranscript),
                              children: [
                                SelectableText(transcript['text'] as String),
                              ],
                            ),
                            for (
                              var index = 0;
                              index < segments.length;
                              index++
                            )
                              _SegmentRow(
                                key: index == activeIndex
                                    ? _activeSegmentKey
                                    : null,
                                segment: segments[index],
                                active: index == activeIndex,
                                onTap: _opening || _playerError != null
                                    ? null
                                    : () => _command(
                                        (player) => player.seek(
                                          Duration(
                                            milliseconds:
                                                segments[index].startMs,
                                          ),
                                        ),
                                      ),
                              ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (segments != null && segments.isNotEmpty)
          FilterChip(
            label: Text(strings.followTranscript),
            selected: _followTranscript,
            onSelected: (value) {
              setState(() => _followTranscript = value);
              if (value) _followActiveSegment();
            },
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.close),
        ),
      ],
    );
  }
}

class _SegmentRow extends StatelessWidget {
  const _SegmentRow({
    super.key,
    required this.segment,
    required this.active,
    required this.onTap,
  });

  final TranscriptSegment segment;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = active ? colors.onPrimary : colors.onSurface;
    return Semantics(
      selected: active,
      child: Material(
        color: active ? colors.primary : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_time(Duration(milliseconds: segment.startMs))} – ${_time(Duration(milliseconds: segment.endMs))}',
                  style: TextStyle(
                    color: foreground,
                    fontWeight: active ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    segment.text,
                    style: TextStyle(
                      color: foreground,
                      fontWeight: active ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _time(Duration duration) {
  final hours = duration.inHours.toString().padLeft(2, '0');
  final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return '$hours:$minutes:$seconds';
}

class _WaveformTimeline extends StatelessWidget {
  const _WaveformTimeline({
    required this.peaks,
    required this.fraction,
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeek,
  });

  final List<double>? peaks;
  final double fraction;
  final Duration position;
  final Duration duration;
  final bool enabled;
  final ValueChanged<double> onSeek;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    void adjust(double delta) => onSeek((fraction + delta).clamp(0, 1));
    return Semantics(
      label: strings.playerTimeline,
      value: '${_time(position)} / ${_time(duration)}',
      increasedValue: _time(
        Duration(
          milliseconds:
              (duration.inMilliseconds * (fraction + 0.05).clamp(0, 1)).round(),
        ),
      ),
      decreasedValue: _time(
        Duration(
          milliseconds:
              (duration.inMilliseconds * (fraction - 0.05).clamp(0, 1)).round(),
        ),
      ),
      onIncrease: enabled ? () => adjust(0.05) : null,
      onDecrease: enabled ? () => adjust(-0.05) : null,
      child: Focus(
        onKeyEvent: (node, event) {
          if (!enabled || (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
            return KeyEventResult.ignored;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            adjust(0.05);
          } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            adjust(-0.05);
          } else {
            return KeyEventResult.ignored;
          }
          return KeyEventResult.handled;
        },
        child: SizedBox(
          height: 80,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: enabled && width > 0
                    ? (details) => onSeek(
                        (details.localPosition.dx / width).clamp(0.0, 1.0),
                      )
                    : null,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _WaveformPainter(
                          peaks ?? const [],
                          fraction,
                          colors,
                        ),
                      ),
                    ),
                    Positioned(
                      left: (width * fraction).clamp(
                        0.0,
                        math.max(0.0, width - 2),
                      ),
                      top: 0,
                      bottom: 0,
                      child: Container(width: 2, color: colors.primary),
                    ),
                    Positioned(
                      left: (width * fraction - 28).clamp(
                        0.0,
                        math.max(0.0, width - 70),
                      ),
                      top: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          child: Text(
                            _time(position),
                            style: TextStyle(
                              color: colors.onPrimary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter(this.peaks, this.fraction, this.colors);
  final List<double> peaks;
  final double fraction;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty) return;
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
