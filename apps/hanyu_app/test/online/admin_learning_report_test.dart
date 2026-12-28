import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const capture = bool.fromEnvironment('CAPTURE_ADMIN_REPORT');

Json report(int days, {bool enough = true}) {
  final end = DateTime.utc(2026, 12, 27);
  Json back(int eligible, int percent) => {
    'eligible': enough ? eligible : 2,
    'percent': enough ? percent : null,
  };
  return {
    'from': '2026-11-28',
    'to': '2026-12-27',
    'learners': {'total': 64, 'new': 12, 'active': enough ? 41 : 2},
    'daily': [
      for (var i = days - 1; i >= 0; i--)
        {
          'day': end
              .subtract(Duration(days: i))
              .toIso8601String()
              .split('T')
              .first,
          'active': i == 2
              ? 23
              : enough
              ? 6 + (i * 7) % 13
              : 0,
        },
    ],
    'returning': {'week': back(58, 47), 'month': back(39, 28)},
    'recall': {
      'reviews': 1840,
      'percent': enough ? 78 : null,
      'previous_percent': enough ? 72 : null,
      'steps': [
        for (final (label, percent) in [
          ('1', 61),
          ('2', 70),
          ('3', 79),
          ('4-5', 86),
          ('6+', 91),
        ])
          {'label': label, 'reviews': 300, 'percent': enough ? percent : null},
      ],
    },
    'exams': {
      'takers': 22,
      'compared': enough ? 14 : 1,
      'improved': enough ? 11 : null,
      'first_average': enough ? 52.5 : null,
      'latest_average': enough ? 67.0 : null,
    },
    'words': [
      if (enough)
        for (final (id, hanzi, pinyin, meaning, wrong) in [
          ('w1', '安排', 'ānpái', 'sắp xếp', 31),
          ('w2', '经验', 'jīngyàn', 'kinh nghiệm', 24),
          ('w3', '影响', 'yǐngxiǎng', 'ảnh hưởng', 20),
        ])
          {
            'entry_id': id,
            'hanzi': hanzi,
            'pinyin': pinyin,
            'vietnamese': meaning,
            'learners': 9,
            'total': 50,
            'wrong': wrong,
            'percent': wrong * 2,
          },
    ],
    'questions': [
      if (enough)
        {
          'question_id': 'q1',
          'prompt': '他今天为什么没来上班？请选择最合适的答案。',
          'position': 14,
          'kind': 'reading',
          'test_title': 'Đề HSK 4 số 1',
          'hsk_level': 4,
          'learners': 12,
          'total': 20,
          'wrong': 15,
          'percent': 75,
        },
    ],
  };
}

