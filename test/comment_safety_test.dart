import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_app/models/news_article.dart';
import 'package:news_app/screens/admin/reported_comments_screen.dart';
import 'package:news_app/screens/home/onboarding/welcome_screen.dart';
import 'package:news_app/screens/settings/blocked_people_screen.dart';
import 'package:news_app/utils/web_links.dart';
import 'package:news_app/widgets/news/news_actions.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support.dart';

String _part(Map<String, Object> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

/// Signs in as [id] on the fake server only.
Future<void> _signIn(String id) async {
  final exp = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  final token = '${_part({'alg': 'HS256', 'typ': 'JWT'})}.${_part({'sub': id, 'exp': exp})}.x';
  await Supabase.instance.client.auth.recoverSession(jsonEncode({
    'access_token': token,
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': exp,
    'refresh_token': 'r',
    'user': {'id': id, 'aud': 'authenticated', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-01-01T00:00:00Z'},
  }));
}

Map<String, Object> _comment(String id, String user, String body) =>
    {'id': id, 'userId': user, 'author': 'Name $user', 'body': body, 'createdAt': '2026-12-25T00:00:00Z'};

void main() {
  setUpAll(startFakeServer);
  setUp(() {
    sent.clear();
    api.clear();
  });

  Future<void> openComments(WidgetTester tester) async {
    api['GET /articles/a1/comments'] = (_) => {
          'items': [_comment('c1', 'ravi', 'Rude words'), _comment('c2', 'me', 'My own'), _comment('c3', 'ravi', 'More rude words')],
          'nextCursor': null,
        };
    await showOn(tester, Scaffold(body: CommentsSheet(article: NewsArticle.fromApi({'id': 'a1', 'title': 't'}))));
  }

  testWidgets('a guest is asked to sign in before reporting', (tester) async {
    await openComments(tester);
    await tester.tap(find.byTooltip('Report or block').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report comment'));
    await tester.pumpAndSettle();
    expect(find.text('Please sign in to report a comment.'), findsOneWidget);
    expect(sent.where((r) => r.method != 'GET'), isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a reader can report a comment and block a person, but not themself', (tester) async {
    await tester.runAsync(() => _signIn('me'));
    api['POST /comments/c1/report'] = (_) => {};
    api['PUT /me/blocks/ravi'] = (_) => {};
    await openComments(tester);
    expect(find.byTooltip('Report or block'), findsNWidgets(2)); // not on "My own"

    await tester.tap(find.byTooltip('Report or block').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report comment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abusive or hateful'));
    await tester.pumpAndSettle();
    expect(sentTo('POST /comments/c1/report').single.body, '{"reason":"abuse"}');
    expect(find.text('Thank you. Our editors will check this comment.'), findsOneWidget);

    await tester.tap(find.byTooltip('Report or block').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block Name ravi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block'));
    await tester.pumpAndSettle();
    expect(sentTo('PUT /me/blocks/ravi'), hasLength(1));
    expect(find.text('Rude words'), findsNothing);
    expect(find.text('More rude words'), findsNothing);
    expect(find.text('My own'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a blocked person can be unblocked', (tester) async {
    api['GET /me/blocks'] = (_) => {'items': [{'id': 'ravi', 'name': 'Ravi'}]};
    api['DELETE /me/blocks/ravi'] = (_) => {};
    await showOn(tester, const BlockedPeopleScreen());
    await tester.tap(find.text('Unblock'));
    await tester.pumpAndSettle();
    expect(sentTo('DELETE /me/blocks/ravi'), hasLength(1));
    expect(find.text('You have not blocked anyone.'), findsOneWidget);
  });

  testWidgets('editors keep or delete reported comments', (tester) async {
    Map<String, Object> reported(String id, String body) =>
        {'id': id, 'author': 'Ravi', 'body': body, 'articleTitle': 'Story', 'reports': 2, 'reasons': ['abuse', 'spam']};
    api['GET /editor/reported-comments'] = (_) => {'items': [reported('c1', 'First'), reported('c2', 'Second')]};
    api['DELETE /comments/c1'] = (_) => {};
    api['POST /editor/reported-comments/c2/keep'] = (_) => {};
    await showOn(tester, const ReportedCommentsScreen(), size: const Size(320, 640), textScale: 1.4);
    expect(find.text('2 reports: Abusive or hateful, Spam or advertising'), findsNWidgets(2));
    await tester.tap(find.text('Delete').first);
    await tester.pumpAndSettle();
    expect(sentTo('DELETE /comments/c1'), hasLength(1));
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(sentTo('POST /editor/reported-comments/c2/keep'), hasLength(1));
    expect(find.text('No reported comments.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sign-in note shows both links', (tester) async {
    await showOn(tester, const Scaffold(body: TermsNote()));
    expect(find.textContaining('Terms & Privacy Policy', findRichText: true), findsOneWidget);
  });

  testWidgets('only sign-in choices that work are shown', (tester) async {
    await showOn(tester, const WelcomeScreen());
    expect(find.text('Continue with Email'), findsOneWidget);
    expect(find.textContaining('Google'), findsNothing);
    expect(find.textContaining('Mobile'), findsNothing);
    expect(find.text('OR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
