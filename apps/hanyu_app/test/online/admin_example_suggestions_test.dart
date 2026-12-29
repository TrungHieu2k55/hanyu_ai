import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/admin/online/example_suggestions.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _shots = String.fromEnvironment('EXAMPLE_SHOTS');

Json _sentence(String hanzi, String pinyin, String vietnamese) => {
  'hanzi': hanzi,
  'pinyin': pinyin,
  'vietnamese': vietnamese,
};

final _first = [
  _sentence('我在学校学习', 'Wǒ zài xuéxiào xuéxí', 'Tôi học ở trường.'),
  _sentence('他学习汉语。', 'Tā xuéxí Hànyǔ.', 'Anh ấy học tiếng Trung.'),
  _sentence('我们看书。', 'Wǒmen kàn shū.', 'Chúng tôi đọc sách.'),
];
final _second = [
  _sentence('他学习汉语！', 'Tā xuéxí Hànyǔ!', 'Anh ấy học tiếng Trung!'),
  _sentence('妹妹喜欢学习。', 'Mèimei xǐhuan xuéxí.', 'Em gái thích học.'),
];

void main() {
  late List<Json> asked;
  late List<Json> saved;
  late bool failOnce;
  final boundary = GlobalKey();

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shots.isEmpty) return;
    await tester.runAsync(() async {
      final image =
          await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1366, 900),
    bool dark = false,
    bool published = true,
    int examples = 1,
  }) async {
    if (_shots.isNotEmpty) {
      await tester.runAsync(() async {
        for (final (family, file) in [
          ('Inter', 'assets/fonts/Inter-500.ttf'),
          ('Noto Sans SC', 'assets/fonts/NotoSansSC.ttf'),
        ]) {
          final loader = FontLoader(family)
            ..addFont(
              Future.value(ByteData.sublistView(File(file).readAsBytesSync())),
            );
          await loader.load();
        }
      });
    }
    asked = [];
    saved = [];
    failOnce = false;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    var word = <String, dynamic>{
      'entry_id': 'word-1',
      'hanzi': '学习',
      'reading_key': 'xue2xi2',
      'archived': false,
      'published_revision_id': published ? 'rev-1' : null,
      'published_revision': published ? 1 : null,
      'latest': {
        'id': 'rev-1',
        'revision': 1,
        'status': published ? 'published' : 'draft',
      },
      'content': {
        'pinyin_display': 'xuéxí',
        'vietnamese': 'học tập',
        'hsk_level': 1,
        'examples': [
          _sentence('我在学校学习。', 'Wǒ zài xuéxiào xuéxí.', 'Tôi học ở trường.'),
          for (var i = 1; i < examples; i++)
            _sentence('学习$i。', 'xuéxí', 'học $i'),
        ],
        'source_name': 'QA',
        'source_external_id': '1',
        'source_version': '1',
        'license': 'Nội bộ',
      },
    };
    final client = MockClient((request) async {
      final path = request.url.path;
      var status = 200;
      Json body;
      if (path == '/v1/admin/vocabulary-coach') {
        asked.add({
          ...jsonDecode(utf8.decode(request.bodyBytes)) as Json,
          'key': request.headers.entries
              .firstWhere((h) => h.key.toLowerCase() == 'idempotency-key')
              .value,
        });
        if (failOnce) {
          failOnce = false;
          status = 429;
          body = {'code': 'QUOTA_EXCEEDED', 'message': 'Đã hết lượt.'};
        } else {
          body = {
            'output': {
              'summary_vi': 'x',
              'examples': (asked.last['text'] as String).contains('我们看书')
                  ? _second
                  : _first,
              'correction': null,
            },
            'provider': 'gemini',
            'model': 'fixture',
          };
        }
      } else if (request.method == 'POST') {
        final sent = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
        saved.add(sent);
        body = word = {
          ...word,
          'latest': {'id': 'rev-2', 'revision': 2, 'status': 'draft'},
          'content': sent['content'],
        };
      } else {
        body = switch (path) {
          '/v1/admin/overview' => {
            'draft': 0,
            'in_review': 0,
            'open_reports': 0,
            'by_kind': {
              for (final kind in [
                'vocabulary',
                'tests',
                'scenarios',
                'lessons',
              ])
                kind: {'draft': 1, 'in_review': 0},
            },
          },
          '/v1/admin/vocabulary' => {
            'items': [word],
          },
          _ => word,
        };
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.learnerDark : AppTheme.learner,
          home: OnlineAdminPage(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('queue:vocabulary:draft')));
    await tap(tester, find.text('学习').first);
  }

  test('punctuation and spaces do not make a new sentence', () {
    expect(exampleIdentity('我在学校 学习。'), exampleIdentity('我在学校学习！'));
    expect(exampleIdentity('我学习'), isNot(exampleIdentity('他学习')));
    final shown = [..._first];
    expect(addNewExamples(shown, _second), 1);
    expect(shown.length, 4);
  });

  testWidgets('picks sentences one by one and marks the one already there', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Câu ví dụ (1/5)'), findsOneWidget);
    await tap(tester, find.text('AI gợi ý ví dụ'));
    expect(asked.single['text'], '我在学校学习。');

    CheckboxListTile tile(String meaning) => tester.widget(
      find.ancestor(
        of: find.descendant(
          of: find.byType(ExampleSuggestionsDialog),
          matching: find.text(meaning),
        ),
        matching: find.byType(CheckboxListTile),
      ),
    );
    expect(find.text('Đã có'), findsOneWidget);
    expect(tile('Tôi học ở trường.').onChanged, isNull);
    expect(find.text('Không thấy từ 学习 trong câu'), findsOneWidget);
    expect(find.text('Chọn câu để thêm'), findsOneWidget);
    await tap(tester, find.text('Anh ấy học tiếng Trung.'));

    await tap(tester, find.text('Gợi ý câu khác'));
    expect(asked.length, 2);
    expect(asked.last['key'], isNot(asked.first['key']));
    expect(find.text('Anh ấy học tiếng Trung!'), findsNothing);
    expect(tile('Anh ấy học tiếng Trung.').value, isTrue);
    await tap(tester, find.text('Em gái thích học.'));
    await shot(tester, 'dialog-light');
    await tap(tester, find.text('Thêm 2 câu vào bản nháp'));

    expect(find.text('Câu ví dụ (3/5)'), findsOneWidget);
    expect(find.text('妹妹喜欢学习。'), findsOneWidget);
    expect(find.textContaining('Đã thêm 2 câu'), findsOneWidget);
    expect(saved, isEmpty);
    await shot(tester, 'form-light');

    // Reopening shows the same list without another AI request.
    await tap(tester, find.text('AI gợi ý ví dụ'));
    expect(asked.length, 2);
    expect(find.text('Đã có'), findsNWidgets(3));
    await tap(tester, find.text('Đóng'));

    await tap(tester, find.text('Lưu phiên bản mới'));
    final examples = jsonRows(saved.single['content'] as Json, 'examples');
    expect(examples.map((row) => row['hanzi']), [
      '我在学校学习。',
      '他学习汉语。',
      '妹妹喜欢学习。',
    ]);
    expect((examples[1]['provenance'] as Json)['kind'], 'ai');
    expect(tester.takeException(), isNull);
  });

  testWidgets('stops at five sentences and replaces an empty row', (
    tester,
  ) async {
    await open(tester, size: const Size(390, 844), dark: true, examples: 4);
    await tap(tester, find.text('Thêm ví dụ'));
    expect(find.text('Ví dụ 5'), findsOneWidget);
    await tap(tester, find.text('AI gợi ý ví dụ'));
    await tap(tester, find.text('Anh ấy học tiếng Trung.'));
    final other = find.ancestor(
      of: find.text('Chúng tôi đọc sách.'),
      matching: find.byType(CheckboxListTile),
    );
    expect(tester.widget<CheckboxListTile>(other).onChanged, isNull);
    await shot(tester, 'dialog-phone-dark');
    await tap(tester, find.text('Thêm 1 câu vào bản nháp'));
    expect(find.text('Câu ví dụ (5/5)'), findsOneWidget);
    expect(find.text('他学习汉语。'), findsOneWidget);
    expect(find.textContaining('Đã đủ 5 câu'), findsOneWidget);
    await tester.ensureVisible(find.text('Câu ví dụ (5/5)'));
    await tester.pumpAndSettle();
    await shot(tester, 'form-phone-dark');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an AI error stays in the dialog and retries the same request', (
    tester,
  ) async {
    await open(tester);
    failOnce = true;
    await tap(tester, find.text('AI gợi ý ví dụ'));
    expect(find.text('Đã hết lượt.'), findsOneWidget);
    await tap(tester, find.text('Thử lại'));
    expect(asked.last['key'], asked.first['key']);
    expect(find.text('Anh ấy học tiếng Trung.'), findsOneWidget);
  });

  testWidgets('an unpublished word explains why AI is off', (tester) async {
    await open(tester, published: false);
    expect(
      tester
          .widget<OutlinedButton>(
            find.ancestor(
              of: find.text('AI gợi ý ví dụ'),
              matching: find.bySubtype<OutlinedButton>(),
            ),
          )
          .onPressed,
      isNull,
    );
    expect(find.textContaining('sau khi từ này được công bố'), findsOneWidget);
  });
}
