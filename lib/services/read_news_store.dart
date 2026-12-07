// services/read_news_store.dart
//
// Remembers, on this phone, which stories the reader has already seen, so the
// "Unread" (చదవనివి) category can show only the ones they haven't.

import 'package:shared_preferences/shared_preferences.dart';

class ReadNewsStore {
  ReadNewsStore._();
  static final ReadNewsStore instance = ReadNewsStore._();

  static const _key = 'read_article_ids';
  static const _max = 3000; // keep the newest ids only; old stories drop off the feed anyway

  final List<String> _order = [];
  final Set<String> _ids = {};
  Future<void>? _loading;
  bool _saveQueued = false;

  Future<void> init() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_key) ?? const [];
      _order
        ..clear()
        ..addAll(saved);
      _ids
        ..clear()
        ..addAll(saved);
    } catch (_) {}
  }

  bool isRead(String id) => _ids.contains(id);

  /// Marks a story as seen (called when its page is shown).
  void markRead(String id) {
    if (id.isEmpty || !_ids.add(id)) return;
    _order.add(id);
    if (_order.length > _max) _ids.remove(_order.removeAt(0));
    _queueSave();
  }

  // Many pages can be shown in a row; write once per burst.
  void _queueSave() {
    if (_saveQueued) return;
    _saveQueued = true;
    Future.delayed(const Duration(seconds: 2), () async {
      _saveQueued = false;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(_key, List.of(_order));
      } catch (_) {}
    });
  }
}
