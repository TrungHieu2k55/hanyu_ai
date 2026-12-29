import 'dart:convert';

import 'package:doanchuyennganh2/app/online/online_app.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/profile/online/online_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final photo in ['photo-1', null]) {
    testWidgets('home header with photo $photo', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.reset);
      var photoReads = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/v1/media/photo-1/url') photoReads++;
        final (Json body, int code) = switch (request.url.path) {
          '/v1/me' => (
            {
              'id': 'me',
              'display_name': 'Học viên',
              'hsk_target': 1,
              'daily_minutes': 15,
              'sound_enabled': false,
              'terms_required': false,
              'avatar_media_id': photo,
            },
            200,
          ),
          '/v1/reviews/queue' => ({'due_count': 0}, 200),
          '/v1/media/photo-1/url' => (
            {'url': 'https://media.example.test/photo.jpg'},
            200,
          ),
          _ => ({'code': 'UNAVAILABLE', 'message': 'Chưa tải được.'}, 503),
        };
        return http.Response.bytes(utf8.encode(jsonEncode(body)), code);
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.learner,
          home: OnlineAccount(
            api: LearnerApi(
              origin: Uri.parse('https://api.example.test'),
              client: client,
              accessToken: () => 'token',
              refreshToken: (_) async => null,
            ),
            signOut: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final header = find.byType(AppBar);
      Finder inHeader(Finder finder) =>
          find.descendant(of: header, matching: finder);
      expect(
        inHeader(find.byType(ProfileAvatar)),
        photo == null ? findsNothing : findsOneWidget,
      );
      expect(
        inHeader(find.byIcon(Icons.account_circle_outlined)),
        photo == null ? findsOneWidget : findsNothing,
      );
      expect(photoReads, photo == null ? 0 : 1);

      await tester.tap(find.text('Tiến độ'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mở trang cá nhân'), findsNothing);
      await tester.tap(find.text('Học').last);
      await tester.pumpAndSettle();
      expect(photoReads, photo == null ? 0 : 1, reason: 'Loaded only once');

      await tester.tap(find.byTooltip('Mở trang cá nhân'));
      await tester.pumpAndSettle();
      expect(find.text('Học viên'), findsWidgets);
    });
  }
}
