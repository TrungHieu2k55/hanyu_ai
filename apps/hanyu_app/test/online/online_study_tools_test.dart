import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/extended_learning/online/online_reminder_notifications.dart';
import 'package:doanchuyennganh2/features/extended_learning/online/online_study.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');

Json _word(String id, String hanzi) => {
  'id': id,
  'hanzi': hanzi,
  'pinyin': 'pinyin-$id',
  'vietnamese': 'nghĩa-$id',
  'status': 'active',
  'notes': [],
};

void main() {
  late List<http.Request> requests;
  late Map<String, Json> replies;
  late List<MethodCall> phone;
  late bool allowed;

  setUp(() {
    requests = [];
    phone = [];
    allowed = true;
    LearnerReminderNotifications.reset();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          phone.add(call);
          return switch (call.method) {
            'initialize' => true,
            'areNotificationsEnabled' ||
            'requestNotificationsPermission' => allowed,
            _ => null,
          };
        });
    replies = {
      '/v1/study/goals': {
        'target': 5,
        'completed': 7,
        'achieved': true,
        'achievements': [
          {'id': 'review-first', 'target': 1, 'progress': 7, 'unlocked': true},
          {'id': 'review-ten', 'target': 10, 'progress': 7, 'unlocked': false},
          {'id': 'lesson-three', 'target': 3, 'progress': 0, 'unlocked': false},
        ],
      },
      '/v1/study/lookups': {
        'items': [
          {
            'entry_id': 'hello',
            'hanzi': '你好',
            'pinyin': 'nǐ hǎo',
            'vietnamese': 'xin chào',
          },
        ],
      },
      '/v1/vocabulary/hello': {
        'id': 'hello',
        'hanzi': '你好',
        'pinyin': 'nǐ hǎo',
        'vietnamese': 'xin chào',
        'examples': [],
      },
      '/v1/study/mistakes': {
        'items': [
          {
            'source': 'lesson',
            'event_id': 'a',
            'reference': 'sentence-school',
            'happened_at': '2026-12-20T03:00:00Z',
            'title': 'Ghép câu đi học',
          },
          {
            'source': 'review',
            'event_id': 'b',
            'reference': 'w1',
            'happened_at': '2026-12-20T03:00:00Z',
            'title': '雨伞',
          },
        ],
      },
      '/v1/learning-items/w1': _word('w1', '雨伞'),
      '/v1/study/decks': {
        'items': [
          {'id': 'd', 'name': 'Đi học'},
        ],
      },
      '/v1/study/decks/d': {
        'id': 'd',
        'name': 'Đi học',
        'items': [
          {'item_id': 'w1', 'status': 'active'},
          {'item_id': 'w2', 'status': 'active'},
        ],
      },
      '/v1/study/reminder': {
        'enabled': false,
        'local_time': '19:00',
        'timezone': 'Asia/Ho_Chi_Minh',
        'weekdays': [1, 2, 3],
        'next_at': null,
      },
    };
  });

  LearnerApi api() {
    http.Response reply(Json data, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(data)), status);
    final client = MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      if (path == '/v1/learning-items') {
        return request.url.queryParameters['cursor'] == null
            ? reply({
                'items': [_word('w1', '雨伞')],
                'next_cursor': 'more',
              })
            : reply({
                'items': [_word('w2', '学校'), _word('w3', '书')],
                'next_cursor': null,
              });
      }
      if (request.method == 'PUT' && path == '/v1/study/reminder') {
        return reply({
          ...jsonDecode(request.body) as Json,
          'next_at': '2026-12-29T12:00:00+00:00',
        });
      }
      if (request.method != 'GET') return http.Response('', 204);
      final data = replies[path];
      return data == null
          ? reply({'code': 'NOT_FOUND', 'message': 'Không có $path'}, 404)
          : reply(data);
    });
    addTearDown(client.close);
    return LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'learner',
      refreshToken: (_) async => null,
    );
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String row) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.learner,
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnlineStudy(api: api(), userId: 'u', soundEnabled: false),
          ),
        ),
      ),
    );
    await tap(tester, find.text(row));
  }

  testWidgets('badges say their name and how to earn them', (tester) async {
    await open(tester, 'Thử thách và huy hiệu');
    expect(find.textContaining('Đã đạt mục tiêu hôm nay'), findsOneWidget);
    expect(find.text('Bước đầu tiên'), findsOneWidget);
    expect(find.text('Ôn từ hoặc luyện viết 10 lượt · 7/10'), findsOneWidget);
    expect(find.text('Làm đúng 3 bài học khác nhau · 0/3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a looked-up word opens again', (tester) async {
    await open(tester, 'Lịch sử tra từ');
    await tap(tester, find.text('你好 · nǐ hǎo'));
    expect(find.text('Lưu vào bộ ôn'), findsOneWidget);
  });

  testWidgets('mistakes name the lesson and word, and refresh on return', (
    tester,
  ) async {
    await open(tester, 'Sổ lỗi cá nhân');
    expect(find.text('Ghép câu đi học'), findsOneWidget);
    await tap(tester, find.text('雨伞'));
    expect(find.text('nghĩa-w1'), findsOneWidget);
    replies['/v1/study/mistakes'] = {'items': []};
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Ghép câu đi học'), findsNothing);
  });

  testWidgets('a set can be practised, and holds words past the first page', (
    tester,
  ) async {
    await open(tester, 'Bộ từ của tôi');
    await tap(tester, find.text('Đi học'));
    expect(find.text('2 từ'), findsOneWidget);
    expect(find.text('学校 · pinyin-w2'), findsOneWidget);
    expect(find.text('书 · pinyin-w3'), findsNothing);

    await tap(tester, find.text('Ôn bộ này'));
    expect(find.textContaining('nghĩa-'), findsNothing);
    await tap(tester, find.text('Lật thẻ'));
    expect(find.textContaining('nghĩa-'), findsOneWidget);
    await tap(tester, find.text('Chưa nhớ'));
    expect(find.text('Đã nhớ 0/2 từ'), findsOneWidget);
    for (var card = 0; card < 2; card++) {
      await tap(tester, find.text('Lật thẻ'));
      await tap(tester, find.text('Đã nhớ'));
    }
    expect(find.text('Đã nhớ hết 2 từ'), findsOneWidget);
    expect(requests.where((r) => r.method != 'GET'), isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, find.text('Thêm hoặc bớt từ'));
    await tap(tester, find.text('书 · pinyin-w3'));
    expect(find.text('Đã chọn 3 từ'), findsOneWidget);
    await tap(tester, find.text('雨伞 · pinyin-w1'));
    expect(
      [
        for (final r in requests)
          if (r.method != 'GET') '${r.method} ${r.url.path}',
      ],
      ['PUT /v1/study/decks/d/items/w3', 'DELETE /v1/study/decks/d/items/w1'],
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Đổi tên bộ'));
    await tester.enterText(find.byType(TextField), 'Ở trường');
    await tester.pump();
    await tap(tester, find.text('Lưu tên'));
    expect(jsonDecode(requests.lastWhere((r) => r.method == 'PUT').body), {
      'name': 'Ở trường',
    });
  });

  testWidgets('the reminder shows days only when on, and a readable date', (
    tester,
  ) async {
    await open(tester, 'Nhắc lịch học');
    expect(find.byType(FilterChip), findsNothing);
    await tap(tester, find.byType(Switch));
    expect(find.byType(FilterChip), findsNWidgets(7));
    expect(find.text('19:00'), findsOneWidget);
    await tap(tester, find.text('Lưu lịch học'));
    final at = DateTime.utc(2026, 12, 29, 12).toLocal();
    expect(find.textContaining('${at.day}/12 lúc'), findsOneWidget);
    expect(find.textContaining('T12:00'), findsNothing);
    expect(phone.where((c) => c.method == 'zonedSchedule'), hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone that refuses notifications is pointed out', (
    tester,
  ) async {
    allowed = false;
    replies['/v1/study/reminder']!['enabled'] = true;
    await open(tester, 'Nhắc lịch học');
    expect(find.textContaining('chưa cho phép thông báo'), findsOneWidget);
  });

  group('after signing in again', () {
    final plan = {
      'enabled': true,
      'local_time': '19:00',
      'timezone': 'Asia/Ho_Chi_Minh',
      'weekdays': [1, 5],
    };
    int count(String method) => phone.where((c) => c.method == method).length;

    test('the saved plan returns without asking', () async {
      await LearnerReminderNotifications.restore(() async => plan);
      expect(count('zonedSchedule'), 2);
      expect(count('requestNotificationsPermission'), 0);
    });

    test('a plan turned off elsewhere stops here too', () async {
      await LearnerReminderNotifications.restore(
        () async => {...plan, 'enabled': false},
      );
      expect(count('cancel'), 7);
      expect(count('zonedSchedule'), 0);
    });

    test('nothing is read when the phone refuses notifications', () async {
      allowed = false;
      await LearnerReminderNotifications.restore(
        () async => fail('No request is needed'),
      );
      expect(count('zonedSchedule'), 0);
    });

    test('signing out during the request wins', () async {
      await LearnerReminderNotifications.restore(() async {
        await LearnerReminderNotifications.clear();
        return plan;
      });
      expect(count('zonedSchedule'), 0);
    });
  });
}
