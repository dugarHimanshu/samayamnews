import 'dart:async';
import 'dart:io' show File;
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/news_submission.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'category_repository.dart';
import 'location_repository.dart';
import 'news_service.dart';
import 'video_prep.dart';

/// Reporter-side API calls: role/quota, image upload, submitting, and "my submissions".
class SubmissionService {
  final ApiClient _api = ApiClient.instance;
  final Map<String, String?> _reasons = {};

  Future<String?> getCurrentUserRole() => AuthService.instance.getCurrentUserRole();

  /// Today's submissions (IST) for freelancers; 0 for roles without a limit.
  Future<int> getTodaySubmissionCount() async {
    final res = await _api.get('/me/submission-quota') as Map;
    return (res['used'] as int?) ?? 0;
  }

  /// Uploads a photo or video straight to storage through a signed URL issued by the API,
  /// then asks the API to process it (photos: resize to WebP and strip GPS/EXIF;
  /// videos: verified and published as-is). Returns the media id to send as `coverMediaId`.
  Future<String> uploadMedia(Uint8List bytes, {required String fileName, bool isVideo = false}) async {
    final lower = fileName.toLowerCase();
    final String contentType;
    if (isVideo) {
      contentType = lower.endsWith('.mov')
          ? 'video/quicktime'
          : lower.endsWith('.webm')
              ? 'video/webm'
              : lower.endsWith('.3gp')
                  ? 'video/3gpp'
                  : 'video/mp4';
    } else {
      contentType = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
              ? 'image/webp'
              : lower.endsWith('.heic')
                  ? 'image/heic'
                  : 'image/jpeg';
    }
    final ticket = await _api.post('/uploads', {
      'kind': isVideo ? 'video' : 'image',
      'contentType': contentType,
      'sizeBytes': bytes.length,
    }) as Map;
    final res = await http.put(
      Uri.parse(ticket['uploadUrl'].toString()),
      headers: {'content-type': contentType},
      body: bytes,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Upload failed (${res.statusCode}). Please try again.');
    }
    final mediaId = ticket['mediaId'].toString();
    await _api.post('/uploads/$mediaId/complete');
    return mediaId;
  }

  /// Uploads a video prepared by [VideoPrep], with its cover photo. Tries again by itself when the
  /// connection drops. Returns the media id to send as `coverMediaId`.
  Future<String> uploadVideo(PreparedVideo video, {void Function(double progress)? onProgress}) async {
    final ticket = await _api.post('/uploads', {
      'kind': 'video',
      'contentType': 'video/mp4',
      'sizeBytes': video.sizeBytes,
      'durationMs': video.duration.inMilliseconds,
      'withPoster': video.poster != null,
    }) as Map;
    final posterUrl = ticket['posterUploadUrl']?.toString();
    if (posterUrl != null && video.poster != null) {
      try {
        await http
            .put(Uri.parse(posterUrl), headers: {'content-type': 'image/jpeg'}, body: video.poster)
            .timeout(const Duration(seconds: 30));
      } catch (_) {} // the cover is optional
    }
    final url = Uri.parse(ticket['uploadUrl'].toString());
    for (var attempt = 1; ; attempt++) {
      try {
        await putFile(url, File(video.path), 'video/mp4', onProgress: onProgress);
        break;
      } catch (_) {
        if (attempt == 3) throw Exception('Video upload failed. Check your internet connection and try again.');
        await Future<void>.delayed(Duration(seconds: 2 * attempt));
      }
    }
    final mediaId = ticket['mediaId'].toString();
    await _api.post('/uploads/$mediaId/complete');
    return mediaId;
  }

  /// Sends a file in small pieces, so the whole video is never in memory and progress can be shown.
  /// Fails when nothing has moved for [stall], instead of waiting for ever.
  static Future<void> putFile(
    Uri url,
    File file,
    String contentType, {
    void Function(double progress)? onProgress,
    http.Client? client,
    Duration stall = const Duration(seconds: 60),
  }) async {
    final total = await file.length();
    final c = client ?? http.Client();
    final stalled = Completer<Never>();
    Timer? timer;
    void moved() {
      timer?.cancel();
      timer = Timer(stall, () {
        if (!stalled.isCompleted) stalled.completeError(TimeoutException('Upload stalled'));
      });
    }

    var sent = 0;
    final request = http.StreamedRequest('PUT', url)
      ..contentLength = total
      ..headers['content-type'] = contentType;
    moved();
    try {
      final response = c.send(request);
      final body = request.sink.addStream(file.openRead().map((chunk) {
        sent += chunk.length;
        moved();
        onProgress?.call(total == 0 ? 1 : sent / total);
        return chunk;
      })).whenComplete(request.sink.close);
      body.ignore(); // a broken connection is reported by the response
      final res = await Future.any<http.StreamedResponse>([response, stalled.future]);
      if (res.statusCode < 200 || res.statusCode >= 300) throw Exception('Upload failed (${res.statusCode})');
    } finally {
      timer?.cancel();
      stalled.future.ignore();
      c.close();
    }
  }

