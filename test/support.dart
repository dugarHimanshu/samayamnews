import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:news_app/services/api_client.dart';
import 'package:news_app/widgets/common/text_limit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Answers of the fake server: "GET /articles" → body. A missing answer is a 404.
final Map<String, Object? Function(http.Request)> api = {};

/// Everything the app sent, e.g. "POST /submissions".
final List<http.Request> sent = [];

Iterable<http.Request> sentTo(String route) => sent.where((r) => _route(r) == route);

String _route(http.Request r) => '${r.method} ${r.url.path.replaceFirst('/v1', '')}';

class ApiError {
  final int status;
  final String code, message;
  const ApiError(this.status, this.code, this.message);
}

/// Uploads go to storage outside the API client; inside [body] they reach the fake server too.
Future<void> withFakeStorage(Future<void> Function() body) => http.runWithClient(body, () => MockClient((_) async => http.Response('', 200)));

/// Starts the app's services against the fake server. Call once from setUpAll.
Future<void> startFakeServer() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  SharedPreferences.setMockInitialValues({});
  await _loadTeluguFont();
  final client = MockClient((r) async {
    sent.add(r);
    final answer = api[_route(r)];
    if (answer == null) return _json({'error': {'code': 'not_found', 'message': 'Not found'}}, 404);
    final body = answer(r);
    if (body is ApiError) return _json({'error': {'code': body.code, 'message': body.message}}, body.status);
    return _json(body, 200);
  });
  await http.runWithClient(() async {
    ApiClient.instance; // created here, so it uses the fake server
    await Supabase.initialize(
      url: 'http://supabase.test',
      publishableKey: 'test',
      httpClient: client,
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
      debug: false,
    );
  }, () => client);
}

http.Response _json(Object? body, int status) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

/// Real Telugu letters where the computer has them; otherwise the (wider) test font is used.
Future<void> _loadTeluguFont() async {
  for (final path in ['/System/Library/Fonts/KohinoorTelugu.ttc', '/usr/share/fonts/truetype/noto/NotoSansTelugu-Regular.ttf']) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = ByteData.sublistView(file.readAsBytesSync());
    for (final family in ['Ramabhadra_regular', 'NotoSerifTelugu_regular', 'NotoSerifTelugu_600', 'NotoSansTelugu_regular', 'NotoSansTelugu_600', 'NotoSansTelugu_800', 'NotoSansTelugu_900']) {
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    }
    return;
  }
}

/// Shows [page] on a phone of this size.
Future<void> showOn(WidgetTester tester, Widget page, {Size size = const Size(360, 640), double textScale = 1, EdgeInsets bars = const EdgeInsets.only(top: 24, bottom: 24)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = tester.view.viewPadding = FakeViewPadding(top: bars.top, bottom: bars.bottom);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(navigatorKey: appNavigatorKey, debugShowCheckedModeBanner: false, home: page));
  await tester.pumpAndSettle();
}
