// services/like_store.dart
//
// The reader's likes, shared by every screen so a story shows the same heart and
// count everywhere. Only signed-in readers can like.

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/news_article.dart';
import 'api_client.dart';

class LikeStore extends ChangeNotifier {
  LikeStore({String? Function()? userId, Future<List<String>> Function(List<String> ids)? fetchLiked, Future<void> Function(String id, bool liked)? send})
      : _userId = userId ?? (() => Supabase.instance.client.auth.currentSession?.user.id),
        _fetchLiked = fetchLiked ?? _apiFetch,
        _send = send ?? _apiSend;

  static final LikeStore instance = LikeStore();

  final String? Function() _userId;
  final Future<List<String>> Function(List<String> ids) _fetchLiked;
  final Future<void> Function(String id, bool liked) _send;

  final Set<String> _liked = {};
  final Set<String> _sending = {};
  // The count after the reader's own tap, used until the server sends a newer total.
  final Map<String, ({int server, int shown})> _counts = {};
  String? _owner;

  static Future<List<String>> _apiFetch(List<String> ids) async {
    final res = await ApiClient.instance.get('/me/state', query: {'ids': ids.join(',')}) as Map;
    return (res['liked'] as List).map((e) => e.toString()).toList();
  }

  static Future<void> _apiSend(String id, bool liked) async =>
      liked ? await ApiClient.instance.put('/me/likes/$id') : await ApiClient.instance.delete('/me/likes/$id');

  /// Forgets the previous reader's likes after signing out or changing account.
  void _checkOwner() {
    final id = _userId();
    if (id == _owner) return;
    _owner = id;
    _liked.clear();
    _counts.clear();
  }

  bool get signedIn => _userId() != null;

  bool isLiked(String id) {
    _checkOwner();
    return _liked.contains(id);
  }

  int count(NewsArticle a) {
    final mine = isLiked(a.id) ? 1 : 0;
    final c = _counts[a.id];
    final n = c != null && c.server == a.likeCount ? c.shown : a.likeCount;
    return n < mine ? mine : n;
  }

  /// Which of these stories the signed-in reader already liked.
  Future<void> load(Iterable<NewsArticle> articles) async {
    _checkOwner();
    final owner = _owner;
    final ids = articles.map((a) => a.id).where((id) => id.isNotEmpty).toSet().toList();
    if (owner == null) return;
    for (var i = 0; i < ids.length; i += 50) {
      final part = ids.skip(i).take(50).where((id) => !_sending.contains(id)).toList();
      if (part.isEmpty) continue;
      try {
        final liked = (await _fetchLiked(part)).toSet();
        if (_userId() != owner) return;
        for (final id in part) {
          if (_sending.contains(id)) continue; // tapped meanwhile: the tap wins
          liked.contains(id) ? _liked.add(id) : _liked.remove(id);
        }
        notifyListeners();
      } catch (_) {}
    }
  }

  void _set(NewsArticle a, bool liked) {
    if (_liked.contains(a.id) == liked) return;
    final shown = count(a) + (liked ? 1 : -1);
    _counts[a.id] = (server: a.likeCount, shown: shown < 0 ? 0 : shown);
    liked ? _liked.add(a.id) : _liked.remove(a.id);
    notifyListeners();
  }

  /// Changes the heart at once, then saves it. False if it could not be saved (the heart goes back).
  Future<bool> toggle(NewsArticle a) async {
    if (!signedIn || a.id.isEmpty) return false;
    final before = isLiked(a.id);
    final owner = _owner;
    _set(a, !before);
    if (!_sending.add(a.id)) return true; // the save already running picks up this tap
    var saved = before;
    try {
      while (_userId() == owner && _liked.contains(a.id) != saved) {
        final want = !saved;
        await _send(a.id, want);
        saved = want;
      }
      return true;
    } catch (_) {
      if (_userId() == owner) _set(a, saved);
      return false;
    } finally {
      _sending.remove(a.id);
    }
  }
}

/// 950 → "950", 1200 → "1.2K", 15000 → "15K", 2500000 → "2.5M". Never rounds up.
String shortCount(int n) {
  if (n < 1000) return '$n';
  final (unit, suffix) = n < 1000000 ? (1000, 'K') : (1000000, 'M');
  final tenths = n * 10 ~/ unit;
  return tenths >= 100 || tenths % 10 == 0 ? '${tenths ~/ 10}$suffix' : '${tenths ~/ 10}.${tenths % 10}$suffix';
}
