import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/app/online/online_app.dart';
import 'package:doanchuyennganh2/shared/online/online_navigation.dart';
import 'package:doanchuyennganh2/features/writing/online/online_writing.dart';
import 'package:doanchuyennganh2/shared/handwriting_ink.dart';
import 'package:doanchuyennganh2/shared/widgets/handwriting_pad.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as image;

http.Response reply(Json body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

LearnerApi clientFor(http.Client client) => LearnerApi(
  origin: Uri.parse('https://api.example.test'),
  client: client,
  accessToken: () => 'test-jwt',
  refreshToken: (_) async => 'updated-jwt',
);

void main() {
  test('multipart upload uses the same key, bytes and file media type after refresh', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.path, '/v1/ocr/jobs');
      expect(request.headers['idempotency-key'], 'same-key');
      expect(
        request.headers['authorization'],
        calls == 1 ? 'Bearer test-jwt' : 'Bearer updated-jwt',
      );
      expect(
        request.headers['content-type'],
        startsWith('multipart/form-data; boundary='),
      );
      final wire = utf8
          .decode(request.bodyBytes, allowMalformed: true)
          .toLowerCase();
      expect(wire, contains('content-type: image/png'));
      expect(wire, contains('name="image"; filename="test.png"'));
      expect(wire, contains('png-wire-check'));
      return calls == 1
          ? reply({'code': 'UNAUTHORIZED', 'message': 'Hết phiên'}, 401)
          : reply({'job_id': 'job'}, 202);
    });
    final result = await clientFor(client).upload(
      '/v1/ocr/jobs',
      'same-key',
      field: 'image',
      bytes: utf8.encode('PNG-wire-check'),
      mime: 'image/png',
      filename: 'test.png',
    );
    expect(result['job_id'], 'job');
    expect(calls, 2);
    client.close();
  });

  test('204 write does not require a JSON response', () async {
    final client = MockClient((request) async {
      expect(request.method, 'DELETE');
      expect(request.url.queryParameters['expected_version'], '3');
      return http.Response('', 204);
    });
    expect(
      await clientFor(client).change(
        'DELETE',
        '/v1/ocr/scans/scan',
        'key',
        query: {'expected_version': '3'},
      ),
      isEmpty,
    );
    client.close();
  });

  testWidgets('job polling resolves a queued task without resubmitting it', (
    tester,
  ) async {
    var calls = 0;
    Json? resolved;
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/v1/jobs/job');
      return reply({
        'job_id': 'job',
        'status': ++calls == 1 ? 'queued' : 'completed',
        'target': {'scan_id': 'scan'},
      });
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OnlineJob(
            api: clientFor(client),
            id: 'job',
            onDone: (job) => resolved = job,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tác vụ đang chờ…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect((resolved?['target'] as Json)['scan_id'], 'scan');
    expect(calls, 2);
  });

  testWidgets(
    'online practice exposes writing, OCR, conversation, exams and study',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final loaded = <String>{};
      final client = MockClient(
        (request) async => switch (request.url.path) {
          '/v1/me' => reply({
            'id': 'user',
            'display_name': 'Học viên',
            'hsk_target': 1,
            'daily_minutes': 15,
            'sound_enabled': false,
            'role': 'learner',
            'terms_required': false,
          }),
          '/v1/vocabulary' => reply({'items': [], 'next_cursor': null}),
          '/v1/tests' || '/v1/roleplay/scenarios' =>
            loaded.add(request.url.path)
                ? reply({
                    'code': 'TEMPORARY',
                    'message': 'Mạng tạm gián đoạn.',
                  }, 503)
                : reply({'items': []}),
          '/v1/study/lessons' => reply({
            'items': [
              {
                'id': 'tone',
                'title': 'Luyện thanh điệu',
                'hsk_level': 1,
                'kind': 'pinyin',
              },
              {
                'id': 'parts',
                'title': 'Nhận diện bộ thủ',
                'hsk_level': 2,
                'kind': 'radical',
              },
            ],
          }),
          _ => reply({
            'code': 'NOT_FOUND',
            'message': 'Không tìm thấy tài nguyên',
          }, 404),
        },
      );
      addTearDown(client.close);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: OnlineAccount(
              api: clientFor(client),
              signOut: () async {},
              userId: 'user',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Luyện tập').last);
      await tester.pumpAndSettle();
      for (final text in [
        'Viết chữ',
        'Chụp chữ trên giấy',
        'Hội thoại',
        'Thi thử',
        'Bài học và công cụ',
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      expect(
        find.text('Luyện tập'),
        findsNWidgets(2),
      ); // App bar and tab label.
      for (final (label, destination) in [
        ('Viết chữ', 'Luyện theo thứ tự nét'),
        ('Chụp chữ trên giấy', 'Chọn ảnh'),
        ('Hội thoại', 'Chưa có tình huống AI'),
        ('Thi thử', 'Chưa có đề thi'),
        ('Bài học và công cụ', 'Danh mục bài học'),
      ]) {
        final tile = find.widgetWithText(ListTile, label);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        if (label == 'Hội thoại' || label == 'Thi thử') {
          expect(find.text('Mạng tạm gián đoạn.'), findsOneWidget);
          expect(find.text(destination), findsNothing);
          if (label == 'Hội thoại') {
            expect(find.text('Hỏi đường'), findsOneWidget);
          }
          await tester.tap(find.text('Thử lại'));
          await tester.pumpAndSettle();
          expect(find.text(destination), findsOneWidget);
          final fallback = find.widgetWithText(FilledButton, 'Xem bài tập HSK');
          await tester.ensureVisible(fallback);
          await tester.tap(fallback);
          await tester.pumpAndSettle();
          expect(find.text('Bài tập HSK'), findsOneWidget);
          expect(find.text('Cấp HSK'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.text(destination), findsOneWidget);
          if (label == 'Hội thoại') {
            final sample = find.widgetWithText(ListTile, 'Hỏi đường');
            await tester.ensureVisible(sample);
            await tester.tap(sample);
            await tester.pumpAndSettle();
            expect(find.text('Luyện nói theo mẫu'), findsOneWidget);
            final reveal = find.text('Xem lời thoại mẫu');
            await tester.ensureVisible(reveal);
            await tester.tap(reveal);
            await tester.pumpAndSettle();
            expect(find.text('请问，车站在哪里？'), findsOneWidget);
            await tester.pageBack();
            await tester.pumpAndSettle();
          }
        } else {
          expect(find.text(destination), findsOneWidget);
          if (label == 'Bài học và công cụ') {
            expect(find.text('Ôn lại và tra cứu'), findsOneWidget);
            expect(find.text('Duy trì việc học'), findsOneWidget);
            expect(
              find.widgetWithText(ListTile, 'Sổ lỗi cá nhân'),
              findsOneWidget,
            );
            expect(
              find.widgetWithText(ListTile, 'Gói bài học offline'),
              findsOneWidget,
            );
            final catalog = find.widgetWithText(FilledButton, 'Xem bài học');
            await tester.ensureVisible(catalog);
            await tester.tap(catalog);
            await tester.pumpAndSettle();
            expect(find.text('Cấp HSK'), findsOneWidget);
            await tester.enterText(find.byType(TextField), 'bo thu');
            await tester.pumpAndSettle();
            expect(find.text('Nhận diện bộ thủ'), findsOneWidget);
            expect(find.text('Luyện thanh điệu'), findsNothing);
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pumpAndSettle();
            await tester.pageBack();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        }
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('writing uploads drawn ink and confirms a ranked prediction', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final upload = Completer<http.Request>();
    final confirm = Completer<http.Request>();
    const candidates = [
      {'character_id': 'first', 'hanzi': '你', 'rank': 1, 'confidence': .62},
      {'character_id': 'second', 'hanzi': '们', 'rank': 2, 'confidence': .21},
      {'character_id': 'third', 'hanzi': '他', 'rank': 3, 'confidence': .09},
    ];
    final prediction = {
      'id': 'prediction',
      'model_version': 'casia-pahcc-dev-1',
      'uncertainty': 'not_calibrated',
      'candidates': candidates,
      'confirmed_character_id': null,
    };
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/v1/handwriting/predict':
          upload.complete(request);
          return reply(prediction);
        case '/v1/handwriting/predictions/prediction/confirm':
          confirm.complete(request);
          return reply({...prediction, 'confirmed_character_id': 'second'});
        default:
          throw StateError('Unexpected request to ${request.url.path}');
      }
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnlineWriting(api: clientFor(client)),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Viết tay để tra chữ'));
    await tester.pumpAndSettle();

    final canvas = find.descendant(
      of: find.byType(HandwritingPad),
      matching: find.byType(RawGestureDetector),
    );
    final pad = tester.getRect(canvas);
    await tester.dragFrom(
      pad.topLeft + Offset(pad.width * .25, pad.height * .25),
      Offset(pad.width * .5, pad.height * .5),
    );
    await tester.pumpAndSettle();
    final recognize = find.widgetWithText(FilledButton, 'Nhận diện chữ');
    await tester.ensureVisible(recognize);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(recognize).onPressed, isNotNull);
    await tester.tap(recognize);
    // PNG encoding runs on the engine while Flutter test timers use fake time.
    for (var frame = 0; frame < 250 && !upload.isCompleted; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(
      upload.isCompleted,
      isTrue,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((widget) => widget.data)
          .join(' | '),
    );
    await tester.pumpAndSettle();

    final uploaded = await upload.future;
    expect(uploaded.method, 'POST');
    expect(uploaded.headers['authorization'], 'Bearer test-jwt');
    expect(uploaded.headers['idempotency-key'], isNotEmpty);
    final contentType = uploaded.headers['content-type']!;
    expect(contentType, startsWith('multipart/form-data; boundary='));
    final body = latin1.decode(uploaded.bodyBytes);
    expect(body, contains('name="image"; filename="handwriting.png"'));
    expect(body.toLowerCase(), contains('content-type: image/png'));
    final pngStart = body.indexOf('\x89PNG\r\n\x1a\n');
    expect(pngStart, greaterThanOrEqualTo(0));
    final boundary = contentType.split('boundary=').last;
    final pngEnd = body.indexOf('\r\n--$boundary', pngStart);
    final bitmap = image.decodePng(
      uploaded.bodyBytes.sublist(pngStart, pngEnd),
    )!;
    expect(bitmap.width, 256);
    expect(bitmap.height, 256);
    expect(bitmap.getPixel(128, 128).r, lessThan(40));

    expect(find.text('Chữ gợi ý'), findsOneWidget);
    expect(find.text('Model casia-pahcc-dev-1'), findsNothing);
    expect(
      find.text('Gợi ý chưa chắc chắn. Kiểm tra chữ trước khi chọn.'),
      findsOneWidget,
    );
    final options = ['你', '们', '他'].map(find.text).toList();
    for (final option in options) {
      expect(option, findsOneWidget);
    }
    final centers = options.map(tester.getCenter).toList();
    expect(centers.map((point) => point.dy).toSet(), hasLength(1));
    final ranks = centers.map((point) => point.dx).toList();
    expect(ranks, orderedEquals([...ranks]..sort()));

    final confirmButton = find.widgetWithText(FilledButton, 'Xác nhận chữ');
    expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull);
    await tester.ensureVisible(options[1]);
    await tester.tap(options[1]);
    await tester.pumpAndSettle();
    expect(confirm.isCompleted, isFalse);
    await tester.ensureVisible(confirmButton);
    await tester.tap(confirmButton);
    await tester.pumpAndSettle();
    expect(confirm.isCompleted, isTrue);
    final confirmed = await confirm.future;
    expect(confirmed.method, 'POST');
    expect(confirmed.headers['authorization'], 'Bearer test-jwt');
    expect(confirmed.headers['idempotency-key'], isNotEmpty);
    expect(
      confirmed.headers['idempotency-key'],
      isNot(uploaded.headers['idempotency-key']),
    );
    expect(jsonDecode(confirmed.body), {'character_id': 'second'});
    expect(find.text('Đã xác nhận chữ.'), findsOneWidget);
    expect(options[1], findsOneWidget);
    expect(confirmButton, findsNothing);
  });

  testWidgets('writing menu links to the existing photo recognition flow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = MockClient((request) async {
      throw StateError('Unexpected request to ${request.url.path}');
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnlineWriting(api: clientFor(client)),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Chụp chữ trên giấy'));
    await tester.pumpAndSettle();
    expect(find.text('Chụp ảnh'), findsOneWidget);
    expect(find.text('Chọn ảnh'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recognition image contains only ink and white background', (
    tester,
  ) async {
    final bytes = await tester.runAsync(
      () => encodeInk([
        [const Offset(.15, .15), const Offset(.8, .8)],
      ]),
    );
    final bitmap = image.decodePng(Uint8List.fromList(bytes!))!;
    expect(bitmap.width, 256);
    expect(bitmap.getPixel(128, 128).r, 0);
    expect(bitmap.getPixel(10, 230).r, 255);
  });
}
