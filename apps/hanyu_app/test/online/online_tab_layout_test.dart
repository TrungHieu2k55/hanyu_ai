import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/app/online/online_app.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/shared/widgets/learner_navigation_bar.dart';
import 'package:doanchuyennganh2/shared/widgets/learner_web_navigation.dart';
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

const capture = bool.fromEnvironment('CAPTURE_ONLINE_TABS');

http.Response reply(Json data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

void main() {
  testWidgets(
    'online tab layout, empty states and retry at phone and web sizes',
    (tester) async {
      final previous = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
      if (capture) {
        final font = FontLoader('Inter');
        for (final weight in [400, 500, 600, 700, 800]) {
          font.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
        }
        await font.load();
        final hanzi = FontLoader('Noto Sans SC')
          ..addFont(rootBundle.load('assets/fonts/NotoSansSC.ttf'));
        await hanzi.load();
        await tester.runAsync(() async {
          final config = File('.dart_tool/package_config.json').absolute;
          final packages =
              (jsonDecode(await config.readAsString()) as Map)['packages']
                  as List;
          final framework = packages.cast<Map>().firstWhere(
            (package) => package['name'] == 'flutter',
          );
          final root = Directory.fromUri(
            config.uri.resolve(framework['rootUri'] as String),
          ).parent.parent;
          final iconBytes = await File(
            '${root.path}/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
          ).readAsBytes();
          await (FontLoader(
            'MaterialIcons',
          )..addFont(Future.value(ByteData.sublistView(iconBytes)))).load();
        });
      }
      final pendingQueue = Completer<http.Response>();
      final pendingDashboard = Completer<http.Response>();
      const unavailable = {
        'code': 'TEMPORARY',
        'message': 'Mạng tạm gián đoạn.',
      };
      const emptyQueue = {'due_count': 0, 'items': [], 'active_session': null};
      const emptyDashboard = {
        'current_streak': 1,
        'to': '2026-12-12',
        'active_days': ['2026-12-08', '2026-12-12'],
        'saved_words': 0,
        'studied_words': 0,
        'review_count': 0,
      };
      var level = 5;
      var version = 1;
      var queueCalls = 0;
      var dashboardCalls = 0;
      var exerciseFailures = true;
      var savedFromLibrary = false;
      final client = MockClient((request) async {
        if (request.url.path == '/v1/me' && request.method == 'PATCH') {
          final body = jsonDecode(request.body) as Json;
          expect(body, {'expected_version': version, 'hsk_target': 4});
          level = body['hsk_target'] as int;
          version++;
        }
        return switch (request.url.path) {
          '/v1/me' => reply({
            'id': 'demo-learner',
            'display_name': 'Học viên Hanyu',
            'hsk_target': level,
            'version': version,
            'daily_minutes': 20,
            'sound_enabled': false,
            'role': 'learner',
            'terms_required': false,
          }),
          '/v1/reviews/queue' =>
            ++queueCalls == 2 && exerciseFailures
                ? pendingQueue.future
                : reply({...emptyQueue, 'due_count': savedFromLibrary ? 1 : 0}),
          '/v1/dashboard' =>
            ++dashboardCalls == 1 && exerciseFailures
                ? pendingDashboard.future
                : reply({
                    ...emptyDashboard,
                    'saved_words': savedFromLibrary ? 1 : 0,
                  }),
          '/v1/study/lessons' => reply({
            'items': [
              {
                'id': 'grammar-ma',
                'kind': 'grammar',
                'hsk_level': 1,
                'title': 'Câu hỏi với 吗',
              },
            ],
          }),
          '/v1/study/lessons/grammar-ma' => reply({
            'id': 'grammar-ma',
            'revision': 1,
            'kind': 'grammar',
            'title': 'Câu hỏi với 吗',
            'explanation': 'Đặt 吗 cuối câu.',
            'exercise': {
              'prompt': 'Chọn câu hỏi có hoặc không.',
              'options': [
                {'id': 'a', 'text': '你是学生吗？'},
              ],
            },
          }),
          '/v1/learning-items' when request.method == 'POST' => (() {
            final source = (jsonDecode(request.body) as Json)['source'] as Json;
            expect(source['kind'], 'personal_new');
            expect(source['personal']['hanzi'], '学生');
            expect(source['personal']['pinyin'], 'xuéshēng');
            expect(source['personal']['vietnamese'], 'học sinh');
            expect(request.headers['idempotency-key'], isNotNull);
            savedFromLibrary = true;
            return reply({'id': 'library-word', 'status': 'active'}, 201);
          })(),
          '/v1/study/vocabulary-path' => reply({
            'items': [
              {
                'id': 'hsk5-schedule',
                'revision': 1,
                'hsk_level': 5,
                'title': 'Sắp xếp công việc',
                'word_count': 2,
              },
            ],
            'history': [],
          }),
          '/v1/study/vocabulary-path/hsk5-schedule' => reply({
            'id': 'hsk5-schedule',
            'revision': 1,
            'hsk_level': 5,
            'title': 'Sắp xếp công việc',
            'words': [
              {
                'entry_id': 'schedule',
                'hanzi': '安排',
                'pinyin': 'ānpái',
                'vietnamese': 'sắp xếp',
                'example_hanzi': '我来安排。',
                'example_vietnamese': 'Để tôi sắp xếp.',
              },
              {
                'entry_id': 'meeting',
                'hanzi': '会议',
                'pinyin': 'huìyì',
                'vietnamese': 'cuộc họp',
                'example_hanzi': '会议开始了。',
                'example_vietnamese': 'Cuộc họp bắt đầu rồi.',
              },
            ],
          }),
          '/v1/study/mistakes' => reply({'items': []}),
          '/v1/activities' ||
          '/v1/vocabulary' => reply({'items': [], 'next_cursor': null}),
          _ => reply({'code': 'NOT_FOUND', 'message': 'Chưa có dữ liệu.'}, 404),
        };
      });
      addTearDown(client.close);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final boundary = GlobalKey();
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture-token',
        refreshToken: (_) async => null,
      );

      Future<void> selectTab(String name) async {
        final nav = tester.view.physicalSize.width < 760
            ? find.byType(LearnerNavigationBar)
            : find.byType(LearnerWebNavigation);
        await tester.tap(find.descendant(of: nav, matching: find.text(name)));
        await tester.pump();
      }

      Future<void> activate(String label) async {
        final item = find.text(label).last;
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      final preview = capture
          ? await tester.runAsync(
              () => Directory.systemTemp.createTemp('hanyu-online-tab-audit-'),
            )
          : null;
      if (preview != null) debugPrint('Tab previews: ${preview.path}');

      Future<void> inspect(String fileName) async {
        if (preview == null) return;
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('${preview.path}/$fileName.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      for (final size in [
        const Size(390, 844),
        const Size(360, 800),
        const Size(360, 720),
        const Size(768, 768),
        const Size(1366, 768),
      ]) {
        final first = size.width == 390;
        final snapshotName = size.height == 720
            ? '360-compact-dark'
            : size.width.toInt().toString();
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              key: ValueKey(size),
              debugShowCheckedModeBanner: false,
              theme: AppTheme.learner,
              darkTheme: AppTheme.learnerDark,
              themeMode: size.width == 360 ? ThemeMode.dark : ThemeMode.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(size.height >= 800 ? 1 : 1.5),
                ),
                child: child!,
              ),
              home: OnlineAccount(
                api: api,
                userId: 'demo-learner',
                signOut: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Học hôm nay'), findsOneWidget);
        expect(find.text('HSK 5'), findsWidgets);
        expect(find.text('Ôn từ của bạn'), findsOneWidget);
        expect(find.text('Tra từ điển'), findsOneWidget);
        expect(find.text('Từ trong bài'), findsOneWidget);
        expect(find.text('ānpái'), findsOneWidget);
        expect(find.text('cuộc họp'), findsOneWidget);
        expect(find.byTooltip('Nghe phát âm 安排'), findsOneWidget);
        await inspect('$snapshotName-01-hoc');
        await activate('Luyện flashcard');
        expect(find.text('Từ 1/2'), findsOneWidget);
        expect(find.text('安排'), findsOneWidget);
        await activate('Lật thẻ');
        expect(find.text('ānpái'), findsOneWidget);
        expect(find.text('sắp xếp'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await activate('Bài tập theo cấp HSK');
        expect(find.text('Câu hỏi với 吗'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await activate('Luyện viết chữ');
        expect(find.text('Viết tay để tra chữ'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await activate('Học liệu');
        expect(find.text('Bài đọc nhanh'), findsOneWidget);
        expect(find.text('Pinyin và bốn thanh điệu'), findsOneWidget);
        expect(find.text('Nhìn bộ thủ khi học chữ'), findsOneWidget);
        await inspect('$snapshotName-06-hoc-lieu');
        await activate('Đặt câu hỏi với 吗');
        expect(find.text('你是学生吗？'), findsOneWidget);
        expect(
          find.text('Nǐ shì xuésheng ma? · Bạn là học sinh à?'),
          findsOneWidget,
        );
        await inspect('$snapshotName-07-bai-doc');
        expect(
          find.widgetWithText(FilledButton, 'Làm bài tập'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, 'Lưu 学生 vào bộ ôn'),
          findsOneWidget,
        );
        await activate('Làm bài tập');
        expect(find.text('Chọn câu hỏi có hoặc không.'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        await activate('Bài tập theo cấp HSK');
        expect(find.text('Câu hỏi với 吗'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Học hôm nay'), findsOneWidget);

        await selectTab('Ôn tập');
        if (first) {
          expect(find.byType(CircularProgressIndicator), findsWidgets);
          pendingQueue.complete(reply(unavailable, 503));
          await tester.pumpAndSettle();
          expect(find.text('Mạng tạm gián đoạn.'), findsOneWidget);
          await activate('Thử lại');
        }
        await tester.pumpAndSettle();
        expect(find.text('Ôn tập'), findsNWidgets(2));
        expect(find.text('Chưa có từ đến hạn'), findsOneWidget);
        expect(find.text('Bắt đầu ôn'), findsNothing);
        expect(find.text('Từ đã lưu'), findsOneWidget);
        expect(find.text('Sổ lỗi cá nhân'), findsOneWidget);
        expect(find.text('Cách ôn từ'), findsOneWidget);
        expect(find.text('Tự chấm mức nhớ'), findsNothing);
        await activate('Cách ôn từ');
        expect(find.text('Tự chấm mức nhớ'), findsOneWidget);
        await activate('Cách ôn từ');
        await inspect('$snapshotName-02-on-tap');
        await activate('Sổ lỗi cá nhân');
        expect(find.text('Câu sai trong đề thi'), findsOneWidget);
        expect(find.text('Chưa có câu thi làm sai.'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await activate('Tra từ để lưu');
        expect(find.text('Tra từ'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await selectTab('Luyện tập');
        await tester.pumpAndSettle();
        expect(find.text('Luyện tập'), findsNWidgets(2));
        expect(find.text('Viết và tra chữ'), findsOneWidget);
        expect(find.text('Hội thoại và thi thử'), findsOneWidget);
        await inspect('$snapshotName-03-luyen-tap');

        await selectTab('Tiến độ');
        if (first) {
          expect(find.byType(CircularProgressIndicator), findsWidgets);
          pendingDashboard.complete(reply(unavailable, 503));
          await tester.pumpAndSettle();
          expect(find.text('Mạng tạm gián đoạn.'), findsOneWidget);
          await activate('Thử lại');
        }
        await tester.pumpAndSettle();
        expect(find.text('Tiến độ'), findsNWidgets(2));
        expect(find.text('Bắt đầu bộ ôn của bạn'), findsOneWidget);
        expect(find.text('0 lượt đánh giá'), findsNothing);
        expect(find.text('1 ngày liên tiếp'), findsOneWidget);
        expect(find.text('Đã học 2/7 ngày gần nhất'), findsOneWidget);
        await inspect('$snapshotName-04-tien-do');
        final lookup = find.widgetWithText(FilledButton, 'Tra từ');
        await tester.ensureVisible(lookup);
        await tester.tap(lookup);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ChoiceChip, 'HSK 6'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await activate('Lịch sử học');
        expect(find.text('Chưa có hoạt động đã lưu'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await activate('Sổ lỗi cá nhân');
        expect(find.text('Lỗi luyện từ'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await selectTab('Cá nhân');
        await tester.pumpAndSettle();
        expect(find.text('Cá nhân'), findsNWidgets(2));
        expect(find.text('Học viên Hanyu'), findsOneWidget);
        expect(find.text('Quyền riêng tư & hỗ trợ'), findsOneWidget);
        await inspect('$snapshotName-05-ca-nhan');
        expect(tester.takeException(), isNull);
        exerciseFailures = false;
      }
      await selectTab('Học');
      await tester.pumpAndSettle();
      await activate('Học liệu');
      await activate('Đặt câu hỏi với 吗');
      await activate('Lưu 学生 vào bộ ôn');
      expect(find.text('Đã lưu vào bộ ôn.'), findsOneWidget);
      await activate('Vào Ôn tập');
      expect(find.text('1 từ đến hạn'), findsOneWidget);
      expect(find.text('Bắt đầu ôn'), findsOneWidget);
      await selectTab('Tiến độ');
      await tester.pumpAndSettle();
      expect(find.text('Sẵn sàng ôn từ'), findsOneWidget);
      await activate('Vào Ôn tập');
      expect(find.text('1 từ đến hạn'), findsOneWidget);
      await selectTab('Học');
      await activate('Đổi cấp học · HSK 5');
      await activate('HSK 4');
      await activate('Học từ HSK 4');
      expect(level, 4);
      expect(find.text('HSK 4 · Bài 1'), findsOneWidget);
      await activate('Bắt đầu bài Chuẩn bị hồ sơ dự án');
      expect(find.text('HSK 4 · Bước 1/7'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
