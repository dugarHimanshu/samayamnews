import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart' as cm;
import 'package:flutter_test/flutter_test.dart';
import 'package:news_app/services/media_files.dart';

class _Folder implements cm.FileSystem {
  final Directory dir;
  _Folder(this.dir);
  @override
  createFile(String name) async => const LocalFileSystem().file('${dir.path}/$name');
}

void main() {
  late HttpServer server;
  late Directory dir;
  var hits = 0;
  final body = List<int>.generate(300000, (i) => i % 251);

  setUp(() async {
    hits = 0;
    dir = await Directory.systemTemp.createTemp('m2m_files');
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) async {
      hits++;
      if (r.uri.path == '/broken.pdf') {
        // Promises more than it sends, like a connection that drops half way.
        final s = await r.response.detachSocket(writeHeaders: false);
        s.write('HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\nhalf');
        await s.flush();
        await s.close();
        return;
      }
      r.response.headers.set('cache-control', 'public, max-age=31536000');
      r.response.contentLength = body.length;
      r.response.add(body);
      await r.response.close();
    });
  });
  tearDown(() async {
    VideoFiles.testCache = null;
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  cm.CacheManager cache() => cm.CacheManager(cm.Config('t',
      repo: cm.JsonCacheInfoRepository.withFile(File('${dir.path}/index.json')), fileSystem: _Folder(dir), fileService: cm.HttpFileService()));

  test('a video is downloaded once, also when opened twice together and after a restart', () async {
    final url = 'http://127.0.0.1:${server.port}/a.mp4';
    VideoFiles.testCache = cache();
    final both = await Future.wait([VideoFiles.get(url), VideoFiles.get(url)]);
    expect(await both.first.readAsBytes(), body);
    await VideoFiles.get(url);
    expect(hits, 1);
    await Future<void>.delayed(const Duration(seconds: 4)); // the list of saved files is written a moment later
    VideoFiles.testCache = cache();
    expect(await (await VideoFiles.get(url)).length(), body.length);
    expect(hits, 1);
  });

  test('a broken magazine download fails and leaves no file', () async {
    final f = File('${dir.path}/m.pdf');
    await expectLater(downloadTo('http://127.0.0.1:${server.port}/broken.pdf', f), throwsA(anything));
    expect(f.existsSync() || File('${f.path}.part').existsSync(), isFalse);
    await downloadTo('http://127.0.0.1:${server.port}/ok.pdf', f);
    expect(await f.readAsBytes(), body);
  });
}