  Future<String> uploadImage(Uint8List bytes, {required String fileName}) =>
      uploadMedia(bytes, fileName: fileName);

  /// Waits until an uploaded photo or video is ready to be shown to readers.
  Future<void> waitUntilReady(String mediaId, {Duration every = const Duration(seconds: 2)}) async {
    for (var i = 0; i < 45; i++) {
      final m = await _api.get('/uploads/$mediaId') as Map;
      if (m['status'] == 'ready') return;
      if (m['status'] == 'failed') {
        throw ApiException(400, 'media_failed', 'The photo or video could not be used. Please choose another one.');
      }
      await Future<void>.delayed(every);
    }
    throw ApiException(409, 'media_not_ready', 'The photo or video is still being prepared. Please try again in a moment.');
  }

  /// Submits a story for review.
  Future<void> submitNews(NewsSubmission s) async {
    try {
      await _api.post('/submissions', await _storyFields(s));
    } on ApiException catch (e) {
      if (e.code == 'daily_limit_reached') {
        throw ApiException(e.status, e.code, 'Daily submission limit reached. You can submit again tomorrow.');
      }
      rethrow;
    }
  }

  /// Direct upload: the story goes live at once. The server allows this for editors and admins only.
  /// Sending the same [requestId] again never publishes the story twice.
  Future<void> publishDirect(NewsSubmission s, {required String requestId}) async {
    await _api.post('/editor/articles', {...await _storyFields(s), 'requestId': requestId});
    NewsRepository.instance.refreshLatest();
  }

  /// A random (version 4) UUID.
  static String newRequestId() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// A story in the API's shape: location and category names become ids.
  Future<Map<String, dynamic>> _storyFields(NewsSubmission s) async {
    await CategoryRepository.instance.init();
    final loc = LocationRepository.instance;
    final state = loc.state(s.state);
    final district = loc.district(s.state, s.district);
    if (state == null || district == null) throw ApiException(400, 'location', 'Please choose a valid state and district.');
    await loc.loadChildren(district.id);
    final mandal = loc.mandal(s.state, s.district, s.region);
    if (mandal != null && s.village != null) await loc.loadChildren(mandal.id);
    final village = loc.village(s.state, s.district, s.region, s.village);
    final cats = CategoryRepository.instance;
    final category = cats.byName(s.category);
    if (category == null) throw ApiException(400, 'category', 'Please choose the category again.');

    return {
      'title': s.title,
      'summary': s.description,
      'body': s.content,
      'language': detectLanguage('${s.title} ${s.description} ${s.content}'),
      'categoryId': category.id,
      'stateId': state.id,
      'districtId': district.id,
      'mandalId': mandal?.id,
      'villageId': village?.id,
      'coverMediaId': s.coverMediaId,
      'authorName': s.author,
      'authorDesignation': s.designation,
      'source': s.source.isEmpty ? null : s.source,
    };
  }

  Future<List<NewsSubmission>> fetchMySubmissions() async {
    final res = await _api.get('/me/submissions', query: {'limit': 50}) as Map;
    final list = (res['items'] as List).map((e) => NewsSubmission.fromApi(Map<String, dynamic>.from(e as Map))).toList();
    for (final s in list) {
      if (s.id != null) _reasons[s.id!] = s.rejectionReason;
    }
    return list;
  }

  /// Editor feedback for a rejected story (the editor's identity is never exposed).
  Future<String?> fetchRejectionFeedback(String submissionId) async {
    if (_reasons[submissionId] != null) return _reasons[submissionId];
    final res = await _api.get('/me/submissions/$submissionId') as Map;
    return res['rejectionReason']?.toString();
  }

  /// Telugu / Hindi script → te / hi; otherwise English.
  static String detectLanguage(String text) {
    if (RegExp(r'[ఀ-౿]').hasMatch(text)) return 'te';
    if (RegExp(r'[ऀ-ॿ]').hasMatch(text)) return 'hi';
    return 'en';
  }
}
