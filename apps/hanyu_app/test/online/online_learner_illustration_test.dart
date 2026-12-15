import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/shared/online/learning_illustration.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'Renewal and zoom keep the exam choice and accessible description',
    (tester) async {
      final semantics = tester.ensureSemantics();

      var signedLinks = 0;
      const alt = 'Bên trái có ba quyển sách, bên phải có hai quyển.';
      final client = MockClient((request) async {
        expect(request.url.path, '/v1/learning-images/exam-image');
        signedLinks++;
        if (signedLinks == 1) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'code': 'MEDIA_EXPIRED',
                'message': 'Đường dẫn ảnh đã hết hạn.',
              }),
            ),
            410,
          );
        }
        if (signedLinks == 2) {
          throw http.ClientException('Offline', request.url);
        }
        return http.Response(
          jsonEncode({'url': 'https://images.example.test/qa-image.webp'}),
          200,
        );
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
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => Column(
                children: [
                  LearningIllustration(
                    api: api,
                    image: const {'media_id': 'exam-image', 'alt': alt},
                    zoom: true,
                  ),
                  const Chip(label: Text('Câu 11 · Đã chọn B')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đường dẫn ảnh đã hết hạn.'), findsOneWidget);
      expect(find.bySemanticsLabel(alt), findsOneWidget);
      await tester.tap(find.text('Tải lại ảnh'));
      await tester.pumpAndSettle();
      expect(signedLinks, 2);
      expect(find.text('Tải lại ảnh'), findsOneWidget);
      expect(find.text('Câu 11 · Đã chọn B'), findsOneWidget);
      await tester.tap(find.text('Tải lại ảnh'));
      await tester.pumpAndSettle();
      expect(signedLinks, inInclusiveRange(3, 4));
      await tester.tap(find.text('Phóng to ảnh'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.text('Đóng ảnh'));
      await tester.pumpAndSettle();
      expect(find.text('Câu 11 · Đã chọn B'), findsOneWidget);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );
}
