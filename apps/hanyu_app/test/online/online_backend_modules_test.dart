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
  test(
    'quick tab reads are isolated, bypassed on refresh and cleared on writes',
    () async {
      var token = 'a';
      var hits = 0;
      final client = MockClient((request) async {
        if (request.method != 'GET') return reply({});
        return reply({
          'round': ++hits,
          'items': [
            {'id': 'example'},
          ],
        });
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => token,
        refreshToken: (_) async => null,
      );
      Future<int> read(String path) async =>
          (await api.get(path, reuseTab: true))['round'] as int;
      const queue = '/v1/reviews/queue', dash = '/v1/dashboard';
      final first = await api.get(queue, reuseTab: true);
      ((first['items'] as List).first as Map).clear();
      final second = await api.get(queue, reuseTab: true);
      expect((second['items'] as List).single, {'id': 'example'});
      expect(hits, 1);
      expect(await read(dash), 2);
      expect(await read(dash), 2);
      expect((await api.get(dash))['round'], 3);
      expect(await read(dash), 4);
      await api.write('/v1/learning-items', 'demo', {});
      expect(await read(queue), 5);
      expect(await read(dash), 6);
      token = 'b';
      expect(await read(queue), 7);
      expect(await read('/v1/me'), 8);
      expect(await read('/v1/me'), 9);
    },
  );

  test(
    'a read finishing after a write cannot repopulate the tab cache',
    () async {
      final pending = Completer<http.Response>();
      var count = 0;
      final client = MockClient((request) async {
        if (request.method != 'GET') return reply({});
        if (++count == 1) return pending.future;
        return reply({'due_count': 2});
      });
      addTearDown(client.close);
      final api = clientFor(client);
      final old = api.get('/v1/reviews/queue', reuseTab: true);
      await api.write('/v1/learning-items', 'demo', {});
      pending.complete(reply({'due_count': 0}));
      await old;
      expect(
        (await api.get('/v1/reviews/queue', reuseTab: true))['due_count'],
        2,
      );
      expect(count, 2);
    },
  );

  test(
    'overlapping GETs share one request and isolate response bodies',
    () async {
      var calls = 0;
      final pending = Completer<http.Response>();
      final client = MockClient((_) async {
        calls++;
        return pending.future;
      });
      final api = clientFor(client);
      final first = api.get('/v1/words', query: {'q': 'a', 'limit': '2'});
      final second = api.get('/v1/words', query: {'limit': '2', 'q': 'a'});
      pending.complete(
        reply({
          'items': [
            {'word': '你好'},
          ],
        }),
      );
      final results = await Future.wait([first, second]);
      expect(calls, 1);
      (results[0]['items'] as List).clear();
      expect(results[1]['items'], isNotEmpty);
      await api.get('/v1/words', query: {'q': 'a', 'limit': '2'});
      expect(calls, 2);
      client.close();
    },
  );

  test('mutations and token changes isolate outstanding GETs', () async {
    var token = 'one';
    final reads = <Completer<http.Response>>[];
    final client = MockClient((request) async {
      if (request.method != 'GET') return reply({});
      final pending = Completer<http.Response>();
      reads.add(pending);
      return pending.future;
    });
    final api = LearnerApi(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () => token,
      refreshToken: (_) async => null,
    );
    final first = api.get('/v1/me');
    await api.write('/v1/profile', 'key', {});
    final second = api.get('/v1/me');
    token = 'two';
    final third = api.get('/v1/me');
    await Future<void>.delayed(Duration.zero);
    expect(reads.length, 3);
    reads[0].complete(reply({'name': 'old'}));
    reads[1].complete(reply({'name': 'new'}));
    reads[2].complete(reply({'name': 'other'}));
    expect((await first)['name'], 'old');
    expect((await second)['name'], 'new');
    expect((await third)['name'], 'other');
    client.close();
  });

  test('failed overlapping GETs are removed so retry works', () async {
    var calls = 0;
    final client = MockClient(
      (_) async => ++calls == 1
          ? reply({'code': 'UNAVAILABLE'}, 503)
          : reply({'ok': true}),
    );
    final api = clientFor(client);
    await Future.wait([
      expectLater(api.get('/v1/me'), throwsA(isA<LearnerApiError>())),
      expectLater(api.get('/v1/me'), throwsA(isA<LearnerApiError>())),
    ]);
    expect(calls, 1);
    expect((await api.get('/v1/me'))['ok'], true);
    expect(calls, 2);
    client.close();
  });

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
    var saved = false;
    const candidates = [
      {
        'character_id': 'first',
        'hanzi': '你',
        'rank': 1,
        'confidence': .62,
        'pinyin': 'nǐ',
        'vietnamese': 'bạn',
      },
      {'character_id': 'second', 'hanzi': '们', 'rank': 2, 'confidence': .21},
      {'character_id': 'third', 'hanzi': '他', 'rank': 3, 'confidence': .09},
      {
        'character_id': 'fourth',
        'hanzi': '地',
        'rank': 4,
        'confidence': .02,
        'pinyin': 'dì',
        'vietnamese': 'đất; mặt đất',
        'meaning_source': 'cvdict',
      },
    ];
    final prediction = {
      'id': 'prediction',
      'model_version': 'casia-pahcc-dev-1',
      'uncertainty': 'normal',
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
          return reply({...prediction, 'confirmed_character_id': 'fourth'});
        case '/v1/vocabulary':
          expect(request.url.queryParameters['q'], '地');
          return reply({
            'items': [
              for (final (id, hanzi, meaning) in [
                ('ground', '地', 'đất'),
                ('place', '地方', 'nơi chốn'),
                ('other', '你', 'bạn'),
              ])
                {
                  'entry_id': id,
                  'hanzi': hanzi,
                  'pinyin': 'dì',
                  'vietnamese': meaning,
                  'learning_item_id': id == 'ground' && saved ? 'item' : null,
                },
            ],
            'next_cursor': null,
          });
        case '/v1/learning-items':
          expect(jsonDecode(request.body), {
            'source': {'kind': 'canonical', 'entry_id': 'ground'},
          });
          saved = true;
          return reply({'id': 'item'}, 201);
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
    // Nothing is sent until the learner stops writing for a moment.
    await tester.pump(const Duration(milliseconds: 500));
    expect(upload.isCompleted, isFalse);
    await tester.pump(const Duration(milliseconds: 500));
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
    expect(find.text('Chạm vào chữ giống chữ bạn vừa viết.'), findsOneWidget);
    expect(find.text('bạn'), findsOneWidget);
    expect(find.text('hậu tố chỉ số nhiều'), findsOneWidget);
    expect(find.text('Nghĩa mẫu'), findsNWidgets(2));
    expect(find.textContaining('từ điển CVDICT'), findsOneWidget);
    final options = ['你', '们', '他'].map(find.text).toList();
    for (final option in options) {
      expect(option, findsOneWidget);
    }
    final centers = options.map(tester.getCenter).toList();
    expect(centers.map((point) => point.dy).toSet(), hasLength(1));
    final ranks = centers.map((point) => point.dx).toList();
    expect(ranks, orderedEquals([...ranks]..sort()));

    Future<void> tapText(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tapText('Không có chữ nào đúng');
    expect(find.text('Tìm bằng pinyin hoặc nghĩa'), findsOneWidget);
    expect(confirm.isCompleted, isFalse);
    await tapText('Xem lại gợi ý');
    await tapText('地');
    expect(confirm.isCompleted, isTrue);
    final confirmed = await confirm.future;
    expect(confirmed.method, 'POST');
    expect(confirmed.headers['authorization'], 'Bearer test-jwt');
    expect(confirmed.headers['idempotency-key'], isNotEmpty);
    expect(
      confirmed.headers['idempotency-key'],
      isNot(uploaded.headers['idempotency-key']),
    );
    expect(jsonDecode(confirmed.body), {'character_id': 'fourth'});
    expect(find.byTooltip('Nghe phát âm 地'), findsOneWidget);
    expect(find.text('地方 · dì'), findsOneWidget);
    expect(find.text('你 · dì'), findsNothing);
    // The packaged stroke guides are read from disk in real time.
    final practise = find.text('Luyện viết chữ này');
    for (var i = 0; i < 100 && practise.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(practise, findsOneWidget);
    expect(find.text('6 nét'), findsOneWidget);
    await tapText('Lưu 地 vào bộ ôn');
    expect(saved, isTrue);
    expect(find.text('đất\nĐã lưu vào bộ ôn'), findsOneWidget);
    expect(find.text('Lưu 地 vào bộ ôn'), findsNothing);
    await tapText('Chọn chữ khác');
    expect(find.text('Chữ gợi ý'), findsOneWidget);
  });

  testWidgets(
    'a hand-drawn star shows a local warning without a prediction request',
    (tester) async {
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        return reply({}, 500);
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
      await tester.tap(find.text('Viết tay để tra chữ'));
      await tester.pumpAndSettle();
      final canvas = find.descendant(
        of: find.byType(HandwritingPad),
        matching: find.byType(RawGestureDetector),
      );
      final pad = tester.getRect(canvas);
      Offset point(double x, double y) =>
          pad.topLeft + Offset(pad.width * x, pad.height * y);
      final gesture = await tester.startGesture(point(.5, .14));
      for (final xy in [
        (.73, .83),
        (.16, .39),
        (.84, .39),
        (.27, .83),
        (.5, .14),
      ]) {
        await gesture.moveTo(point(xy.$1, xy.$2));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(requests, 0);
      expect(find.text('Chữ gợi ý'), findsNothing);
      expect(find.text('Hình này giống ngôi sao'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(requests, 0);
      await tester.ensureVisible(find.text('Xóa và viết lại'));
      await tester.tap(find.text('Xóa và viết lại'));
      await tester.pumpAndSettle();
      expect(find.text('Hình này giống ngôi sao'), findsNothing);
      expect(
        find.text('Viết xong nhấc tay, app sẽ tự nhận diện.'),
        findsOneWidget,
      );
    },
  );
  testWidgets('rejected doodle keeps canvas and offers recognition retry', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const message =
        'Nét vẽ giống hình tròn hoặc ngôi sao. Hãy viết một chữ Hán rồi thử lại.';
    var requests = 0;
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/handwriting/predict');
      requests++;
      return reply({
        'code': 'INVALID_CANVAS',
        'message': message,
        'retryable': false,
      }, 422);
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
    await tester.tap(find.text('Viết tay để tra chữ'));
    await tester.pumpAndSettle();
    final canvas = find.descendant(
      of: find.byType(HandwritingPad),
      matching: find.byType(RawGestureDetector),
    );
    final pad = tester.getRect(canvas);
    Offset point(double x, double y) =>
        pad.topLeft + Offset(pad.width * x, pad.height * y);
    final gesture = await tester.startGesture(point(.5, .14));

    for (final xy in [
      (.72, .19),
      (.81, .44),
      (.66, .71),
      (.48, .8),
      (.26, .65),
      (.18, .37),
      (.5, .14),
    ]) {
      await gesture.moveTo(point(xy.$1, xy.$2));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    for (var frame = 0; frame < 250 && requests == 0; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text(message), findsOneWidget);
    expect(find.text('Chữ gợi ý'), findsNothing);
    expect(find.byType(HandwritingPad), findsOneWidget);
    final retry = find.widgetWithText(FilledButton, 'Nhận diện lại');
    expect(tester.widget<FilledButton>(retry).onPressed, isNotNull);
    await tester.ensureVisible(find.text('Xóa bảng'));
    await tester.tap(find.text('Xóa bảng'));
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing);
    expect(retry, findsNothing);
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
