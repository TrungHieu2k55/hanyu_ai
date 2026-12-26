import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/admin/online/admin_list.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final width in [360.0, 1366.0]) {
    testWidgets('lists identify questions, reports and lessons at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      final client = MockClient((request) async {
        final Json body = switch (request.url.path) {
          '/v1/admin/overview' => {
            'draft': 0,
            'in_review': 0,
            'open_reports': 1,
          },
          '/v1/admin/tests' => {'items': <Json>[]},
          '/v1/admin/questions' => {
            'items': [
              for (final kind in ['listening', 'reading'])
                {
                  'question_id': kind,
                  'position': 4,
                  'kind': kind,
                  'prompt': '他今天去哪儿？',
                  'test_title': 'Đề HSK 2 số 1',
                  'hsk_level': 2,
                },
            ],
          },
          '/v1/admin/reports' => {
            'items': [
              {
                'id': 'report',
                'kind': 'content',
                'message': 'Nghĩa chưa đúng',
                'status': 'new',
                'created_at': '2026-12-20T18:30:00Z',
                'context': {'target_kind': 'question'},
              },
            ],
          },
          '/v1/admin/path-lessons' => {
            'items': [
              {
                'id': 'lesson',
                'revision': 3,
                'hsk_level': 1,
                'title': 'Chào hỏi',
                'position': 2,
                'status': 'published',
                'word_count': 10,
              },
            ],
            'next_offset': null,
          },
          _ => throw StateError('Unexpected ${request.url.path}'),
        };
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.learner,
          home: OnlineAdminPage(api: api),
        ),
      );
      await tester.pumpAndSettle();

      Finder inList(String text) => find.descendant(
        of: find.byType(AdminList),
        matching: find.text(text),
      );

      Future<void> open(String section) async {
        if (width > 900) {
          await tester.tap(find.widgetWithText(ListTile, section));
        } else {
          final menu = find.byType(DropdownMenu<String>).first;
          await tester.ensureVisible(menu);
          await tester.tap(menu);
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(MenuItemButton, section).hitTestable().last,
          );
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await open('Danh sách câu hỏi');
      expect(find.text('Đề HSK 2 số 1 · Câu 4'), findsNWidgets(2));
      expect(inList('Nghe'), findsOneWidget);
      expect(inList('Đọc'), findsOneWidget);

      await open('Báo lỗi và hỗ trợ');
      expect(inList('Câu hỏi'), findsOneWidget);
      expect(inList('21/12/2026 01:30'), findsOneWidget);
      expect(inList('Mới'), findsOneWidget);

      await open('Bài học HSK');
      expect(inList('Chào hỏi'), findsOneWidget);
      expect(inList('10 từ'), findsOneWidget);
      expect(inList('Đã công bố · v3'), findsOneWidget);
      expect(find.text('Trang sau'), findsNothing);
    });
  }
}
