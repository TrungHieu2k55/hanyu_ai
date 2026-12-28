import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:doanchuyennganh2/app/online/online_app.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/home/online/today_card.dart';
import 'package:doanchuyennganh2/features/home/presentation/today_checklist.dart';
import 'package:doanchuyennganh2/features/home/presentation/today_lesson_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const capture = bool.fromEnvironment('CAPTURE_ONLINE_HOME');

const quiz = {
  'kind': 'quiz',
  'entry_id': 'meeting',
  'hanzi': '会议',
  'pinyin': 'huìyì',
  'vietnamese': 'cuộc họp',
  'options': ['lịch làm việc', 'cuộc họp', 'đồng nghiệp', 'hợp đồng'],
  'correct': 1,
  'saved': false,
};
const hardWord = {
  'kind': 'hard_word',
  'item_id': 'item',
  'entry_id': null,
  'hanzi': '朋友',
  'pinyin': 'péngyou',
  'vietnamese': 'bạn bè',
  'misses': 4,
};
const word = {
  'kind': 'word',
  'entry_id': 'schedule',
  'hanzi': '安排',
  'pinyin': 'ānpái',
  'vietnamese': 'sắp xếp',
  'saved': false,
  'hsk_level': 5,
  'example': {'hanzi': '我来安排。', 'vietnamese': 'Để tôi sắp xếp.'},
};

/// A small stand-in for the server that keeps the learner's day.
class Day {
  Day({this.card, this.due = 0, this.reviewed = 0, this.streak = 0});
  Json? card;
  int due, reviewed, streak;
  int saved = 3, target = 10;
  bool lessonDone = false, supported = true;
  final writes = <(String, Json)>[];

  http.Response _reply(Json data, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(data)), status);

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (request.method != 'GET') {
      final body = jsonDecode(request.body) as Json;
      writes.add((path, body));
      if (path == '/v1/learning-items') {
        saved++;
        card = {...?card, 'saved': true};
        return _reply({'id': 'saved'}, 201);
      }
      target = body['target'] as int;
      return _reply(_plan);
    }
    return switch (path) {
      '/v1/me' => _reply({
        'id': 'demo-learner',
        'display_name': 'Học viên Hanyu',
        'hsk_target': 5,
        'version': 1,
        'daily_minutes': 20,
        'sound_enabled': false,
        'role': 'learner',
        'terms_required': false,
      }),
      '/v1/reviews/queue' => _reply({
        'due_count': due,
        'items': [],
        'active_session': null,
      }),
      '/v1/study/today' when supported => _reply({
        'day': '2026-12-27',
        'lesson_done': lessonDone,
        'card': card,
      }),
      '/v1/study/vocabulary-plan' when supported => _reply(_plan),
      '/v1/dashboard' => _reply({
        'current_streak': streak,
        'saved_words': 1,
        'studied_words': 1,
        'review_count': 1,
      }),
      '/v1/study/vocabulary-path' => _reply({
        'items': [
          {
            'id': 'hsk5-schedule',
            'revision': 1,
            'hsk_level': 5,
            'title': 'Sắp xếp công việc',
            'word_count': 2,
            'words': [
              for (final (id, hanzi, pinyin, meaning) in [
                ('schedule', '安排', 'ānpái', 'sắp xếp'),
                ('meeting', '会议', 'huìyì', 'cuộc họp'),
              ])
                {
                  'entry_id': id,
                  'hanzi': hanzi,
                  'pinyin': pinyin,
                  'vietnamese': meaning,
                  'example_hanzi': hanzi,
                  'example_vietnamese': meaning,
                },
            ],
          },
        ],
        'history': [],
      }),
      '/v1/vocabulary' => _reply({'items': [], 'next_cursor': null}),
      _ => _reply({'code': 'NOT_FOUND', 'message': 'Chưa có dữ liệu.'}, 404),
    };
  }

  Json get _plan => {
    'target': target,
    'saved': saved,
    'new_saved': saved,
    'due': due,
    'strong': 2,
    'difficult': 1,
    'reviewed': reviewed,
    'target_editable': true,
  };
}

