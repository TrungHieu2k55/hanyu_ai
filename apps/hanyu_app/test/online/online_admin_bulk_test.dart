import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Json _word(int index, String status) => {
  'entry_id': 'word-$index',
  'hanzi': '词$index',
  'archived': false,
  'latest': {'id': 'rev-$index', 'revision': 1, 'status': status},
  'content': {
    'pinyin_display': 'cí',
    'vietnamese': 'từ $index',
    'hsk_level': 1,
    'examples': <Json>[],
    'source_name': 'QA',
    'source_external_id': '$index',
    'source_version': '1',
    'license': 'Nội bộ',
  },
};

void main() {
  late List<(String, Json)> writes;
  late List<Uri> reads;
  late bool rejectGroupWithRev3;

  Future<void> open(WidgetTester tester, Size size) async {
    writes = [];
    reads = [];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final words = [for (var i = 0; i < 12; i++) _word(i, 'in_review')];
    final client = MockClient((request) async {
      final path = request.url.path;
      var status = 200;
      Json body;
      if (request.method == 'POST') {
        final sent = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
        writes.add((path, sent));
        final bulk = path.endsWith('/bulk-transitions');
        final rejected = bulk
            ? jsonRows(sent).any((item) => item['revision_id'] == 'rev-3')
            : path.contains('/rev-3/');
        if (rejectGroupWithRev3 && rejected) {
          status = 409;
          body = {'code': 'STALE_VERSION', 'message': 'Mục đã đổi.'};
        } else {
          body = bulk
              ? {'items': <Json>[]}
              : {'id': 'rev', 'revision': 1, 'status': sent['target_status']};
        }
      } else {
        reads.add(request.url);
        body = switch (path) {
          '/v1/admin/overview' => {
            'draft': 5,
            'in_review': 12,
            'open_reports': 0,
            'by_kind': {
              'vocabulary': {'draft': 0, 'in_review': 12},
              'tests': {'draft': 4, 'in_review': 0},
              'scenarios': {'draft': 0, 'in_review': 0},
              'lessons': {'draft': 1, 'in_review': 0},
            },
          },
          '/v1/admin/tests' => {'items': <Json>[]},
          '/v1/admin/vocabulary' => {'items': words},
          _ => words.first,
        };
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(MaterialApp(home: OnlineAdminPage(api: api)));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  setUp(() => rejectGroupWithRev3 = false);

  testWidgets('overview splits counts and a card opens the busiest list', (
    tester,
  ) async {
    await open(tester, const Size(1366, 820));
    for (final (cell, count) in [
      ('tests:draft', '4'),
      ('lessons:draft', '1'),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('queue:$cell')),
          matching: find.text(count),
        ),
        findsOneWidget,
      );
    }
    await tap(tester, find.byKey(const ValueKey('queue:all:draft')));
    expect(reads.last.path, '/v1/admin/tests');
    expect(reads.last.queryParameters['status'], 'draft');
  });

  for (final width in [390.0, 1366.0]) {
    testWidgets('publishes every reviewed word in groups at $width', (
      tester,
    ) async {
      await open(tester, Size(width, 820));
      await tap(tester, find.byKey(const ValueKey('queue:all:in_review')));
      await tap(tester, find.text('Xử lý nhiều mục'));
      expect(reads.last.queryParameters, {
        'limit': '100',
        'status': 'in_review',
      });
      await tap(tester, find.text('Chọn tất cả 12 mục đã tải'));
      await tap(tester, find.text('Áp dụng'));
      expect(find.text('Công bố 12 mục?'), findsOneWidget);
      expect(find.text('và 2 mục khác'), findsOneWidget);
      expect(writes, isEmpty);
      await tap(tester, find.text('Xác nhận'));
      expect(writes.map((write) => jsonRows(write.$2).length), [10, 2]);
      for (final (path, body) in writes) {
        expect(path, '/v1/admin/content/bulk-transitions');
        expect(body['expected_status'], 'in_review');
        expect(body['target_status'], 'published');
      }
      expect(find.text('Thành công 12/12 mục.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps review actions on screen at $width', (tester) async {
      await open(tester, Size(width, 700));
      await tap(tester, find.byKey(const ValueKey('queue:all:in_review')));
      await tap(tester, find.text('词0'));
      expect(
        find.widgetWithText(FilledButton, 'Công bố').hitTestable(),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, 'Trả về bản nháp').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Lưu phiên bản mới'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nghĩa tiếng Việt').first,
        'nghĩa mới',
      );
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(FilledButton, 'Lưu phiên bản mới').hitTestable(),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Công bố'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('one invalid item does not block the rest of its group', (
    tester,
  ) async {
    rejectGroupWithRev3 = true;
    await open(tester, const Size(1366, 820));
    await tap(tester, find.byKey(const ValueKey('queue:all:in_review')));
    await tap(tester, find.text('Xử lý nhiều mục'));
    await tap(tester, find.text('Chọn tất cả 12 mục đã tải'));
    await tap(tester, find.text('Áp dụng'));
    await tap(tester, find.text('Xác nhận'));
    expect(find.text('Thành công 11/12 mục.'), findsOneWidget);
    expect(find.textContaining('Mục đã đổi.'), findsOneWidget);
  });
}
