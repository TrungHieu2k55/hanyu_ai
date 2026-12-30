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
  testWidgets('tap the profile photo to zoom without entering edit mode', (
    tester,
  ) async {
    const url = 'https://images.example.test/avatar.png';
    const photo = NetworkImage(url);
    final frame = await tester.runAsync(
      () => createTestImage(width: 192, height: 112, cache: false),
    );
    final cache = PaintingBinding.instance.imageCache;
    cache.putIfAbsent(
      photo,
      () =>
          OneFrameImageStreamCompleter(Future.value(ImageInfo(image: frame!))),
    );
    addTearDown(() => cache.evict(photo));

    var reads = 0;
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/v1/media/avatar-a/url');
      reads++;
      return http.Response(jsonEncode({'url': url}), 200);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnlineProfile(
              api: api,
              profile: const {
                'display_name': 'Hiu',
                'avatar_media_id': 'avatar-a',
                'hsk_target': 1,
                'version': 4,
              },
              onUpdated: (_) => fail('Viewing must not update the profile'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.open_in_full_rounded), findsOneWidget);
    await tester.tap(find.byType(CircleAvatar));
    await tester.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer);
    expect(viewer, findsOneWidget);
    final fullImage = find.descendant(of: viewer, matching: find.byType(Image));
    expect(tester.widget<Image>(fullImage).fit, BoxFit.contain);
    expect(tester.getSize(fullImage).width, greaterThan(72));
    expect(find.text('Chọn ảnh từ thư viện'), findsNothing);
    expect(reads, 1);

    final center = tester.getCenter(viewer);
    final original = tester.getRect(fullImage);
    final focus = center + const Offset(40, 0);
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(focus);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(fullImage).width, original.width * 2.5);
    expect(tester.getRect(fullImage).center.dx, center.dx - 60);
    await tester.tap(find.byTooltip('Xem toàn ảnh'));
    await tester.pumpAndSettle();
    expect(tester.getRect(fullImage), original);
    await tester.tap(find.byTooltip('Phóng to ảnh'));
    await tester.pumpAndSettle();
    expect(tester.getRect(fullImage).width, original.width * 2.5);
    await tester.tap(find.byTooltip('Xem toàn ảnh'));
    await tester.pumpAndSettle();
    final first = await tester.startGesture(center - const Offset(30, 0));
    final second = await tester.startGesture(center + const Offset(30, 0));
    await tester.pump();
    for (final distance in [50.0, 80.0, 110.0]) {
      await first.moveTo(center - Offset(distance, 0));
      await second.moveTo(center + Offset(distance, 0));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(fullImage).width, greaterThan(360));

    await tester.tap(find.byTooltip('Đóng ảnh'));
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
    expect(find.text('Đổi ảnh đại diện'), findsOneWidget);
    expect(reads, 1);
  });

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

    expect(find.byTooltip('Xem ảnh đại diện'), findsNothing);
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