void main() {
  final boundary = GlobalKey();

  setUp(() {
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
  });

  Future<void> open(
    WidgetTester tester,
    Day day, {
    Size size = const Size(390, 844),
    bool dark = false,
    double text = 1,
  }) async {
    final client = MockClient(day.handle);
    addTearDown(client.close);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.learner,
          darkTheme: AppTheme.learnerDark,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: OnlineAccount(
            api: LearnerApi(
              origin: Uri.parse('https://api.example.test'),
              client: client,
              accessToken: () => 'fixture-token',
              refreshToken: (_) async => null,
            ),
            userId: 'demo-learner',
            signOut: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, Finder finder) =>
      tester.getTopLeft(finder).dy;

  testWidgets('due reviews come first and finished tasks are ticked', (
    tester,
  ) async {
    final day = Day(due: 4, streak: 6);
    await open(tester, day);
    expect(find.text('6 ngày liên tiếp'), findsOneWidget);
    expect(find.text('Xong 0/3'), findsOneWidget);
    expect(find.text('Đã lưu 3/10 từ mới'), findsOneWidget);
    final order = [
      find.text('6 ngày liên tiếp'),
      find.text('Tra từ điển'),
      find.text('Ôn 4 từ đến hạn'),
      find.text('Học một bài mới'),
      find.byType(TodayLessonCard),
      find.text('Từ trong bài'),
      find.text('Học liệu'),
    ].map((finder) => top(tester, finder)).toList();
    expect(order, [...order]..sort());

    await press(tester, 'Ôn 4 từ đến hạn');
    expect(find.text('4 từ đến hạn'), findsOneWidget);

    final done = Day(reviewed: 4, streak: 6)
      ..lessonDone = true
      ..saved = 10;
    await open(tester, done);
    expect(find.text('Đã ôn 4 từ'), findsOneWidget);
    expect(find.text('Đã học xong một bài'), findsOneWidget);
    expect(find.text('Xong 3/3'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TodayChecklist),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsNWidgets(3),
    );
  });

  testWidgets('quiz is answered on Home and the word can be saved', (
    tester,
  ) async {
    final day = Day(card: quiz);
    await open(tester, day);
    expect(find.text('Câu đố nhanh'), findsOneWidget);
    expect(find.text('Lưu vào bộ ôn'), findsNothing);
    await press(tester, 'hợp đồng');
    expect(find.text('Chưa đúng. Đáp án là “cuộc họp”.'), findsOneWidget);
    // A second tap must not change the answer.
    await press(tester, 'lịch làm việc');
    expect(find.text('Đúng rồi!'), findsNothing);
    await press(tester, 'Lưu vào bộ ôn');
    expect(day.writes.single.$1, '/v1/learning-items');
    expect(day.writes.single.$2, {
      'source': {'kind': 'canonical', 'entry_id': 'meeting'},
    });
    expect(find.text('Đã có trong bộ ôn'), findsOneWidget);
    expect(find.text('Đã lưu 4/10 từ mới'), findsOneWidget);
    // The refresh after saving keeps the answer on screen.
    expect(find.text('Chưa đúng. Đáp án là “cuộc họp”.'), findsOneWidget);
  });

  testWidgets('a forgotten word hides its meaning until asked', (tester) async {
    await open(tester, Day(card: hardWord));
    expect(find.text('Từ bạn hay quên'), findsOneWidget);
    expect(
      find.text('Bạn đã quên từ này 4 lần. Giờ còn nhớ nghĩa không?'),
      findsOneWidget,
    );
    expect(find.text('bạn bè'), findsNothing);
    await press(tester, 'Xem nghĩa');
    expect(find.text('bạn bè'), findsOneWidget);
    expect(find.text('Xem chi tiết từ'), findsNothing);
    await press(tester, 'Vào Ôn tập');
    expect(find.text('Chưa có từ đến hạn'), findsOneWidget);
  });

  testWidgets('Home still works with a server that has no daily data', (
    tester,
  ) async {
    await open(tester, Day(card: quiz)..supported = false);
    expect(find.byType(TodayCard), findsNothing);
    expect(find.text('Học một bài mới'), findsOneWidget);
    expect(find.text('Bắt đầu bài'), findsOneWidget);
    expect(TodayCard.supports({...quiz, 'kind': 'later'}), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the daily target is set in the profile and shown on Home', (
    tester,
  ) async {
    final day = Day();
    await open(tester, day);
    await press(tester, 'Cá nhân');
    await press(tester, 'Mục tiêu từ mới');
    final save = find.widgetWithText(FilledButton, 'Lưu mục tiêu');
    expect(find.text('Đã lưu 3/10 từ mới'), findsOneWidget);
    expect(find.text('Khoảng 70 từ mỗi tuần'), findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await press(tester, '15');
    // Leaving now would lose the choice, so the page asks.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await press(tester, 'Ở lại');
    await press(tester, '10');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Thêm một từ'));
      await tester.pumpAndSettle();
    }
    expect(find.text('12 từ'), findsOneWidget);
    await press(tester, 'Lưu mục tiêu');
    expect(day.writes.single.$2, {'target': 12});
    expect(find.text('Đã lưu 3/12 từ mới'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await press(tester, 'Học');
    expect(find.text('Đã lưu 3/12 từ mới'), findsOneWidget);
  });

  testWidgets('Home fits phone and desktop with every kind of card', (
    tester,
  ) async {
    Directory? preview;
    if (capture) {
      final font = FontLoader('Inter');
      for (final weight in [400, 500, 600, 700, 800]) {
        font.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
      }
      await font.load();
      await (FontLoader(
        'Noto Sans SC',
      )..addFont(rootBundle.load('assets/fonts/NotoSansSC.ttf'))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      preview = await tester.runAsync(
        () => Directory.systemTemp.createTemp('hanyu-online-home-'),
      );
      debugPrint('Home previews: ${preview!.path}');
    }
    for (final (name, card, size, dark, text) in [
      ('phone-quiz', quiz, const Size(390, 1500), false, 1.0),
      ('phone-hard', hardWord, const Size(390, 844), false, 1.0),
      ('phone-word-dark', word, const Size(360, 1500), true, 1.0),
      ('phone-large-text', quiz, const Size(360, 1900), false, 1.5),
      ('tablet-word', word, const Size(768, 1300), false, 1.0),
      ('desktop-quiz', quiz, const Size(1366, 900), false, 1.0),
      ('desktop-hard-dark', hardWord, const Size(1366, 900), true, 1.0),
    ]) {
      await open(
        tester,
        Day(card: card, due: 4, streak: 6),
        size: size,
        dark: dark,
        text: text,
      );
      expect(find.byType(TodayCard), findsOneWidget, reason: name);
      expect(tester.takeException(), isNull, reason: name);
      if (name == 'phone-quiz') await press(tester, 'hợp đồng');
      if (preview == null) continue;
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('${preview!.path}/$name.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
