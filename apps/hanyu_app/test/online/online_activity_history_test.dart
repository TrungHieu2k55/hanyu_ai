import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/progress/online/online_activity_history.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('history groups pages by Vietnamese study day', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = MockClient((request) async {
      final more = request.url.queryParameters['cursor'] == 'page-2';
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'items': [
              if (!more)
                {
                  'kind': 'roleplay',
                  'local_day': '2026-12-13',
                  'occurred_at': '2026-12-12T21:30:00Z',
                }
              else ...[
                {
                  'kind': 'prediction',
                  'local_day': '2026-12-13',
                  'occurred_at': '2026-12-12T19:00:00Z',
                },
                {
                  'kind': 'test',
                  'local_day': '2026-12-11',
                  'occurred_at': '2026-12-11T02:00:00Z',
                },
              ],
            ],
            'next_cursor': more ? null : 'page-2',
          }),
        ),
        200,
      );
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () => 'test',
      refreshToken: (_) async => null,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: OnlineActivityHistory(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('13/12/2026'), findsOneWidget);
    expect(find.text('04:30'), findsOneWidget);
    await tester.tap(find.text('Xem thêm hoạt động'));
    await tester.pumpAndSettle();
    expect(find.text('13/12/2026'), findsOneWidget);
    expect(find.text('11/12/2026'), findsOneWidget);
    expect(find.text('Nhận diện chữ viết'), findsOneWidget);
    expect(find.text('Xem thêm hoạt động'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
