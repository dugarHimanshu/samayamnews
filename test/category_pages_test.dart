import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_app/screens/category/category_screen.dart';
import 'package:news_app/screens/home/news_home_screen.dart';
import 'package:news_app/screens/wishes/wishes_screen.dart';
import 'package:news_app/widgets/news/news_actions.dart';

import 'support.dart';

// Client: the whole story must be visible on every page opened from Categories.

const _words = 'మహబూబ్‌నగర్ జిల్లాలో రైతులకు కొత్త పథకం ప్రారంభం అధికారులు గ్రామాల్లో పర్యటించి వివరాలు తెలుసుకున్నారు ';
String telugu(int length) => (_words * (length ~/ _words.length + 1)).substring(0, length);

Map<String, Object?> story(String id, {String? title, required String body, int? words, String? preview}) => {
      'id': id,
      'title': title ?? telugu(70),
      'summary': body.length <= 400 ? body : body.substring(0, 60),
      'bodyPreview': preview ?? body,
      'bodyWords': words ?? body.trim().split(RegExp(r'\s+')).length,
      'language': 'te',
      'authorName': 'రవి కుమార్',
      'authorDesignation': 'senior_reporter',
      'publishedAt': '2026-12-19T05:00:00Z',
    };

void serve(List<Map<String, Object?>> stories) => api['GET /articles'] = (_) => {'items': stories, 'nextCursor': null};

const page = HeadlinePagesScreen(feedKey: 'politics', categorySlug: 'politics', colors: [Colors.green, Colors.green], title: 'రాజకీయాలు', language: 'telugu');

Finder card(String id) => find.byWidgetPredicate((w) => w is HomeNewsStoryCard && w.article.id == id);

/// Every paragraph of the story on [id]'s page is complete (no "…").
void expectNothingCut(WidgetTester tester, String id) {
  final paragraphs = find.descendant(of: card(id), matching: find.byType(RichText)).evaluate().map((e) => e.renderObject).whereType<RenderParagraph>();
  expect(paragraphs, isNotEmpty);
  for (final p in paragraphs) {
    expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
  }
}

/// Where the last line of the story ends, and where the visible area ends.
(double, double) bottoms(WidgetTester tester, String id, String text) {
  final body = find.descendant(of: card(id), matching: find.textContaining(text, findRichText: true)).last;
  final view = find.descendant(of: card(id), matching: find.byType(SingleChildScrollView));
  return (tester.getBottomLeft(body).dy, tester.getBottomLeft(view).dy);
}

bool onTop(WidgetTester tester, String id) => card(id).hitTestable().evaluate().isNotEmpty;

Future<void> swipeUp(WidgetTester tester) async {
  await tester.fling(find.byType(BookPageFlip), const Offset(0, -300), 1500);
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60))); // photo of the page
  await tester.pumpAndSettle();
}

/// The store of read stories saves two seconds after a page turn.
Future<void> letSave(WidgetTester tester) => tester.pump(const Duration(seconds: 3));

void main() {
  setUpAll(startFakeServer);

  for (final size in const [Size(360, 640), Size(412, 915)]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('70/400 story is complete on ${size.width}x${size.height}, text size x$scale', (tester) async {
        final body = telugu(400);
        serve([story('a', body: body), story('b', body: telugu(120))]);
        await showOn(tester, page, size: size, textScale: scale);
        expectNothingCut(tester, 'a');
        expect(find.descendant(of: card('a'), matching: find.byType(NewsActionBar)), findsOneWidget);

        var swipes = 0;
        while (true) {
          final (end, visible) = bottoms(tester, 'a', body);
          if (end <= visible + 0.5) break;
          expect(onTop(tester, 'a'), isTrue, reason: 'turned before the end was shown');
          expect(find.byIcon(Icons.keyboard_double_arrow_down_rounded), findsWidgets);
          await swipeUp(tester);
          expect(++swipes, lessThan(20));
        }
        // Only now does a swipe turn to the next story.
        await swipeUp(tester);
        expect(onTop(tester, 'b'), isTrue);
        expect(tester.takeException(), isNull);
        await letSave(tester);
      });
    }
  }

  testWidgets('an older, longer story is loaded completely', (tester) async {
    final body = '${telugu(1500)} చివరి మాట';
    serve([story('old', body: body, preview: telugu(500))]);
    api['GET /articles/old'] = (_) => {...story('old', body: body), 'body': body};
    await showOn(tester, page);
    expect(find.textContaining('చివరి మాట', findRichText: true), findsOneWidget);
    expectNothingCut(tester, 'old');
  });

  testWidgets('says so when the rest of a long story cannot be loaded, and tries again', (tester) async {
    final body = '${telugu(1500)} చివరి మాట';
    serve([story('late', body: body, preview: telugu(500))]);
    await showOn(tester, page);
    final retry = find.text('Could not load the rest. Tap to try again.');
    expect(retry, findsOneWidget);
    api['GET /articles/late'] = (_) => {...story('late', body: body), 'body': body};
    await tester.scrollUntilVisible(retry, 200, scrollable: find.descendant(of: card('late'), matching: find.byType(Scrollable)).first);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.textContaining('చివరి మాట', findRichText: true), findsOneWidget);
  });

  testWidgets('a short story still turns with one swipe, and back again', (tester) async {
    serve([story('a', body: telugu(60), title: 'చిన్న వార్త'), story('b', body: telugu(60))]);
    await showOn(tester, page, size: const Size(412, 915));
    expect(find.byIcon(Icons.keyboard_double_arrow_down_rounded), findsNothing);
    await swipeUp(tester);
    expect(onTop(tester, 'b'), isTrue);
    await tester.fling(find.byType(BookPageFlip), const Offset(0, 300), 1500);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pumpAndSettle();
    expect(onTop(tester, 'a'), isTrue);
    await letSave(tester);
  });

  testWidgets('a wishes poster shows the longest greeting and names in full', (tester) async {
    await showOn(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: WishPoster(kind: 'birthday', recipientName: telugu(120), details: telugu(160), message: telugu(500), fromNames: telugu(300), fromDetails: telugu(160)),
        ),
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    for (final p in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
      expect(p.didExceedMaxLines, isFalse);
    }
  });
}
