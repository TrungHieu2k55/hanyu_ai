import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin_packages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'resume package and edit typed scenario fields before validation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 900);
      addTearDown(tester.view.reset);
      final payload = {
        'package_key': 'cafe-demo',
        'version': '1',
        'items': [
          {
            'external_id': 'cafe',
            'kind': 'scenario',
            'content': {
              'title': 'Quán cà phê',
              'scenario_id': 'cafe',
              'content': {
                'learner_role': 'Khách',
                'ai_role': 'Nhân viên',
                'goal': 'Gọi trà',
                'system_prompt': 'Chào khách.',
                'source': 'Demo',
                'license': 'Tự biên soạn',
                'hsk_level': 2,
              },
            },
          },
        ],
      };
      Json? validated;
      final summary = {
        'id': 'package-id',
        'package_key': 'cafe-demo',
        'version': '1',
        'status': 'invalid',
        'hash': 'old',
        'items': [],
      };
      final client = MockClient((request) async {
        final path = request.url.path;
        Json response;
        if (request.method == 'GET' && path == '/v1/admin/content-packages') {
          response = {
            'items': [summary],
          };
        } else if (request.method == 'GET' && path.endsWith('/package-id')) {
          response = {...summary, 'payload': payload};
        } else if (request.method == 'POST' &&
            path == '/v1/admin/content-packages') {
          validated = jsonDecode(request.body) as Json;
          response = {...summary, 'status': 'validated', 'hash': 'new'};
        } else {
          throw StateError('Unexpected request');
        }
        return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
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
            body: SingleChildScrollView(child: OnlineAdminPackages(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('cafe-demo · v1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Chỉnh nội dung'));
      await tester.pumpAndSettle();
      final goal = find.widgetWithText(TextFormField, 'Mục tiêu');
      await tester.ensureVisible(goal);
      await tester.enterText(goal, 'Gọi cà phê nóng');
      await tester.tap(find.text('Lưu chỉnh sửa'));
      await tester.pumpAndSettle();
      final validate = find.text('Kiểm tra gói');
      await tester.ensureVisible(validate);
      await tester.tap(validate);
      await tester.pumpAndSettle();
      final row = (validated!['items'] as List).single as Json;
      final scenario = ((row['content'] as Json)['content'] as Json);
      expect(scenario['goal'], 'Gọi cà phê nóng');
      expect(scenario['hsk_level'], 2);
      expect(find.text('Sẵn sàng nhập bản nháp'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
