import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../services/playback_history.dart';

class PlaylistEntry {
  const PlaylistEntry({
    required this.source,
    required this.title,
    this.audioUrl,
  });

  final String source;
  final String title;
  final String? audioUrl;
}

class _VideoChapter {
  const _VideoChapter({
    required this.title,
    required this.start,
    required this.end,
  });

  final String title;
  final Duration start;
  final Duration end;
}

class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({
    super.key,
    required this.source,
    required this.title,
    this.audioUrl,
    this.playlist,
    this.initialIndex = 0,
  });

  final String source;
  final String title;
  final String? audioUrl;
  final List<PlaylistEntry>? playlist;
  final int initialIndex;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late final Player _player;
  late final VideoController _controller;

  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<double>? _volumeSub;

  late List<PlaylistEntry> _playlist;
  late int _currentIndex;

  BoxFit _fit = BoxFit.contain;
  double _rate = 1.0;
  bool _isFastForwarding = false;
  bool _isLocked = false;
  bool _isLandscape = false;

  double _volume = 100.0;
  double _brightness = 0.5;
  bool _chaptersLoaded = false;
  bool _resumeApplied = false;
  List<_VideoChapter> _chapters = const [];
  _VideoChapter? _introChapter;
  Duration _currentPosition = Duration.zero;
  Duration _totalDuration = Duration.zero;
  int _quickSkipSeconds = 85;
  DateTime _lastSavedAt = DateTime.fromMillisecondsSinceEpoch(0);

  String? _osdText;
  IconData? _osdIcon;
  Timer? _osdTimer;

  PlaylistEntry get _currentEntry => _playlist[_currentIndex];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _playlist = widget.playlist != null && widget.playlist!.isNotEmpty
        ? widget.playlist!
        : [
            PlaylistEntry(
              source: widget.source,
              title: widget.title,
              audioUrl: widget.audioUrl,
            ),
          ];
    _currentIndex = widget.initialIndex.clamp(0, _playlist.length - 1);

    _player = Player();
    _controller = VideoController(_player);
    _initBrightness();

    _volumeSub = _player.stream.volume.listen((v) {
      if (mounted) _volume = v;
    });

    _durationSub = _player.stream.duration.listen((d) {
      if (!mounted) return;
      _totalDuration = d;
      if (d > Duration.zero && !_chaptersLoaded) {
        _chaptersLoaded = true;
        _loadChapters(d);
        _applyResumeIfAvailable(d);
      }
    });

    _positionSub = _player.stream.position.listen((p) {
      if (!mounted) return;
      setState(() => _currentPosition = p);
      final now = DateTime.now();
      if (now.difference(_lastSavedAt).inSeconds >= 5) {
        _lastSavedAt = now;
        PlaybackHistory.savePosition(_currentEntry.source, p, _totalDuration);
      }
    });

    _openCurrentEntry();
  }

  Future<void> _openCurrentEntry() async {
    _chaptersLoaded = false;
    _resumeApplied = false;
    setState(() {
      _chapters = const [];
      _introChapter = null;
      _currentPosition = Duration.zero;
      _totalDuration = Duration.zero;
    });

    await _player.open(Media(_currentEntry.source));
    if (_currentEntry.audioUrl != null) {
      try {
        final platform = _player.platform;
        if (platform is NativePlayer) {
          await platform.setProperty('audio-file', _currentEntry.audioUrl!);
        }
      } catch (_) {}
    }
  }

  Future<void> _applyResumeIfAvailable(Duration total) async {
    if (_resumeApplied) return;
    _resumeApplied = true;
    final saved = await PlaybackHistory.getSavedPosition(_currentEntry.source);
    if (saved != null && saved < total - const Duration(seconds: 5)) {
      await _player.seek(saved);
      if (mounted) {
        _showOsd(
          Icons.history_rounded,
          'Lanjut dari ${_formatDuration(saved)}',
        );
      }
    }
  }

  Future<void> _playIndex(int index) async {
    if (index < 0 || index >= _playlist.length) return;
    await PlaybackHistory.savePosition(
      _currentEntry.source,
      _currentPosition,
      _totalDuration,
    );
    setState(() => _currentIndex = index);
    await _openCurrentEntry();
  }

  Future<void> _initBrightness() async {
    try {
      final b = await ScreenBrightness().application;
      if (mounted) _brightness = b.clamp(0.0, 1.0);
    } catch (_) {}
  }

  Future<void> _loadChapters(Duration totalDuration) async {
    try {
      final platform = _player.platform;
      if (platform is! NativePlayer) return;
      final raw = await platform.getProperty('chapter-list');
      final decoded = jsonDecode(raw);
      if (decoded is! List || decoded.isEmpty) return;

      final parsed = <_VideoChapter>[];
      for (var i = 0; i < decoded.length; i++) {
        final item = decoded[i];
        if (item is! Map) continue;
        final startSec = (item['time'] as num?)?.toDouble() ?? 0.0;
        final nextSec = (i + 1 < decoded.length && decoded[i + 1] is Map)
            ? ((decoded[i + 1]['time'] as num?)?.toDouble() ??
                  totalDuration.inSeconds.toDouble())
            : totalDuration.inSeconds.toDouble();
        parsed.add(
          _VideoChapter(
            title: (item['title'] as String?)?.trim().isNotEmpty == true
                ? (item['title'] as String).trim()
                : 'Chapter ${i + 1}',
            start: Duration(milliseconds: (startSec * 1000).round()),
            end: Duration(milliseconds: (nextSec * 1000).round()),
          ),
        );
      }

      final introRegex = RegExp(
        r'\b(intro|opening|op|recap)\b',
        caseSensitive: false,
      );
      _VideoChapter? intro;
      for (final ch in parsed) {
        if (introRegex.hasMatch(ch.title)) {
          intro = ch;
          break;
        }
      }

      if (mounted) {
        setState(() {
          _chapters = parsed;
          _introChapter = intro;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    PlaybackHistory.savePosition(
      _currentEntry.source,
      _currentPosition,
      _totalDuration,
    );
    _osdTimer?.cancel();
    _durationSub?.cancel();
    _positionSub?.cancel();
    _volumeSub?.cancel();
    _player.dispose();
    ScreenBrightness().resetApplicationScreenBrightness().catchError((_) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  void _showOsd(IconData icon, String text) {
    _osdTimer?.cancel();
    setState(() {
      _osdIcon = icon;
      _osdText = text;
    });
    _osdTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(() {
          _osdIcon = null;
          _osdText = null;
        });
      }
    });
  }

  Future<void> _seekBy(Duration delta) async {
    final target = _currentPosition + delta;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (_totalDuration > Duration.zero && target > _totalDuration
              ? _totalDuration
              : target);
    await _player.seek(clamped);
    final sign = delta.isNegative ? '-' : '+';
    _showOsd(
      delta.isNegative
          ? Icons.fast_rewind_rounded
          : Icons.fast_forward_rounded,
      '$sign${delta.inSeconds.abs()}s',
    );
  }

  Future<void> _skipIntro() async {
    if (_introChapter != null) {
      await _player.seek(_introChapter!.end);
      _showOsd(Icons.skip_next_rounded, 'Skipped Intro');
      return;
    }
    await _seekBy(Duration(seconds: _quickSkipSeconds));
  }

  bool get _shouldShowSkipIntro {
    if (_isLocked) return false;
    if (_introChapter != null) {
      return _currentPosition >= _introChapter!.start &&
          _currentPosition < _introChapter!.end;
    }
    return _totalDuration > const Duration(minutes: 3) &&
        _currentPosition < const Duration(minutes: 4);
  }

  void _toggleOrientation() {
    setState(() => _isLandscape = !_isLandscape);
    if (_isLandscape) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  void _cycleFit() {
    setState(() {
      if (_fit == BoxFit.contain) {
        _fit = BoxFit.cover;
      } else if (_fit == BoxFit.cover) {
        _fit = BoxFit.fill;
      } else {
        _fit = BoxFit.contain;
      }
    });
    _showOsd(Icons.aspect_ratio_rounded, _fit.name.toUpperCase());
  }

  Future<void> _showSpeedSheet() async {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    final selected = await showModalBottomSheet<double>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Playback Speed',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final s in speeds)
              ListTile(
                title: Text('${s}x'),
                trailing: _rate == s ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        ),
      ),
    );
    if (selected != null) {
      await _player.setRate(selected);
      if (mounted) setState(() => _rate = selected);
    }
  }

  Future<void> _loadExternalSubtitle() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return;
    final path = files.first.path;
    if (path == null) return;
    await _player.setSubtitleTrack(SubtitleTrack.uri(path));
    if (mounted) {
      _showOsd(Icons.subtitles_rounded, 'Subtitle: ${files.first.name}');
    }
  }

  Future<void> _showTracksSheet() async {
    final tracks = _player.state.tracks;
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.add_circle_outline_rounded),
              title: const Text(
                'Load External Subtitle (.srt / .ass / .vtt)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () async {
                Navigator.pop(context);
                await _loadExternalSubtitle();
              },
            ),
            const Divider(),
            const ListTile(
              title: Text(
                'Audio Tracks',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final audio in tracks.audio)
              ListTile(
                title: Text(
                  audio.title ?? audio.language ?? 'Audio ${audio.id}',
                ),
                trailing: _player.state.track.audio == audio
                    ? const Icon(Icons.check)
                    : null,
                onTap: () async {
                  await _player.setAudioTrack(audio);
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            const Divider(),
            const ListTile(
              title: Text(
                'Subtitle Tracks',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final sub in tracks.subtitle)
              ListTile(
                title: Text(
                  sub.title ?? sub.language ?? 'Subtitle ${sub.id}',
                ),
                trailing: _player.state.track.subtitle == sub
                    ? const Icon(Icons.check)
                    : null,
                onTap: () async {
                  await _player.setSubtitleTrack(sub);
                  if (context.mounted) Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showChaptersAndSkipSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text(
                'Quick Skip Intro Duration',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text('Saat ini: +${_quickSkipSeconds}s'),
              trailing: DropdownButton<int>(
                value: _quickSkipSeconds,
                items: const [30, 60, 85, 90, 120]
                    .map(
                      (s) => DropdownMenuItem(value: s, child: Text('+${s}s')),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _quickSkipSeconds = v);
                  Navigator.pop(context);
                },
              ),
            ),
            if (_chapters.isNotEmpty) ...[
              const Divider(),
              const ListTile(
                title: Text(
                  'Chapters (Offline Metadata)',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              for (final ch in _chapters)
                ListTile(
                  title: Text(ch.title),
                  subtitle: Text(_formatDuration(ch.start)),
                  onTap: () async {
                    await _player.seek(ch.start);
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final hasPrev = _currentIndex > 0;
    final hasNext = _currentIndex < _playlist.length - 1;

    final controlsTheme = MaterialVideoControlsThemeData(
      displaySeekBar: true,
      automaticallyImplySkipNextButton: false,
      automaticallyImplySkipPreviousButton: false,
      topButtonBar: [
        IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _currentEntry.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (_playlist.length > 1) ...[
          IconButton(
            tooltip: 'Previous Video',
            icon: Icon(
              Icons.skip_previous_rounded,
              color: hasPrev ? Colors.white : Colors.white38,
            ),
            onPressed: hasPrev ? () => _playIndex(_currentIndex - 1) : null,
          ),
          IconButton(
            tooltip: 'Next Video',
            icon: Icon(
              Icons.skip_next_rounded,
              color: hasNext ? Colors.white : Colors.white38,
            ),
            onPressed: hasNext ? () => _playIndex(_currentIndex + 1) : null,
          ),
        ],
        IconButton(
          tooltip: 'Chapters & Skip Intro',
          icon: const Icon(Icons.fast_forward_rounded, color: Colors.white),
          onPressed: _showChaptersAndSkipSheet,
        ),
        IconButton(
          tooltip: 'Speed (${_rate}x)',
          icon: const Icon(Icons.speed_rounded, color: Colors.white),
          onPressed: _showSpeedSheet,
        ),
        IconButton(
          tooltip: 'Audio & Subtitles',
          icon: const Icon(Icons.subtitles_rounded, color: Colors.white),
          onPressed: _showTracksSheet,
        ),
        IconButton(
          tooltip: 'Aspect Ratio',
          icon: const Icon(Icons.aspect_ratio_rounded, color: Colors.white),
          onPressed: _cycleFit,
        ),
        IconButton(
          tooltip: 'Rotate Screen',
          icon: const Icon(Icons.screen_rotation_rounded, color: Colors.white),
          onPressed: _toggleOrientation,
        ),
        IconButton(
          tooltip: 'Lock Controls',
          icon: const Icon(Icons.lock_open_rounded, color: Colors.white),
          onPressed: () => setState(() => _isLocked = true),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: MaterialVideoControlsTheme(
              normal: controlsTheme,
              fullscreen: controlsTheme,
              child: Video(
                controller: _controller,
                fit: _fit,
                controls: _isLocked ? NoVideoControls : MaterialVideoControls,
              ),
            ),
          ),
          if (!_isLocked)
            Positioned.fill(
              top: 56,
              bottom: 72,
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: () =>
                          _seekBy(const Duration(seconds: -10)),
                      onLongPressStart: (_) async {
                        setState(() => _isFastForwarding = true);
                        await _player.setRate(2.0);
                      },
                      onLongPressEnd: (_) async {
                        setState(() => _isFastForwarding = false);
                        await _player.setRate(_rate);
                      },
                      onVerticalDragUpdate: (details) async {
                        final delta = -details.delta.dy / 250;
                        _brightness = (_brightness + delta).clamp(0.0, 1.0);
                        try {
                          await ScreenBrightness()
                              .setApplicationScreenBrightness(_brightness);
                        } catch (_) {}
                        _showOsd(
                          Icons.brightness_6_rounded,
                          'Brightness ${(_brightness * 100).round()}%',
                        );
                      },
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: () =>
                          _seekBy(const Duration(seconds: 10)),
                      onLongPressStart: (_) async {
                        setState(() => _isFastForwarding = true);
                        await _player.setRate(2.0);
                      },
                      onLongPressEnd: (_) async {
                        setState(() => _isFastForwarding = false);
                        await _player.setRate(_rate);
                      },
                      onVerticalDragUpdate: (details) async {
                        final delta = -details.delta.dy / 2;
                        _volume = (_volume + delta).clamp(0.0, 100.0);
                        await _player.setVolume(_volume);
                        _showOsd(
                          _volume == 0
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          'Volume ${_volume.round()}%',
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          if (_isFastForwarding)
            Positioned(
              top: 28,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '2.0x',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(width: 4),
                      Icon(
                        Icons.fast_forward_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_osdText != null)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_osdIcon != null) ...[
                      Icon(_osdIcon, color: Colors.white, size: 22),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      _osdText!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_shouldShowSkipIntro)
            Positioned(
              right: 16,
              bottom: 84,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.black87,
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white38),
                ),
                onPressed: _skipIntro,
                icon: const Icon(Icons.skip_next_rounded),
                label: Text(
                  _introChapter != null
                      ? 'Skip Intro'
                      : 'Skip +${_quickSkipSeconds}s',
                ),
              ),
            ),
          if (_isLocked)
            Positioned(
              left: 16,
              top: 24,
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.lock_rounded, color: Colors.white),
                onPressed: () => setState(() => _isLocked = false),
              ),
            ),
        ],
      ),
    );
  }
}
