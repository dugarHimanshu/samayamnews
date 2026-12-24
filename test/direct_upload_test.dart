import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:news_app/screens/contributor/news_submission_form.dart';
import 'package:news_app/widgets/common/direct_upload_button.dart';

import 'support.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _Picker extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async =>
      XFile.fromData(Uint8List.fromList(_png), name: 'photo.png', path: 'photo.png');
}

Future<void> _choose(WidgetTester tester, String label, String value) async {
  final box = find.byWidgetPredicate((w) => w is DropdownMenu<String> && w.hintText == label);
  await tester.ensureVisible(box);
  final menu = tester.widget<DropdownMenu<String>>(box);
  expect(menu.dropdownMenuEntries.map((e) => e.value), contains(value));
  menu.onSelected!(value);
  await tester.pumpAndSettle();
}

Future<void> _fill(WidgetTester tester) async {
  Future<void> type(String label, String text) async {
    final field = find.widgetWithText(TextFormField, '$label *');
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
  }

  await type('Headline', 'కొత్త రోడ్డు ప్రారంభం');
  await type('Description', 'మహబూబ్‌నగర్‌లో కొత్త రోడ్డును మంత్రి ప్రారంభించారు.');
  await _choose(tester, 'Category', 'Politics');
  await _choose(tester, 'State *', 'Telangana');
  await _choose(tester, 'District *', 'Mahabubnagar');
  await type('Source', 'Official');
  await type('Author / Reporter', 'Ravi');
  await tester.ensureVisible(find.text('Reporter'));
  await tester.tap(find.text('Reporter'));
  final photo = find.text('Upload Photo');
  await tester.ensureVisible(photo);
  await tester.runAsync(() async {
    await tester.tap(photo);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pumpAndSettle();
}

Future<void> _send(WidgetTester tester, String button, String confirm) async {
  await tester.pump(const Duration(seconds: 5)); // an earlier message is gone
  await tester.pumpAndSettle();
  final b = find.text(button);
  await tester.scrollUntilVisible(b, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  await tester.tap(b);
  await tester.pumpAndSettle();
  await tester.tap(find.text(confirm));
  // The button keeps its spinner while the "published" message is open, so nothing settles.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUpAll(() async {
    await startFakeServer();
    ImagePickerPlatform.instance = _Picker();
  });

  setUp(() {
    sent.clear();
    api
      ..clear()
      ..['GET /categories'] = ((_) => {
            'items': [
              {'id': 7, 'slug': 'sports', 'nameEn': 'Sports', 'nameTe': 'క్రీడలు', 'nameHi': ''},
              {'id': 2, 'slug': 'politics', 'nameEn': 'Politics', 'nameTe': 'రాజకీయాలు', 'nameHi': ''},
            ],
          })
      ..['GET /locations'] = ((r) => {
            'items': switch (r.url.queryParameters['parent']) {
              null => [{'id': 36, 'level': 'state', 'nameEn': 'Telangana'}],
              '36' => [{'id': 500, 'level': 'district', 'parentId': 36, 'nameEn': 'Mahabubnagar'}],
              _ => const <Object>[],
            },
          })
      ..['GET /me/submission-quota'] = ((_) => {'limited': false, 'used': 0})
      ..['GET /articles'] = ((_) => {'items': const <Object>[], 'nextCursor': null})
      ..['POST /uploads'] = ((_) => {'mediaId': 'm1', 'uploadUrl': 'http://storage.test/m1'})
      ..['POST /uploads/m1/complete'] = ((_) => {'status': 'pending'})
      ..['GET /uploads/m1'] = ((_) => {'status': 'ready'});
  });

  testWidgets('publishes at once: photo first, then the story with its category and place', (tester) async {
    api['POST /editor/articles'] = (_) => {'articleId': 'new'};
    await withFakeStorage(() async {
      await showOn(tester, Scaffold(body: Center(child: DirectUploadButton(onPublished: () {}))), size: const Size(412, 915));
      await tester.tap(find.text('Direct Upload'));
      await tester.pumpAndSettle();
      await _fill(tester);
      await _send(tester, 'PUBLISH NOW', 'Publish now');
    });
    expect(find.text('News published'), findsOneWidget);
    expect(sentTo('POST /submissions'), isEmpty);
    final story = jsonDecode(sentTo('POST /editor/articles').single.body) as Map;
    expect((story['categoryId'], story['stateId'], story['districtId'], story['coverMediaId'], story['language']), (2, 36, 500, 'm1', 'te'));
    expect(story['requestId'], matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });

  testWidgets('a failure says what is wrong, and trying again cannot publish twice', (tester) async {
    Object answer = const ApiError(500, 'internal', 'Something went wrong');
    api['POST /editor/articles'] = (_) => answer;
    await withFakeStorage(() async {
      await showOn(tester, const NewsSubmissionForm(directPublish: true), size: const Size(412, 915));
      await _fill(tester);
      await _send(tester, 'PUBLISH NOW', 'Publish now');
      expect(find.textContaining('The server has a problem right now'), findsOneWidget);
      answer = const ApiError(403, 'forbidden', 'You do not have access to this');
      await _send(tester, 'PUBLISH NOW', 'Publish now');
      expect(find.text('Only editors and admins can publish directly.'), findsOneWidget);
      answer = const ApiError(400, 'bad_request', 'This category is no longer used. Please pick another one.');
      await _send(tester, 'PUBLISH NOW', 'Publish now');
      expect(find.text('This category is no longer used. Please pick another one.'), findsOneWidget);
    });
    final ids = sentTo('POST /editor/articles').map((r) => (jsonDecode(r.body) as Map)['requestId']).toSet();
    expect(ids, hasLength(1));
    expect(sentTo('POST /uploads'), hasLength(1), reason: 'the photo is sent once');
  });

  testWidgets('a photo that cannot be used stops publishing', (tester) async {
    api['GET /uploads/m1'] = (_) => {'status': 'failed'};
    await withFakeStorage(() async {
      await showOn(tester, const NewsSubmissionForm(directPublish: true), size: const Size(412, 915));
      await _fill(tester);
      await _send(tester, 'PUBLISH NOW', 'Publish now');
    });
    expect(find.text('The photo or video could not be used. Please choose another one.'), findsOneWidget);
    expect(sentTo('POST /editor/articles'), isEmpty);
  });

  testWidgets('the normal form still sends the story for review', (tester) async {
    api['POST /submissions'] = (_) => {'id': 's1', 'status': 'pending'};
    await withFakeStorage(() async {
      await showOn(tester, const NewsSubmissionForm(), size: const Size(412, 915));
      await _fill(tester);
      await _send(tester, 'SUBMIT FOR EDITORIAL REVIEW', 'Submit story');
    });
    expect(find.text('Story submitted'), findsOneWidget);
    expect(sentTo('POST /submissions'), hasLength(1));
    expect(sentTo('POST /editor/articles'), isEmpty);
  });
}
