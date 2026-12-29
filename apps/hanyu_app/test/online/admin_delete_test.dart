import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/admin_list.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin_path_lessons.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin_study_lessons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final (kind, build) in [
    ('lessons', (LearnerApi api) => OnlineAdminPathLessons(api: api)),
    ('study-lessons', (LearnerApi api) => OnlineAdminStudyLessons(api: api)),
  ]) {
    for (final width in [360.0, 1100.0]) {
      testWidgets('trash button deletes $kind at $width', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.reset);
        var gone = false, refuse = true;
        final deletes = <String>[];
        final statuses = <String?>[];
        final client = MockClient((request) async {
          var code = 200;
          Json reply;
          if (request.method == 'DELETE') {
            deletes.add(request.url.path);
            if (refuse) {
              code = 409;
              reply = {
                'code': 'RESOURCE_IN_USE',
                'message': 'Mục này đang được dùng.',
              };
            } else {
              gone = true;
              reply = {'result': 'deleted'};
            }
          } else {
            statuses.add(request.url.queryParameters['status']);
            reply = {
              'items': [
                if (!gone)
                  {
                    'id': 'lesson-1',
                    'title': 'Bài chào hỏi có tên khá dài để thử xuống dòng',
                    'kind': 'reading',
                    'hsk_level': 1,
                    'position': 1,
                    'word_count': 12,
                    'revision': 1,
                    'status': 'draft',
                  },
              ],
              'next_offset': null,
            };
          }
          return http.Response.bytes(utf8.encode(jsonEncode(reply)), code);
        });
        addTearDown(client.close);
        final api = LearnerApi(
          origin: Uri.parse('https://test.invalid'),
          client: client,
          accessToken: () => 'token',
          refreshToken: (_) async => null,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AdminTheme(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: build(api),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.delete_outline_rounded).last);
        await tester.pumpAndSettle();
        final confirm = find.widgetWithText(FilledButton, 'Xóa');
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(find.textContaining('đang được dùng'), findsOneWidget);

        refuse = false;
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(FilledButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(deletes, List.filled(2, '/v1/admin/catalog/$kind/lesson-1'));
        expect(find.textContaining('Đã xóa hẳn'), findsOneWidget);
        expect(find.byTooltip('Xóa Bài chào hỏi'), findsNothing);
        if (kind == 'lessons') {
          await tester.tap(find.widgetWithText(FilterChip, 'Đã xóa'));
          await tester.pumpAndSettle();
          expect(statuses.last, 'archived');
          expect(
            find.textContaining('Không có bài nào đã xóa'),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
