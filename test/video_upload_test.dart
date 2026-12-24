import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_app/models/news_article.dart';
import 'package:news_app/screens/contributor/video_edit_screen.dart';
import 'package:news_app/screens/reels/reels_screen.dart' show reelFit;
import 'package:news_app/services/submission_service.dart';
import 'package:news_app/services/video_prep.dart';
import 'package:pro_video_editor/pro_video_editor.dart' show RenderCanceledException, VideoMetadata;

const s = Duration(seconds: 1);

VideoMetadata meta(int seconds) => VideoMetadata(
      duration: s * seconds, extension: 'mp4', fileSize: 1, resolution: const Size(1080, 1920), rotation: 0, bitrate: 1);

final pixel = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class FakePrep extends VideoPrep {
  final Object? error;
  final List<(Duration, Duration, Duration)> calls = [];
  FakePrep({this.error});

  @override
  Future<List<Uint8List>> frames(String path, List<Duration> at) async => [for (final _ in at) pixel];

  @override
  Future<PreparedVideo> prepare(String path,
      {required VideoMetadata info, required Duration start, required Duration end, required Duration coverAt, required String taskId, void Function(double)? onProgress}) async {
    calls.add((start, end, coverAt));
    onProgress?.call(0.5);
    if (error != null) throw error!;
    return PreparedVideo(path: '/nowhere.mp4', sizeBytes: 5, duration: end - start);
  }
}

void main() {
  group('trim', () {
    test('never longer than 30 seconds; the moved edge stays', () {
      expect(clampTrim(s * 10, s * 60, s * 90, movedStart: true), (start: s * 10, end: s * 40));
      expect(clampTrim(s * 10, s * 60, s * 90), (start: s * 30, end: s * 60));
      expect(clampTrim(s * 80, s * 200, s * 90, movedStart: true), (start: s * 80, end: s * 90));
    });
    test('never shorter than 1 second, also at the ends', () {
      expect(clampTrim(s * 20, s * 20, s * 20, movedStart: true), (start: s * 19, end: s * 20));
      expect(clampTrim(Duration.zero, Duration.zero, s * 20), (start: Duration.zero, end: s));
      expect(clampTrim(Duration.zero, s, s ~/ 2), (start: Duration.zero, end: s ~/ 2));
    });
  });

  test('shrinks to 720p, never enlarges', () {
    expect(videoScale(const Size(2160, 3840)), closeTo(1 / 3, 1e-9));
    expect(videoScale(const Size(1920, 1080)), closeTo(2 / 3, 1e-9));
    expect(videoScale(const Size(480, 848)), 1);
  });

  test('vertical reels fill the screen, others are shown whole', () {
    expect(reelFit(const Size(720, 1280)), BoxFit.cover);
    expect(reelFit(const Size(1280, 720)), BoxFit.contain);
    expect(reelFit(const Size(720, 720)), BoxFit.contain);
  });

  test('cover photo comes from the API and old stories have none', () {
    expect(NewsArticle.fromApi({'image': {'medium': 'v.mp4', 'poster': 'p.webp'}}).posterUrl, 'p.webp');
    expect(NewsArticle.fromApi({'image': {'medium': 'v.mp4'}}).posterUrl, '');
  });

  group('upload', () {
    late Directory dir;
    late File file;
    setUp(() {
      HttpOverrides.global = null; // these tests use a real server on this computer
      dir = Directory.systemTemp.createTempSync('m2m');
      file = File('${dir.path}/v.mp4')..writeAsBytesSync(List.generate(3 * 1024 * 1024, (i) => i % 251));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<HttpServer> serve(Future<void> Function(HttpRequest) on) async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      server.listen(on);
      addTearDown(() => server.close(force: true));
      return server;
    }

    Uri url(HttpServer x) => Uri.parse('http://127.0.0.1:${x.port}/up');

    test('sends the whole file with progress', () async {
      final got = BytesBuilder();
      String? type;
      final server = await serve((r) async {
        type = r.headers.value('content-type');
        await r.forEach(got.add);
        await r.response.close();
      });
      final seen = <double>[];
      await SubmissionService.putFile(url(server), file, 'video/mp4', onProgress: seen.add);
      expect(got.takeBytes(), file.readAsBytesSync());
      expect(type, 'video/mp4');
      expect(seen.last, 1);
      expect(seen.length, greaterThan(5));
      expect([...seen]..sort(), seen);
    });

    test('fails on a server error', () async {
      final server = await serve((r) async {
        await r.drain<void>();
        r.response.statusCode = 500;
        await r.response.close();
      });
      await expectLater(SubmissionService.putFile(url(server), file, 'video/mp4'), throwsException);
    });

    test('fails when the connection hangs or breaks', () async {
      final hang = await serve((r) => r.drain<void>());
      await expectLater(SubmissionService.putFile(url(hang), file, 'video/mp4', stall: const Duration(milliseconds: 400)), throwsException);
      final drop = await serve((r) async => (await r.response.detachSocket(writeHeaders: false)).destroy());
      await expectLater(SubmissionService.putFile(url(drop), file, 'video/mp4'), throwsException);
    });
  });

  group('screen', () {
    Future<List<PreparedVideo?>> open(WidgetTester t, FakePrep prep, int seconds, {Size size = const Size(360, 640)}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final result = <PreparedVideo?>[];
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => result.add(await Navigator.push<PreparedVideo>(
                c, MaterialPageRoute(builder: (_) => VideoEditScreen(path: '/none.mp4', info: meta(seconds), prep: prep)))),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return result;
    }

    testWidgets('a long video starts trimmed to 30 seconds and returns', (t) async {
      final prep = FakePrep();
      final result = await open(t, prep, 95);
      expect(find.textContaining('Choose the part to keep'), findsOneWidget);
      expect(find.text('30 sec'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Cover photo 6'));
      await t.pump();
      await t.tap(find.text('Use this video'));
      await t.pumpAndSettle();
      expect(prep.calls.single, (Duration.zero, s * 30, const Duration(milliseconds: 27500)));
      expect(result.single!.duration, s * 30);
    });

    testWidgets('dragging can never select more than 30 seconds', (t) async {
      final prep = FakePrep();
      await open(t, prep, 120);
      final box = t.getRect(find.byKey(const Key('video-trim')));
      await t.dragFrom(Offset(box.left + 24 + (box.width - 48) * 0.25, box.center.dy), const Offset(150, 0));
      await t.pumpAndSettle();
      await t.tap(find.text('Use this video'));
      await t.pumpAndSettle();
      final (start, end, _) = prep.calls.single;
      expect(start, greaterThan(Duration.zero));
      expect(end - start, s * 30);
    });

    testWidgets('a short video is kept whole', (t) async {
      final prep = FakePrep();
      await open(t, prep, 12);
      expect(find.text('12 sec'), findsOneWidget);
      await t.tap(find.text('Use this video'));
      await t.pumpAndSettle();
      expect(prep.calls.single.$2, s * 12);
    });

    testWidgets('failing or cancelling keeps the screen open', (t) async {
      for (final e in [Exception('codec'), const RenderCanceledException()]) {
        final result = await open(t, FakePrep(error: e), 12);
        await t.tap(find.text('Use this video'));
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text('Use this video'), findsOneWidget);
        expect(find.textContaining('could not be prepared'), e is RenderCanceledException ? findsNothing : findsOneWidget);
        expect(result, isEmpty);
        await t.pumpWidget(const SizedBox());
      }
    });
  });
}
