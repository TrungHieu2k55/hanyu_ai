import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/admin/online/admin_list.dart';
import 'package:doanchuyennganh2/features/admin/online/admin_sheet.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin_study_lessons.dart';
import 'package:doanchuyennganh2/features/admin/online/study_lesson_sheet.dart';
import 'package:doanchuyennganh2/features/extended_learning/domain/lesson_types.dart';
import 'package:doanchuyennganh2/features/extended_learning/online/online_study.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _header = [
  'Dạng bài',
  'Cấp HSK',
  'Tên bài',
  'Giải thích',
  'Nội dung tiếng Trung',
  'Pinyin câu mẫu',
  'Câu hỏi',
  'Đáp án A',
  'Đáp án B',
  'Đáp án C',
  'Đáp án D',
  'Đáp án đúng',
  'Nhận xét',
];

Uint8List _csv(List<List<String>> rows) => Uint8List.fromList(
  utf8.encode(const ListToCsvConverter().convert([_header, ...rows])),
);

class _Picker extends FileSelectorPlatform {
  _Picker(this.file);
  final XFile file;
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => file;
}

LearnerApi _api(Future<Json> Function(http.Request) reply) {
  final client = MockClient(
    (request) async => http.Response.bytes(
      utf8.encode(jsonEncode(await reply(request))),
      200,
      headers: {'content-type': 'application/json'},
    ),
  );
  addTearDown(client.close);
  return LearnerApi(
    origin: Uri.parse('https://test.invalid'),
    client: client,
    accessToken: () => 'token',
    refreshToken: (_) async => null,
  );
}

