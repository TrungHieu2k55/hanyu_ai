import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/profile/online/online_profile.dart';
import 'package:doanchuyennganh2/core/media/practice_media.dart';
import 'package:doanchuyennganh2/features/practice/domain/local_practice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Gallery implements PracticeImagePicker {
  LocalMediaInput? next;

  @override
  Future<LocalMediaInput?> pick({required bool camera}) async {
    expect(camera, isFalse);
    return next;
  }
}

void main() {
  testWidgets('avatar preview, version conflict, and confirmed save', (
    tester,
  ) async {
    final gallery = _Gallery();
    final uploads = <String>[];
    final keys = <String?>[];
    const before = {
      'display_name': 'Nguyễn Minh Anh Phương',
      'hsk_target': 1,
      'daily_minutes': 15,
      'version': 4,
      'avatar_media_id': null,
    };
    final after = {...before, 'version': 6, 'avatar_media_id': 'new-avatar'};
    Json? saved;

    http.Response json(Json payload, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(payload)), status);

    var mediaRead = false;
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/v1/me':
          return json({...before, 'version': 5});
        case '/v1/me/avatar':
          uploads.add(latin1.decode(request.bodyBytes));
          keys.add(request.headers['idempotency-key']);
          if (uploads.length == 1) {
            return json({
              'code': 'STALE_VERSION',
              'message': 'Hồ sơ đã thay đổi.',
            }, 409);
          }
          return json(after);
        case '/v1/media/new-avatar/url':
          mediaRead = true;
          return json({});
        default:
          fail('Unexpected request ${request.url.path}');
      }
    });
    addTearDown(client.close);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture-token',
      refreshToken: (_) async => null,
    );

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) => SingleChildScrollView(
              child: OnlineProfile(
                api: api,
                avatarPicker: gallery,
                profile: saved ?? before,
                onUpdated: (value) => update(() => saved = value),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> tap(String label) async {
      final text = find.text(label);
      await tester.ensureVisible(text);
      await tester.tap(text);
      await tester.pumpAndSettle();
    }

    await tap('Đổi ảnh đại diện');
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Lưu ảnh'))
          .onPressed,
      isNull,
    );
    await tap('Chọn ảnh từ thư viện');
    expect(find.text('Ảnh hiện tại'), findsOneWidget);
    expect(uploads, isEmpty);

    gallery.next = LocalMediaInput(
      id: 'one',
      mime: 'image/png',
      bytes: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgyK8EAAFbAOlf9g26AAAAAElFTkSuQmCC',
      ),
    );
    await tap('Chọn ảnh từ thư viện');
    expect(find.text('Ảnh đã chọn'), findsOneWidget);
    expect(uploads, isEmpty);

    await tap('Lưu ảnh');
    expect(find.textContaining('Hồ sơ vừa thay đổi'), findsOneWidget);
    expect(saved, isNull);
    expect(uploads.single, contains('name="expected_version"\r\n\r\n4'));
    await tap('Lưu ảnh');
    expect(saved?['avatar_media_id'], 'new-avatar');
    expect(uploads.last, contains('name="expected_version"\r\n\r\n5'));
    expect(keys.first, isNotNull);
    expect(keys.last, isNot(keys.first));
    expect(mediaRead, isTrue);
    expect(find.text('Đã cập nhật ảnh đại diện.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
