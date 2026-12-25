import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

/// Keeps videos on the phone, so watching one again (or letting it repeat) downloads nothing.
/// Every download from file storage counts towards the monthly data limit.
class VideoFiles {
  VideoFiles._();

  /// About 25 short videos; the oldest are removed first. The phone may also clear them when space is low.
  @visibleForTesting
  static CacheManager? testCache;
  static final CacheManager _own = CacheManager(Config('m2mVideos', stalePeriod: const Duration(days: 14), maxNrOfCacheObjects: 25));
  static CacheManager get _cache => testCache ?? _own;

  /// The saved copy, downloaded first if needed. Asking twice at the same time downloads once.
  static Future<File> get(String url) => _cache.getSingleFile(url);

  static Future<VideoPlayerController> controller(String url) async =>
      kIsWeb ? VideoPlayerController.networkUrl(Uri.parse(url)) : VideoPlayerController.file(await get(url));
}

/// Downloads to [file]. A broken download never leaves a half file behind, and large files do not fill the memory.
/// Gives up only when no data arrives for [stall], so a slow connection can finish.
Future<void> downloadTo(String url, File file, {Duration stall = const Duration(seconds: 30), http.Client? client}) async {
  final c = client ?? http.Client();
  final part = File('${file.path}.part');
  try {
    final res = await c.send(http.Request('GET', Uri.parse(url))).timeout(stall);
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    final sink = part.openWrite();
    try {
      await sink.addStream(res.stream.timeout(stall));
    } finally {
      await sink.close();
    }
    final expected = res.contentLength;
    if (expected != null && await part.length() != expected) throw const HttpException('Incomplete download');
    await part.rename(file.path);
  } catch (_) {
    if (await part.exists()) await part.delete();
    rethrow;
  } finally {
    if (client == null) c.close();
  }
}