Future<void> _pump(WidgetTester tester, Widget child, {double width = 1000}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1400);
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: AdminTheme(
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

void main() {
  test('the template examples cover every kind and are all valid', () {
    final result = parseLessonSheet(_csv(lessonSheetExamples), 'bai.csv');
    expect(result.errors, isEmpty);
    expect(
      result.lessons.map((lesson) => lesson['kind']).toSet(),
      studyLessonTypes.keys.toSet(),
    );
    expect(result.lessons[1]['correct_index'], 1);
    expect(result.lessons[3]['options'], isEmpty);
    expect(
      () => parseLessonSheet(buildLessonTemplate(), 'mau.xlsx'),
      throwsA(isA<AdminSheetException>()),
    );
  });

  test('names the row and every problem in it', () {
    final good = lessonSheetExamples.first;
    final result = parseLessonSheet(
      _csv([
        good,
        good,
        ['Từ vựng', '9', 'X', 'Y', '', '', 'Z', '', '', '', '', '', 'W'],
        [
          'Ngữ pháp',
          'HSK 2',
          'X',
          'Y',
          '你',
          '',
          'Z',
          'a',
          '',
          'c',
          '',
          'AB',
          'W',
        ],
        [
          'Nghe hiểu',
          '2',
          'X',
          'Y',
          'xin',
          '',
          'Z',
          'a',
          'b',
          '',
          '',
          'C',
          'W',
        ],
      ]),
      'bai.csv',
    );
    expect(result.errors, hasLength(4));
    expect(result.errors[0], contains('Dòng 3: trùng tên bài với dòng 2'));
    expect(result.errors[1], contains('cấp HSK'));
    expect(result.errors[1], contains('dạng bài phải là'));
    expect(result.errors[2], contains('bỏ trống'));
    expect(result.errors[2], contains('chưa có đáp án đúng'));
    expect(result.errors[2], contains('không dùng cột'));
    expect(result.errors[3], contains('chữ Hán'));
  });

  testWidgets('writes a reading lesson, then sends it for review', (
    tester,
  ) async {
    final writes = <Json>[];
    Json? saved;
    final api = _api((request) async {
      if (request.method == 'GET') return {'items': [], 'next_offset': null};
      final body = jsonDecode(request.body) as Json;
      writes.add(body);
      if (request.url.path.endsWith('/draft')) {
        final content = body['content'] as Json;
        final summary = {
          'id': 'lesson-x',
          'revision': 1,
          'kind': content['kind'],
          'hsk_level': content['hsk_level'],
          'title': content['title'],
          'status': 'draft',
        };
        return saved = {
          ...summary,
          'content': content,
          'published_revision': null,
          'history': [summary],
        };
      }
      final summary = {
        for (final key in ['id', 'revision', 'kind', 'hsk_level', 'title'])
          key: saved![key],
        'status': body['status'],
      };
      return {
        ...saved!,
        ...summary,
        'history': [summary],
      };
    });
    await _pump(tester, OnlineAdminStudyLessons(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm bài'));
    await tester.pumpAndSettle();
    expect(find.text('Đoạn văn để đọc'), findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đọc hiểu').last);
    await tester.pumpAndSettle();
    for (final (label, value) in [
      ('Tên bài', 'Một ngày'),
      ('Giải thích', 'Đọc rồi trả lời'),
      ('Đoạn văn để đọc', '小明去学校。'),
      ('Câu hỏi', 'Ai đi học?'),
      ('Đáp án A', 'Tiểu Hồng'),
      ('Đáp án B', 'Tiểu Minh'),
      ('Nhận xét', '小明 là Tiểu Minh.'),
    ]) {
      await tester.enterText(find.widgetWithText(TextField, label), value);
    }
    await tester.pump();
    expect(find.textContaining('chưa có đáp án đúng'), findsOneWidget);
    await tester.tap(find.byType(Radio<int>).at(1));
    await tester.pump();
    await tester.ensureVisible(find.text('Lưu bản nháp'));
    await tester.tap(find.text('Lưu bản nháp'));
    await tester.pumpAndSettle();
    expect(writes.single['expected_revision'], 0);
    expect(writes.single['content'], {
      'kind': 'reading',
      'hsk_level': 1,
      'title': 'Một ngày',
      'explanation': 'Đọc rồi trả lời',
      'prompt': 'Ai đi học?',
      'text': '小明去学校。',
      'pinyin': '',
      'options': ['Tiểu Hồng', 'Tiểu Minh'],
      'correct_index': 1,
      'feedback': '小明 là Tiểu Minh.',
    });
    await tester.ensureVisible(find.text('Gửi duyệt'));
    await tester.tap(find.text('Gửi duyệt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(writes.last, {
      'revision': 1,
      'expected_status': 'draft',
      'status': 'in_review',
    });
    expect(find.text('Công bố cho người học'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('imports a file, showing the lessons before saving them', (
    tester,
  ) async {
    FileSelectorPlatform.instance = _Picker(
      XFile.fromData(
        _csv(lessonSheetExamples),
        name: 'bai.csv',
        path: 'bai.csv',
      ),
    );
    final writes = <Json>[];
    final api = _api((request) async {
      if (request.method == 'GET') return {'items': [], 'next_offset': null};
      writes.add(jsonDecode(request.body) as Json);
      return {'ids': []};
    });
    await _pump(tester, OnlineAdminStudyLessons(api: api), width: 390);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nhập từ Excel'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Chọn file Excel'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text('Đáp án B: 8 giờ'), findsOneWidget);
    expect(writes, isEmpty);
    final save = find.text('Lưu 8 bản nháp');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes.single['publish'], isFalse);
    expect(writes.single['items'], hasLength(8));
    expect(find.text('Nhập từ Excel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (kind, exercise, shown) in [
    ('reading', {'passage': '小明去学校。'}, '小明去学校。'),
    ('listening', <String, String>{}, 'Nghe bài học'),
  ]) {
    testWidgets('a learner can answer a $kind lesson', (tester) async {
      final api = _api((request) async {
        final path = request.url.path;
        if (path.endsWith('/attempts')) {
          expect(jsonDecode(request.body), {'revision': 1, 'answer': 'b'});
          return {'correct': true, 'feedback': 'Vì vậy.'};
        }
        final lesson = {
          'id': 'lesson-x',
          'revision': 1,
          'kind': kind,
          'hsk_level': 5,
          'title': 'Bài thử',
          'explanation': 'Giải thích',
          'exercise': {
            'prompt': 'Câu hỏi?',
            'options': [
              {'id': 'a', 'text': 'một'},
              {'id': 'b', 'text': 'hai'},
            ],
            ...exercise,
          },
        };
        return path.endsWith('/lessons')
            ? {
                'items': [lesson],
              }
            : lesson;
      });
      await _pump(
        tester,
        OnlineLessonCatalog(api: api, soundEnabled: true),
        width: 390,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bài thử'));
      await tester.pumpAndSettle();
      expect(find.text(shown), findsOneWidget);
      await tester.tap(find.text('hai'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Nộp câu trả lời'));
      await tester.tap(find.text('Nộp câu trả lời'));
      await tester.pumpAndSettle();
      expect(find.text('Đúng'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
