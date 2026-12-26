import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/ocr/online/online_ocr.dart';
import 'package:doanchuyennganh2/features/vocabulary/data/recognition_gloss.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Future<void> openScan(
  WidgetTester tester,
  List<Json> writes, {
  String sample = '你好',
  double width = 360,
  double scale = 1,
  bool dark = false,
  bool historyOnly = false,
}) async {
  tester.view.physicalSize = Size(width, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  Json scan(String body) => {
    'status': 'completed',
    'version': 1,
    'revision': 1,
    'revision_id': 'rev-a',
    'image_state': 'ready',
    'raw_text': sample,
    'corrected_text': body,
    'tokens': [
      for (final (i, ch) in body.split('').indexed)
        {
          'hanzi': ch,
          'id': 'token-$i',
          if (i == 0) 'entry_id': 'example-entry',
        },
    ],
  };
  final client = MockClient((req) async {
    http.Response reply(Json data) =>
        http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
    if (req.method == 'POST') {
      final body = jsonDecode(utf8.decode(req.bodyBytes)) as Json;
      writes.add(body);
      if (req.url.path.endsWith('/revisions')) {
        return reply(scan(body['text'] as String));
      }
      return reply({'id': 'saved'});
    }
    if (req.url.path == '/v1/ocr/scans') {
      return reply({
        'items': [
          {
            'id': 'test',
            'text_preview': sample,
            'status': 'completed',
            'created_at': '2026-12-25T12:44:00Z',
          },
          if (historyOnly) ...[
            {
              'id': 'b',
              'text_preview': '你叫什么名字？',
              'status': 'completed',
              'created_at': '2026-12-25T11:10:00Z',
            },
            {
              'id': 'c',
              'text_preview': null,
              'status': 'failed',
              'created_at': '2026-12-20T10:00:00Z',
            },
          ],
        ],
      });
    }
    if (req.url.path == '/v1/ocr/scans/test') return reply(scan(sample));
    return http.Response('{}', 404);
  });
  addTearDown(client.close);
  final api = LearnerApi(
    origin: Uri.parse('https://api.example.test'),
    client: client,
    accessToken: () => 'test-jwt',
    refreshToken: (_) async => null,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.learnerDark : AppTheme.learner,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(child: OnlineOcr(api: api)),
      ),
    ),
  );
  await tester.tap(find.text('Lịch sử ảnh'));
  await tester.pumpAndSettle();
  if (historyOnly) return;
  await tester.tap(find.text(sample));
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, String label) async {
  final target = find.text(label).first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test('character fallback keeps supplied pinyin and never overrides a published meaning', () {
    for (final entry in {'之': 'của', '文': 'chữ viết', '立': 'đứng'}.entries) {
      final word = RecognitionGloss.fromResult({
        'hanzi': entry.key,
        'pinyin': 'test',
        'vietnamese': ' ',
      });
      expect(word.meaning, contains(entry.value));
      expect(word.pinyin, 'test');
      expect(word.sample, isTrue);
    }
    final entry = RecognitionGloss.fromResult({
      'hanzi': '文',
      'vietnamese': 'văn chương',
    });
    expect(entry.meaning, 'văn chương');
    expect(entry.sample, isFalse);
    expect(RecognitionGloss.forText('你好！')!.meaning, 'xin chào');
    expect(RecognitionGloss.forText('你好朋友来了'), isNull);
  });
  testWidgets(
    'OCR explains greetings, saves both item types, and updates after edits',
    (tester) async {
      final writes = <Json>[];
      await openScan(tester, writes);
      expect(find.text('xin chào'), findsOneWidget);
      expect(find.text('Lưu và tra lại'), findsNothing);
      expect(find.textContaining('completed'), findsNothing);
      await press(tester, 'Lưu');
      await press(tester, 'Lưu riêng');
      expect((writes[0]['source'] as Json)['kind'], 'canonical');
      final personal = (writes[1]['source'] as Json)['personal'] as Json;
      expect(personal['hanzi'], '好');
      expect(personal['vietnamese'], isNotEmpty);
      expect((personal['source'] as Json)['revision_id'], 'rev-a');
      await press(tester, 'Sửa chữ');
      await tester.enterText(find.byType(TextField), '立');
      await press(tester, 'Hủy chỉnh sửa');
      expect(find.text('xin chào'), findsOneWidget);
      await press(tester, 'Sửa chữ');
      await tester.enterText(find.byType(TextField), '文');
      await tester.pumpAndSettle();
      await press(tester, 'Lưu và tra lại');
      expect(writes.last, {'expected_version': 1, 'text': '文'});
      expect(find.text('Xem văn bản gốc'), findsOneWidget);
      expect(find.text('xin chào'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'long scans keep individual glosses readable with large text in dark mode',
    (tester) async {
      final writes = <Json>[];
      await openScan(
        tester,
        writes,
        sample: '之文立中国人我们学习汉语',
        width: 320,
        scale: 1.5,
        dark: true,
      );
      expect(find.text('zhī'), findsOneWidget);
      expect(find.textContaining('trợ từ'), findsOneWidget);
      expect(find.textContaining('đứng'), findsOneWidget);
      await press(tester, 'Xóa kết quả');
      await press(tester, 'Giữ lại');
      expect(writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'history groups dated scans and opens the right result on compact displays',
    (tester) async {
      await openScan(
        tester,
        [],
        historyOnly: true,
        width: 320,
        scale: 1.45,
        dark: true,
      );
      expect(find.text('2 ảnh'), findsOneWidget);
      expect(find.text('1 ảnh'), findsOneWidget);
      expect(find.text('Chưa đọc được'), findsOneWidget);
      expect(find.text('Đọc ảnh mới'), findsOneWidget);
      expect(find.text('xin chào'), findsOneWidget);
      expect(find.text('bạn tên gì?'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await press(tester, '你好');
      expect(find.text('Sửa chữ'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Đọc ảnh mới'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
