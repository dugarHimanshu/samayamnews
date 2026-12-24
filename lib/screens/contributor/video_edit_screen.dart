// screens/contributor/video_edit_screen.dart
//
// Shown after a reporter picks a video: choose the part to keep (30 seconds at
// most) and the cover photo. "Done" shrinks the video on the phone and returns it.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pro_video_editor/pro_video_editor.dart' show RenderCanceledException, VideoMetadata;
import 'package:video_player/video_player.dart';

import '../../services/video_prep.dart';
import '../../utils/app_colors.dart';

class VideoEditScreen extends StatefulWidget {
  final String path;
  final VideoMetadata info;
  final VideoPrep prep;

  const VideoEditScreen({super.key, required this.path, required this.info, this.prep = const VideoPrep()});

  @override
  State<VideoEditScreen> createState() => _VideoEditScreenState();
}

class _VideoEditScreenState extends State<VideoEditScreen> {
  static const _coverCount = 6;

  VideoPlayerController? _player;
  late final Duration _total = widget.info.duration;
  late Duration _start = Duration.zero;
  late Duration _end = _total > kMaxVideoLength ? kMaxVideoLength : _total;
  RangeValues _shown = const RangeValues(0, 0); // what the slider was last drawn with
  int _cover = 0;
  List<Uint8List> _covers = const [];
  int _coverRequest = 0;
  String? _task; // set while the video is being made smaller
  double _progress = 0;

  bool get _busy => _task != null;
  bool get _tooLong => _total > kMaxVideoLength;

  @override
  void initState() {
    super.initState();
    _openPlayer();
    _loadCovers();
  }

  Future<void> _openPlayer() async {
    final p = VideoPlayerController.file(File(widget.path));
    try {
      await p.initialize();
      if (!mounted) {
        await p.dispose();
        return;
      }
      p.addListener(_loop);
      setState(() => _player = p);
      await p.play();
    } catch (_) {
      await p.dispose(); // no preview, but trimming still works
    }
  }

  /// Plays only the chosen part, again and again.
  void _loop() {
    final p = _player;
    if (p == null || !p.value.isInitialized || _busy) return;
    if (p.value.position >= _end || p.value.isCompleted) {
      p.seekTo(_start);
      p.play();
    }
  }

  List<Duration> get _coverTimes =>
      [for (var i = 0; i < _coverCount; i++) _start + (_end - _start) * ((i + 0.5) / _coverCount)];

  Future<void> _loadCovers() async {
    final request = ++_coverRequest;
    try {
      final list = await widget.prep.frames(widget.path, _coverTimes);
      if (mounted && request == _coverRequest) setState(() => _covers = list);
    } catch (_) {} // the first picture of the chosen part is used
  }

  void _onTrim(RangeValues v) {
    final start = Duration(milliseconds: v.start.round());
    final end = Duration(milliseconds: v.end.round());
    final movedStart = v.start != _shown.start; // the slider reports the other edge exactly as it was drawn
    final t = clampTrim(start, end, _total, movedStart: movedStart);
    setState(() {
      _start = t.start;
      _end = t.end;
    });
    _player?.seekTo(movedStart ? _start : _end - const Duration(milliseconds: 300));
  }

  Future<void> _done() async {
    final task = 'm2m-${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _task = task;
      _progress = 0;
    });
    await _player?.pause();
    try {
      final video = await widget.prep.prepare(
        widget.path,
        info: widget.info,
        start: _start,
        end: _end,
        coverAt: _coverTimes[_cover],
        taskId: task,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return unawaited(video.discard());
      Navigator.pop(context, video);
    } on RenderCanceledException {
      _resume();
    } catch (_) {
      _resume();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('This video could not be prepared. Please try again or choose another video.'),
        ));
      }
    }
  }

  void _resume() {
    if (!mounted) return;
    setState(() => _task = null);
    _player?.play();
  }

  @override
  void dispose() {
    if (_task != null) widget.prep.cancel(_task!);
    _player?.dispose();
    super.dispose();
  }

  static String _clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  TextStyle _text(double size, {Color color = Colors.white, FontWeight weight = FontWeight.w600}) =>
      GoogleFonts.inter(fontSize: size, color: color, fontWeight: weight);

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('Prepare video', style: _text(17, weight: FontWeight.w800)),
        ),
        body: SafeArea(child: _busy ? _working() : _editor()),
      ),
    );
  }

  Widget _working() {
    final percent = (_progress * 100).round();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Making the video smaller… $percent%', style: _text(16), textAlign: TextAlign.center),
          const SizedBox(height: 18),
          LinearProgressIndicator(
            value: _progress > 0 ? _progress : null,
            color: AppColors.yellow,
            backgroundColor: Colors.white24,
            minHeight: 6,
          ),
          const SizedBox(height: 14),
          Text('Please keep the app open.', style: _text(13, color: Colors.white70)),
          const SizedBox(height: 18),
          TextButton(
            onPressed: () => widget.prep.cancel(_task!),
            child: Text('Cancel', style: _text(14, color: AppColors.yellow)),
          ),
        ]),
      ),
    );
  }

  Widget _editor() {
    final p = _player;
    return Column(
      children: [
        Expanded(
          child: Center(
            child: p == null
                ? const Icon(Icons.videocam_rounded, color: Colors.white38, size: 64)
                : AspectRatio(aspectRatio: p.value.aspectRatio, child: VideoPlayer(p)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _tooLong
                    ? 'Videos can be ${kMaxVideoLength.inSeconds} seconds. Choose the part to keep.'
                    : 'Slide to cut the start or the end.',
                style: _text(13, color: _tooLong ? AppColors.yellow : Colors.white70),
              ),
              RangeSlider(
                key: const Key('video-trim'),
                values: _shown = RangeValues(_start.inMilliseconds.toDouble(), _end.inMilliseconds.toDouble()),
                max: _total.inMilliseconds.toDouble(),
                activeColor: AppColors.yellow,
                inactiveColor: Colors.white24,
                onChanged: _onTrim,
                onChangeEnd: (_) {
                  _player?.seekTo(_start);
                  _loadCovers();
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${_clock(_start)} – ${_clock(_end)}', style: _text(13)),
                  Text('${((_end - _start).inMilliseconds / 1000).round()} sec', style: _text(13, weight: FontWeight.w800)),
                ],
              ),
              if (_covers.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Cover photo', style: _text(13, color: Colors.white70)),
                const SizedBox(height: 8),
                Row(children: [
                  for (var i = 0; i < _covers.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == _cover,
                        label: 'Cover photo ${i + 1}',
                        child: GestureDetector(
                          onTap: () => setState(() => _cover = i),
                          child: Container(
                            height: 56,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: i == _cover ? AppColors.yellow : Colors.transparent, width: 3),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.memory(_covers[i], fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => const ColoredBox(color: Colors.white12)),
                          ),
                        ),
                      ),
                    ),
                ]),
              ],
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _done,
                child: Text('Use this video', style: _text(15, weight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
