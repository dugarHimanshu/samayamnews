import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:path_provider/path_provider.dart';
import 'package:pro_video_editor/pro_video_editor.dart';

/// Longest video a story can have. The server checks the same limit.
const Duration kMaxVideoLength = Duration(seconds: 30);

/// Largest original file we try to open on the phone. The uploaded copy is far smaller.
const int kMaxSourceVideoMb = 1024;

const int _shortSide = 720; // 720p
const int _bitrate = 1400000; // 1.4 Mbps: 30 seconds is about 5.5 MB
const int _maxFps = 30;

/// How much to scale a video so its short side is at most 720. Never enlarges.
double videoScale(Size size) {
  final short = math.min(size.width, size.height);
  return short <= _shortSide ? 1 : _shortSide / short;
}

/// Keeps a chosen part inside the video and within [max]. The edge the user moved stays; the other one follows.
({Duration start, Duration end}) clampTrim(
  Duration start,
  Duration end,
  Duration total, {
  bool movedStart = false,
  Duration max = kMaxVideoLength,
}) {
  Duration bound(Duration d) => d < Duration.zero ? Duration.zero : (d > total ? total : d);
  start = bound(start);
  end = bound(end);
  final min = total < const Duration(seconds: 1) ? total : const Duration(seconds: 1);
  if (end - start > max) movedStart ? end = start + max : start = end - max;
  if (end - start < min) movedStart ? start = bound(end - min) : end = bound(start + min);
  if (end - start < min) start = bound(end - min);
  return (start: start, end: end);
}

/// A video ready to upload: at most 30 seconds, 720p MP4, with a cover photo.
class PreparedVideo {
  final String path;
  final int sizeBytes;
  final Duration duration;
  final Uint8List? poster;

  const PreparedVideo({required this.path, required this.sizeBytes, required this.duration, this.poster});

  /// Removes the temporary copy.
  Future<void> discard() async {
    try {
      await File(path).delete();
    } catch (_) {}
  }
}

/// Trims, shrinks and takes pictures of a video on the phone, before upload.
class VideoPrep {
  const VideoPrep();

  EditorVideo _video(String path) => EditorVideo.file(File(path));

  Future<VideoMetadata> probe(String path) => ProVideoEditor.instance.getMetadata(_video(path));

  /// Small pictures at the given times, for choosing the cover.
  Future<List<Uint8List>> frames(String path, List<Duration> at) => ProVideoEditor.instance.getThumbnails(
        ThumbnailConfigs(video: _video(path), outputSize: const Size(160, 160), timestamps: at, jpegQuality: 70),
      );

  Future<Uint8List?> _poster(String path, Duration at) async {
    try {
      final list = await ProVideoEditor.instance.getThumbnails(
        ThumbnailConfigs(
          video: _video(path),
          outputSize: const Size(1280, 1280),
          boxFit: ThumbnailBoxFit.contain,
          timestamps: [at],
          jpegQuality: 82,
        ),
      );
      return list.isEmpty || list.first.isEmpty ? null : list.first;
    } catch (_) {
      return null; // the cover is optional
    }
  }

  Future<PreparedVideo> prepare(
    String path, {
    required VideoMetadata info,
    required Duration start,
    required Duration end,
    required Duration coverAt,
    required String taskId,
    void Function(double progress)? onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final out = '${dir.path}/m2m_video_${DateTime.now().microsecondsSinceEpoch}.mp4';
    final scale = videoScale(info.resolution);
    final progress = ProVideoEditor.instance
        .progressStreamById(taskId)
        .listen((p) => onProgress?.call(p.progress.clamp(0, 1).toDouble()));
    try {
      final poster = await _poster(path, coverAt);
      await ProVideoEditor.instance.renderVideoToFile(
        out,
        VideoRenderData(
          id: taskId,
          videoSegments: [VideoSegment(video: _video(path), startTime: start, endTime: end)],
          transform: scale < 1 ? ExportTransform(scaleX: scale, scaleY: scale) : null,
          bitrate: _bitrate,
          maxFrameRate: _maxFps,
          shouldOptimizeForNetworkUse: true, // starts playing before the whole file has arrived
        ),
      );
      return PreparedVideo(path: out, sizeBytes: await File(out).length(), duration: end - start, poster: poster);
    } catch (_) {
      try {
        await File(out).delete();
      } catch (_) {}
      rethrow;
    } finally {
      await progress.cancel();
    }
  }

  Future<void> cancel(String taskId) async {
    try {
      await ProVideoEditor.instance.cancel(taskId);
    } catch (_) {} // already finished
  }
}
