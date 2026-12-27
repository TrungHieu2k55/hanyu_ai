import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/admin/online/admin_sheet.dart';
import 'package:doanchuyennganh2/features/admin/online/exam_sheet.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _header =
    'Số câu,Phần thi,Câu hỏi,Đáp án A,Đáp án B,Đáp án C,Đáp án D,Đáp án đúng,Giải thích';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

String _exam() => [
  _header,
  for (var i = 1; i <= 20; i++)
    '$i,${i <= 10 ? 'Nghe' : 'Đọc'},Câu hỏi $i,một,hai,ba,bốn,C,Vì $i',
].join('\r\n');

Matcher _rejects(String text) => throwsA(
  isA<AdminSheetException>().having(
    (e) => e.message,
    'message',
    contains(text),
  ),
);

/// A workbook laid out the way Excel saves it, with a shared string table.
Uint8List _workbook(String rows, List<String> shared) {
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  final archive = Archive();
  for (final (path, xml) in [
    (
      'xl/workbook.xml',
      '<workbook xmlns="$main" xmlns:r="urn:r"><sheets>'
          '<sheet name="Ẩn" sheetId="1" state="hidden" r:id="rId1"/>'
          '<sheet name="Đề" sheetId="2" r:id="rId9"/></sheets></workbook>',
    ),
    (
      'xl/_rels/workbook.xml.rels',
      '<Relationships xmlns="urn:p"><Relationship Id="rId1" Target="worksheets/a.xml"/>'
          '<Relationship Id="rId9" Target="/xl/worksheets/b.xml"/></Relationships>',
    ),
    (
      'xl/worksheets/b.xml',
      '<worksheet xmlns="$main"><sheetData>$rows</sheetData></worksheet>',
    ),
    ('xl/sharedStrings.xml', '<sst xmlns="$main">${shared.join()}</sst>'),
  ]) {
    archive.addFile(ArchiveFile.string(path, xml));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

class _Picker extends FileSelectorPlatform {
  _Picker(this.file);
  XFile file;
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => file;
}

void main() {
  test('reads all 20 questions from CSV', () {
    final result = parseExamSheet(_bytes('\uFEFF${_exam()}'), 'de.csv');
    expect(result.errors, isEmpty);
    expect(result.questions, hasLength(20));
    expect(result.questions.first, {
      'position': 1,
      'kind': 'listening',
      'prompt': 'Câu hỏi 1',
      'options': ['một', 'hai', 'ba', 'bốn'],
      'correct_index': 2,
      'explanation': 'Vì 1',
      'audio_media_id': null,
    });
    expect(result.questions.last['kind'], 'reading');
  });

  test('accepts the semicolons Excel writes for Vietnamese computers', () {
    final result = parseExamSheet(
      _bytes(_exam().replaceAll(',', ';')),
      'de.csv',
    );
    expect(result.errors, isEmpty);
    expect(result.questions, hasLength(20));
  });

  test('an unfilled template has no questions rather than 20 errors', () {
    expect(
      () => parseExamSheet(buildExamTemplate(), 'mau.xlsx'),
      _rejects('Chưa có câu hỏi'),
    );
  });

  test('reads shared, rich, phonetic, numeric and out-of-order cells', () {
    const titles = [
      'Phần thi',
      'Câu hỏi',
      'Đáp án A',
      'Đáp án B',
      'Đáp án C',
      'Đáp án D',
      'Đáp án đúng',
      'Giải thích',
    ];
    final result = parseExamSheet(
      _workbook(
        '<row r="1">${[for (final (i, _) in titles.indexed) '<c r="${String.fromCharCode(66 + i)}1" t="s"><v>$i</v></c>'].join()}</row>'
        '<row r="4"><c r="B4" t="s"><v>8</v></c><c r="C4" t="s"><v>9</v></c>'
        '<c r="D4"><v>3</v></c><c r="E4"><v>4.0</v></c><c r="F4"><v>5.5</v></c>'
        '<c r="G4" t="str"><f>1+1</f><v>sáu</v></c><c r="H4"><v>2</v></c>'
        '<c r="I4" t="inlineStr"><is><t>Vì vậy</t></is></c></row>',
        [
          for (final title in titles) '<si><t>$title</t></si>',
          '<si><t>đọc</t></si>',
          '<si><r><t>你</t></r><r><t>好</t></r><rPh sb="0" eb="1"><t>nǐ</t></rPh></si>',
        ],
      ),
      'de.xlsx',
    );
    expect(result.errors, isEmpty);
    expect(result.questions.single, {
      'position': 1,
      'kind': 'reading',
      'prompt': '你好',
      'options': ['3', '4', '5.5', 'sáu'],
      'correct_index': 1,
      'explanation': 'Vì vậy',
      'audio_media_id': null,
    });
  });

  test('names the row and every problem in it', () {
    final result = parseExamSheet(
      _bytes(
        [
          _header,
          '1,Nghe,Hỏi,a,b,c,d,A,Vì',
          '1,Đọc,Hỏi,a,a,c,,E,Vì',
          '21,Viết,,a,b,c,d,A,',
        ].join('\n'),
      ),
      'de.csv',
    );
    expect(result.errors, [
      'Dòng 3: trùng số câu 1 với dòng 2; thiếu Đáp án D; '
          'có hai đáp án giống nhau; đáp án đúng phải là A, B, C hoặc D.',
      'Dòng 4: số câu phải từ 1 đến 20; phần thi phải là Nghe hoặc Đọc; '
          'thiếu Câu hỏi; thiếu Giải thích.',
    ]);
  });

  test('rejects files it cannot use', () {
    expect(
      () => parseExamSheet(_bytes('Câu hỏi\nHỏi'), 'de.csv'),
      _rejects('Thiếu cột: Phần thi, Đáp án A'),
    );
    expect(
      () => parseExamSheet(_bytes('không phải zip'), 'de.xlsx'),
      _rejects('Không đọc được tệp'),
    );
    expect(() => parseExamSheet(_bytes(''), 'de.csv'), _rejects('đang trống'));
    expect(() => parseExamSheet(_bytes('x'), 'de.xls'), _rejects('.xlsx'));
  });

  test('replacing questions keeps audio only where nothing moved', () {
    Json question(int position, String prompt, [String? audio]) => {
      'position': position,
      'kind': 'listening',
      'prompt': prompt,
      'audio_media_id': audio,
    };
    final merged = mergeExamQuestions(
      [question(1, 'giữ', 'audio-1'), question(2, 'cũ', 'audio-2')],
      [question(1, 'giữ'), question(2, 'mới')],
    );
    expect(
      [for (final row in merged) row['audio_media_id']],
      ['audio-1', null],
    );
  });

  for (final width in [390.0, 1366.0]) {
    testWidgets('turns a sheet into a draft exam at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      final previous = FileSelectorPlatform.instance;
      addTearDown(() => FileSelectorPlatform.instance = previous);
      final picker = _Picker(
        XFile.fromData(
          _bytes(_exam().replaceFirst('bốn,C', 'bốn,X')),
          name: 'loi.csv',
          path: 'loi.csv',
        ),
      );
      FileSelectorPlatform.instance = picker;
      Json? created;
      final client = MockClient((request) async {
        final Json body;
        if (request.method == 'POST') {
          expect(request.url.path, '/v1/admin/tests');
          created = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
          body = {
            ...created!,
            'test_id': 'exam',
            'archived': false,
            'latest': {'id': 'rev', 'revision': 1, 'status': 'draft'},
          };
        } else {
          body = switch (request.url.path) {
            '/v1/admin/overview' => {
              'draft': 0,
              'in_review': 0,
              'open_reports': 0,
            },
            '/v1/admin/tests' => {'items': <Json>[]},
            _ => throw StateError('Unexpected ${request.url.path}'),
          };
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          request.method == 'POST' ? 201 : 200,
        );
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.learner,
          home: OnlineAdminPage(
            api: LearnerApi(
              origin: Uri.parse('https://api.example.test'),
              client: client,
              accessToken: () => 'fixture',
              refreshToken: (_) async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await tap(find.byKey(const ValueKey('queue:tests:draft')));
      await tap(find.text('Nhập từ Excel'));
      await tap(find.text('Chọn file Excel'));
      expect(
        find.text('Dòng 2: đáp án đúng phải là A, B, C hoặc D.'),
        findsOneWidget,
      );
      expect(find.textContaining('Tạo đề từ'), findsNothing);

      picker.file = XFile.fromData(
        _bytes(_exam()),
        name: 'HSK_1 đề 1.csv',
        path: 'HSK_1 đề 1.csv',
      );
      await tap(find.text('Chọn file khác'));
      expect(find.text('Đọc được 20 câu: 10 nghe, 10 đọc.'), findsOneWidget);
      await tap(find.text('Tạo đề từ 20 câu này'));

      expect(find.text('HSK 1 đề 1'), findsOneWidget);
      expect(find.text('Câu hỏi (20/20)'), findsOneWidget);
      for (final label in ['Nguồn đề', 'Quyền sử dụng']) {
        await tester.enterText(
          find.widgetWithText(TextFormField, label),
          'Tự soạn',
        );
      }
      await tester.pumpAndSettle();
      await tap(find.widgetWithText(FilledButton, 'Tạo bản nháp'));
      expect(find.text('Đã lưu bản nháp.'), findsOneWidget);
      expect(created!['title'], 'HSK 1 đề 1');
      final content = created!['content'] as Json;
      expect(content['source'], 'Tự soạn');
      expect(content['questions'], hasLength(20));
    });
  }
}
