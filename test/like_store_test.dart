import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:news_app/models/news_article.dart';
import 'package:news_app/services/like_store.dart';

NewsArticle story(int likes) => NewsArticle.fromApi({'id': 's1', 'title': 't', 'likeCount': likes});

void main() {
  test('shows the reader\'s own like at once, then the server total', () async {
    final sent = <bool>[];
    final s = LikeStore(userId: () => 'u', send: (_, l) async => sent.add(l));
    expect(s.count(story(10)), 10);
    expect(await s.toggle(story(10)), true);
    expect((s.isLiked('s1'), s.count(story(10))), (true, 11));
    expect(s.count(story(25)), 25); // newer total already includes this like
    await s.toggle(story(10));
    expect((s.isLiked('s1'), s.count(story(10)), sent.join()), (false, 10, 'truefalse'));
  });

  test('a like from earlier is not counted twice', () async {
    final s = LikeStore(userId: () => 'u', fetchLiked: (ids) async => ids);
    await s.load([story(10)]);
    expect((s.isLiked('s1'), s.count(story(10)), s.count(story(0))), (true, 10, 1));
  });

  test('guests cannot like, and signing out clears hearts', () async {
    String? user = 'u';
    final s = LikeStore(userId: () => user, send: (_, _) async {});
    await s.toggle(story(1));
    user = null;
    expect((s.isLiked('s1'), await s.toggle(story(1)), s.count(story(1))), (false, false, 1));
  });

  test('goes back when saving fails', () async {
    final s = LikeStore(userId: () => 'u', send: (_, _) async => throw Exception('offline'));
    expect(await s.toggle(story(3)), false);
    expect((s.isLiked('s1'), s.count(story(3))), (false, 3));
  });

  test('fast taps are sent one after another and end on the last tap', () async {
    final sent = <bool>[];
    final first = Completer<void>();
    final s = LikeStore(userId: () => 'u', send: (_, l) async {
      sent.add(l);
      if (sent.length == 1) await first.future;
    });
    final done = s.toggle(story(3));
    await s.toggle(story(3));
    expect(sent, [true]);
    first.complete();
    await done;
    expect((sent.join(), s.isLiked('s1'), s.count(story(3))), ('truefalse', false, 3));
  });

  test('short numbers', () {
    expect([0, 999, 1000, 1250, 1999, 15900, 999999, 2500000].map(shortCount).join(' '), '0 999 1K 1.2K 1.9K 15K 999K 2.5M');
  });
}
