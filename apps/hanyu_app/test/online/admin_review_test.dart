import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// One list section: its name, the URL that lists it and what it writes to.
typedef _Section = ({String label, String list, String write, bool lesson});

const _sections = <_Section>[
  (
    label: 'Từ vựng',
    list: '/v1/admin/vocabulary',
    write: '/v1/admin/content/vocabulary/revisions/r1/transitions',
    lesson: false,
  ),
  (
    label: 'Bài học HSK',
    list: '/v1/admin/path-lessons',
    write: '/v1/admin/path-lessons/x/status',
    lesson: true,
  ),
  (
    label: 'Ngữ pháp, nghe, đọc',
    list: '/v1/admin/study-lessons',
    write: '/v1/admin/study-lessons/x/status',
    lesson: true,
  ),
];

void main() {
  for (final section in _sections) {
    for (final width in [390.0, 1366.0]) {
      testWidgets('${section.label}: sent, read and published at $width', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.reset);
        var status = 'draft', refuse = false;
        final moves = <String>[];

        Json row() => {
          'id': 'x',
          'entry_id': 'x',
          'title': 'Mục thử',
          'hanzi': section.lesson ? null : '被迫',
          'kind': 'reading',
          'hsk_level': 1,
          'position': 1,
          'word_count': 10,
          'revision': 1,
          'status': status,
          'archived': false,
          'latest': {'id': 'r1', 'revision': 1, 'status': status},
          'content': {
            'kind': 'reading',
            'hsk_level': 1,
            'title': 'Mục thử',
            'pinyin_display': 'bèipò',
            'vietnamese': 'bị buộc phải',
            'explanation': 'Giải thích',
            'text': '小明去学校。',
            'pinyin': '',
            'prompt': '小明去哪儿？',
            'options': ['学校', '家'],
            'correct_index': 0,
            'feedback': 'Đi học.',
          },
          'words': [
            {'hanzi': '学校', 'pinyin': 'xuéxiào', 'vietnamese': 'trường học'},
          ],
          'history': <Json>[],
        };

        final client = MockClient((request) async {
          final path = request.url.path;
          http.Response reply(Json body, [int code = 200]) =>
              http.Response.bytes(utf8.encode(jsonEncode(body)), code);
          if (request.method != 'GET') {
            expect(path, section.write);
            final body = jsonDecode(request.body) as Json;
            expect(body['expected_status'], status);
            if (refuse) {
              refuse = false;
              return reply({
                'code': 'INVALID_STATE',
                'message': 'Chưa công bố được.',
              }, 409);
            }
            status = (body['target_status'] ?? body['status']) as String;
            moves.add(status);
            return reply(row());
          }
          if (path == '/v1/admin/overview') {
            return reply({'draft': 0, 'in_review': 0, 'open_reports': 0});
          }
          if (path == section.list) {
            return reply({
              'items': [row()],
              'next_offset': null,
            });
          }
          if (path == '/v1/admin/catalog/vocabulary/x/revisions/r1') {
            return reply({'revision': row()['latest'], ...row()});
          }
          expect(path, '${section.list}/x');
          expect(request.url.queryParameters['revision'], '1');
          return reply(row());
        });
        addTearDown(client.close);
        await tester.pumpWidget(
          MaterialApp(
            home: OnlineAdminPage(
              api: LearnerApi(
                origin: Uri.parse('https://test.invalid'),
                client: client,
                accessToken: () => 'token',
                refreshToken: (_) async => null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        if (width < 860) await tap(find.byType(DropdownMenu<String>).first);
        final entry = find.text(section.label).hitTestable();
        await tap(width < 860 ? entry.last : entry.first);
        expect(find.textContaining('Bản nháp → Chờ duyệt'), findsOneWidget);

        await tap(find.widgetWithText(OutlinedButton, 'Gửi duyệt'));
        expect(moves, ['in_review']);

        final review = find.widgetWithText(FilledButton, 'Duyệt');
        await tap(review);
        expect(
          find.textContaining(section.lesson ? '学校' : 'bèipò'),
          findsWidgets,
        );
        await tap(find.widgetWithText(OutlinedButton, 'Trả về bản nháp'));
        expect(moves, ['in_review', 'draft']);

        await tap(find.widgetWithText(OutlinedButton, 'Gửi duyệt'));
        await tap(review);
        refuse = true;
        await tap(find.widgetWithText(FilledButton, 'Công bố'));
        expect(find.text('Chưa công bố được.'), findsOneWidget);
        await tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(FilledButton),
          ),
        );
        expect(moves, ['in_review', 'draft', 'in_review', 'published']);
        expect(review, findsNothing);
        expect(find.widgetWithText(OutlinedButton, 'Gửi duyệt'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