void main() {
  final boundary = GlobalKey();
  final requests = <Uri>[];

  Future<void> open(
    WidgetTester tester,
    Json Function(int days) answer, {
    Size size = const Size(1366, 900),
    bool dark = false,
    double text = 1,
  }) async {
    requests.clear();
    final client = MockClient((request) async {
      requests.add(request.url);
      final Json body = switch (request.url.path) {
        '/v1/admin/overview' => {'draft': 0, 'in_review': 0, 'open_reports': 0},
        '/v1/admin/learning-report' => answer(
          int.parse(request.url.queryParameters['days']!),
        ),
        '/v1/admin/questions/q1' => {
          'test_id': 'test',
          'content': {
            'position': 14,
            'kind': 'reading',
            'prompt': 'Câu hỏi chi tiết',
            'options': ['甲', '乙', '丙', '丁'],
            'audio_media_id': null,
            'correct_index': 0,
            'explanation': 'Giải thích',
          },
        },
        _ => {'code': 'NOT_FOUND', 'message': 'Chưa có dữ liệu.'},
      };
      return http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        body['code'] == null ? 200 : 404,
      );
    });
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
          home: OnlineAdminPage(
            api: LearnerApi(
              origin: Uri.parse('https://api.example.test'),
              client: client,
              accessToken: () => 'fixture',
              refreshToken: (_) async => null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (size.width < 860) {
      await tester.tap(find.byType(DropdownMenu<String>));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Hiệu quả học tập').last);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('shows totals, changes the period and opens a hard question', (
    tester,
  ) async {
    await open(tester, (days) => {'ready': true, 'report': report(days)});
    expect(requests.last.queryParameters, {'days': '30'});
    expect(find.text('64% tổng số người học'), findsOneWidget);
    expect(find.text('Tăng 6 điểm % so với 30 ngày trước đó'), findsOneWidget);
    expect(find.text('+14,5'), findsOneWidget);
    expect(find.text('11/14 người tăng điểm'), findsOneWidget);
    expect(find.text('Cao nhất 25/12: 23 người'), findsOneWidget);

    await press(tester, '7 ngày');
    expect(requests.last.queryParameters, {'days': '7'});
    expect(find.text('Tăng 6 điểm % so với 7 ngày trước đó'), findsOneWidget);

    await press(tester, '他今天为什么没来上班？请选择最合适的答案。');
    expect(requests.last.path, '/v1/admin/questions/q1');
    expect(find.text('Câu hỏi chi tiết'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await press(tester, '安排  ānpái');
    expect(requests.last.path, '/v1/admin/vocabulary/w1');
  });

  testWidgets('small groups say what is missing instead of a percentage', (
    tester,
  ) async {
    await open(
      tester,
      (days) => {'ready': true, 'report': report(days, enough: false)},
    );
    expect(find.text('—'), findsNWidgets(2));
    expect(
      find.text(
        'Chưa đủ dữ liệu: cần 5 người đã vào app từ 2 tuần, hiện có 2.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Chưa đủ dữ liệu: cần 5 người thi ít nhất 2 lần, hiện có 1.'),
      findsOneWidget,
    );
    expect(find.textContaining('null'), findsNothing);

    // Sample figures are labelled, need no request and lead nowhere.
    final asked = requests.length;
    await press(tester, 'Xem với số liệu mẫu');
    final label = find.textContaining('SỐ LIỆU MẪU');
    expect(label, findsOneWidget);
    expect(find.text('+14,5'), findsOneWidget);
    await press(tester, '90 ngày');
    expect(label, findsOneWidget);
    await press(tester, '影响  yǐngxiǎng');
    expect(requests, hasLength(asked));
    await press(tester, 'Về số liệu thật');
    expect(label, findsNothing);
    expect(requests.last.queryParameters, {'days': '90'});
  });

  testWidgets('says which file to run when the server is not ready', (
    tester,
  ) async {
    await open(tester, (_) => {'ready': false, 'report': null});
    expect(find.text('Trang này chưa được bật'), findsOneWidget);
    expect(
      find.textContaining('202612270001_admin_learning_effectiveness.sql'),
      findsOneWidget,
    );
    expect(
      File(
        '../../supabase/migrations/202612270001_admin_learning_effectiveness.sql',
      ).existsSync(),
      isTrue,
    );
  });

  testWidgets('fits phone and desktop, light and dark', (tester) async {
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
        () => Directory.systemTemp.createTemp('hanyu-admin-report-'),
      );
      debugPrint('Report previews: ${preview!.path}');
    }
    for (final (name, size, dark, text, enough, period) in [
      ('desktop', const Size(1366, 1500), false, 1.0, true, 30),
      ('desktop-dark', const Size(1366, 1500), true, 1.0, true, 90),
      ('desktop-few', const Size(1366, 1300), false, 1.0, false, 30),
      ('wide-dark', const Size(1920, 1100), true, 1.0, true, 30),
      ('wide-few', const Size(1920, 1000), true, 1.0, false, 7),
      ('tablet', const Size(820, 1900), true, 1.0, true, 30),
      ('phone-few', const Size(320, 1900), true, 1.0, false, 7),
      ('phone', const Size(390, 2500), false, 1.0, true, 90),
      ('phone-large-text', const Size(360, 3300), true, 1.5, true, 7),
    ]) {
      await open(
        tester,
        (days) => {'ready': true, 'report': report(days, enough: enough)},
        size: size,
        dark: dark,
        text: text,
      );
      await press(tester, '$period ngày');
      expect(tester.takeException(), isNull, reason: name);
      if (preview == null) continue;
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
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
