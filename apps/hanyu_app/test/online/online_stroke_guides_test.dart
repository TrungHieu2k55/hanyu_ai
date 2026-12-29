import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/writing/data/stroke_library.dart';
import 'package:doanchuyennganh2/features/writing/online/online_writing.dart';
import 'package:doanchuyennganh2/shared/widgets/handwriting_pad.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Preload real assets outside the fake clock used by widget tests.
class _TestGuides extends CachingAssetBundle {
  final files = <String, ByteData>{};

  @override
  Future<ByteData> load(String key) {
    final file = files[key];
    return file == null ? rootBundle.load(key) : SynchronousFuture(file);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    final file = files[key];
    if (file == null) return rootBundle.loadString(key, cache: cache);
    return SynchronousFuture(
      utf8.decode(
        file.buffer.asUint8List(file.offsetInBytes, file.lengthInBytes),
      ),
    );
  }
}

final bundle = _TestGuides();

Future<void> openCatalog(
  WidgetTester tester,
  List<String> requests, {
  bool published = false,
}) async {
  tester.view.physicalSize = const Size(360, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = MockClient((request) async {
    requests.add('${request.method} ${request.url.path}');
    if (request.url.path == '/v1/vocabulary') {
      final q = request.url.queryParameters['q'];
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'items': [
              {'hanzi': '松柏', 'pinyin': 'sōngbǎi', 'vietnamese': 'tùng bách'},
              if (q == '松')
                {'hanzi': '松', 'pinyin': 'sōng', 'vietnamese': 'cây thông'},
            ],
          }),
        ),
        200,
      );
    }
    if (request.url.path != '/v1/characters') return http.Response('{}', 404);
    return http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'items': [
            {
              'id': 'char1',
              'hanzi': '寿',
              'supports_strokes': published,
              'stroke_count': published ? 7 : null,
            },
            {'id': 'char2', 'hanzi': '䦨', 'supports_strokes': false},
          ],
          'next_cursor': null,
        }),
      ),
      200,
    );
  });
  addTearDown(client.close);
  final api = LearnerApi(
    origin: Uri.parse('https://api.example.test'),
    client: client,
    accessToken: () => 'test',
    refreshToken: (_) async => null,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.learner,
      builder: (_, child) => DefaultAssetBundle(bundle: bundle, child: child!),
      home: Scaffold(
        body: SingleChildScrollView(child: OnlineWriting(api: api)),
      ),
    ),
  );
  await tester.tap(find.text('Luyện theo thứ tự nét'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final key in ['index', '寿', '一', '松', '柏']) {
      final page = key == 'index'
          ? key
          : (key.runes.single >> 9).toRadixString(16);
      final path = 'assets/stroke_guides/$page.json';
      bundle.files[path] = await rootBundle.load(path);
    }
  });
  test('bundled guides exist for the 11 characters in the original unavailable list', () async {
    final book = await StrokeLibrary.load(rootBundle);
    expect(book.counts.length, 9574);
    const counts = [7, 9, 13, 9, 7, 15, 6, 10, 5, 11, 8];
    for (final (i, ch) in '寿孪福贷库擒百倔瓜梅贩'.split('').indexed) {
      final guide = await book.guide(ch);
      expect(guide.length, counts[i], reason: ch);
      for (final stroke in guide) {
        expect(stroke.length, greaterThanOrEqualTo(2));
        for (final p in stroke) {
          expect(p.dx, inInclusiveRange(0, 1));
          expect(p.dy, inInclusiveRange(0, 1));
        }
      }
    }
    expect(
      await StrokeLibrary.license(rootBundle),
      contains('ARPHIC PUBLIC LICENSE'),
    );
    await expectLater(book.guide('䦨'), throwsFormatException);
    expect(
      () => StrokeLibrary.normalizeMedians([
        [
          [1, 2],
          [1025, 3],
        ],
      ], 1),
      throwsFormatException,
    );
  });

  testWidgets(
    'CNN-only entry opens, search works and a local trace finishes without a server score',
    (tester) async {
      final requests = <String>[];
      await openCatalog(tester, requests);
      expect(find.text('䦨'), findsNothing);
      await tester.tap(find.text('寿'));
      await tester.pumpAndSettle();
      expect(find.text('Nét 1 / 7'), findsOneWidget);
      expect(find.text('shòu'), findsOneWidget);
      expect(find.text('tuổi thọ; sống lâu'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '䦨');
      await tester.pumpAndSettle();
      expect(find.textContaining('Chưa có mẫu'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '一一');
      await tester.pumpAndSettle();
      await tester.tap(find.text('一'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hiện nét mẫu'));
      await tester.pumpAndSettle();
      final pad = tester.widget<HandwritingPad>(find.byType(HandwritingPad));
      pad.onStart(const Offset(.118, .495));
      pad.onUpdate(const Offset(.446, .484));
      pad.onUpdate(const Offset(.90, .487));
      pad.onEnd!();
      await tester.pumpAndSettle();
      expect(find.text('Đã viết đủ 1 nét'), findsOneWidget);
      expect(find.text('yī'), findsOneWidget);
      expect(find.text('một'), findsOneWidget);
      expect(find.text('Lưu kết quả luyện nét'), findsNothing);
      expect(requests, ['GET /v1/characters']);
      await tester.ensureVisible(find.text('Luyện lại'));
      await tester.tap(find.text('Luyện lại'));
      await tester.pumpAndSettle();
      expect(find.text('Nét 1 / 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('published guides still use the versioned character endpoint', (
    tester,
  ) async {
    final requests = <String>[];
    await openCatalog(tester, requests, published: true);
    await tester.tap(find.text('寿'));
    await tester.pumpAndSettle();
    expect(requests, [
      'GET /v1/characters',
      'GET /v1/characters/char1/strokes',
    ]);
  });
  testWidgets(
    'watch, correct a reversed stroke, drill it and write again from memory',
    (tester) async {
      final requests = <String>[];
      await openCatalog(tester, requests);
      await tester.tap(find.text('寿'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem cách viết'));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.byTooltip('Tạm dừng'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Nét sau'));
      await tester.pumpAndSettle();
      expect(find.text('Nét 2 / 7'), findsOneWidget);
      await tester.tap(find.text('Quay lại viết'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('一'));
      await tester.pumpAndSettle();
      Future<void> write({bool reverse = false}) async {
        final pad = tester.widget<HandwritingPad>(find.byType(HandwritingPad));
        const a = Offset(.118, .495), b = Offset(.9, .487);
        pad.onStart(reverse ? b : a);
        pad.onUpdate(const Offset(.446, .484));
        pad.onUpdate(reverse ? a : b);
        pad.onEnd!();
        await tester.pumpAndSettle();
      }

      await write(reverse: true);
      expect(find.textContaining('ngược chiều'), findsOneWidget);
      await write();
      expect(find.text('Bạn viết'), findsOneWidget);
      expect(find.text('Chữ mẫu'), findsOneWidget);
      expect(find.textContaining('0/1 nét đúng'), findsOneWidget);
      final drill = find.text('Luyện riêng 1 nét');
      await tester.ensureVisible(drill);
      await tester.tap(drill);
      await tester.pumpAndSettle();
      await write();
      expect(find.text('Đã luyện xong 1 nét'), findsOneWidget);
      final back = find.text('Về kết quả cả chữ');
      await tester.ensureVisible(back);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.textContaining('0/1 nét đúng'), findsOneWidget);
      final blank = find.text('Tự viết trên ô trống');
      await tester.ensureVisible(blank);
      await tester.tap(blank);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tự viết theo trí nhớ'), findsOneWidget);
      await write();
      expect(find.textContaining('1/1 nét đúng'), findsOneWidget);
      expect(find.text('Luyện riêng 1 nét'), findsNothing);
      expect(requests, ['GET /v1/characters']);
    },
  );
  testWidgets(
    'meaning lookup only accepts an exact character and keeps the pad usable on a miss',
    (tester) async {
      final requests = <String>[];
      await openCatalog(tester, requests);
      for (final ch in ['松', '柏']) {
        await tester.enterText(find.byType(TextField), ch);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byWidgetPredicate((w) => w is Text && w.data == ch),
        );
        await tester.pumpAndSettle();
        expect(find.byType(HandwritingPad), findsOneWidget);
        expect(find.text('tùng bách'), findsNothing);
        expect(
          find.text(ch == '松' ? 'cây thông' : 'Chưa có nghĩa tiếng Việt'),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(requests.where((s) => s == 'GET /v1/vocabulary'), hasLength(2));
    },
  );
}
