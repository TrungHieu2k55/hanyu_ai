import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final width in [390.0, 1366.0]) {
    testWidgets('resume 1000 records, show bad line, fix draft at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      const batch = {
        'id': 'ed08376f-4cb5-4eb3-9fe1-a819612a3fcc',
        'status': 'invalid',
        'mapping_version': 2,
        'valid_rows': 999,
        'invalid_rows': 1,
        'total_rows': 1000,
      };
      var attempts = 0;
      final mock = MockClient((request) async {
        expect(request.method, 'GET');
        if (request.url.path.endsWith('/imports')) {
          attempts++;
          if (attempts == 1) return http.Response('{}', 503);
          return http.Response(
            jsonEncode({
              'items': [batch],
            }),
            200,
          );
        }
        expect(request.url.path, '/v1/admin/imports/${batch['id']}/source');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'batch': batch,
              'columns': ['han', 'reading'],
              'mapping': {'han': 'hanzi', 'reading': 'reading_key'},
              'rows': [
                for (var i = 0; i < 1000; i++) ['词$i', i == 999 ? '' : 'ci2'],
              ],
              'errors': [
                {
                  'line_number': 1001,
                  'messages': ['Thiếu Pinyin'],
                },
              ],
            }),
          ),
          200,
        );
      });
      addTearDown(mock.close);
      final api = LearnerApi(
        origin: Uri.parse('https://example.test'),
        client: mock,
        accessToken: () => 'token',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: OnlineAdminImport(api: api)),
          ),
        ),
      );
      Future<void> tap(Finder element) async {
        await tester.ensureVisible(element);
        await tester.pumpAndSettle();
        await tester.tap(element);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Tiếp tục đợt nhập'));
      await tap(find.text('Thử lại'));
      await tap(find.textContaining('ed08376f'));
      expect(find.text('Trang 100 / 100'), findsOneWidget);
      expect(find.text('Dòng 1001'), findsOneWidget);
      expect(find.text('Thiếu Pinyin'), findsOneWidget);
      expect(find.text('Dòng 991'), findsNothing);
      expect(find.text('Lưu ánh xạ cột'), findsOneWidget);
      expect(find.text('Xác nhận tạo bản nháp'), findsNothing);
      await tap(find.text('Đầu'));
      expect(find.text('Dòng 2'), findsOneWidget);
      await tap(find.text('Cuối'));
      await tap(find.text('Sửa').last);
      await tester.enterText(find.byType(TextField).last, 'ci2');
      await tap(find.text('Lưu dòng'));
      expect(find.text('Thiếu Pinyin'), findsNothing);
      expect(find.text('Lưu ánh xạ cột'), findsNothing);
      expect(find.text('Tải tệp học liệu'), findsOneWidget);
      expect(find.textContaining('词999 · ci2'), findsOneWidget);
      expect(attempts, 2);
      expect(tester.takeException(), isNull);
    });
  }
}
