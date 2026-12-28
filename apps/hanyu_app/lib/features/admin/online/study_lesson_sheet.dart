import 'dart:typed_data';

import '../../../core/network/learner_api.dart';
import '../../extended_learning/domain/lesson_types.dart';
import 'admin_sheet.dart';

/// One request to the server holds this many lessons.
const lessonSheetMaxRows = 40;

const lessonChoiceKinds = {
  'grammar',
  'reading',
  'listening',
  'pinyin',
  'radical',
};

/// What the text field means for a kind, or null when the kind has none.
({String label, String help})? lessonTextField(String kind) => switch (kind) {
  'reading' => (
    label: 'Đoạn văn để đọc',
    help: 'Người học đọc đoạn này rồi chọn đáp án.',
  ),
  'listening' => (
    label: 'Câu để nghe',
    help: 'App tự đọc câu này. Người học không nhìn thấy chữ.',
  ),
  'dictation' => (
    label: 'Câu để nghe và viết lại',
    help: 'App tự đọc câu này. Đây cũng là đáp án.',
  ),
  'pronunciation' => (
    label: 'Câu mẫu để nói theo',
    help: 'App tự đọc câu này. Bản thu của người học được so với câu mẫu.',
  ),
  'sentence_order' => (
    label: 'Các phần của câu, theo đúng thứ tự',
    help: 'Cách nhau bằng dấu /, ví dụ: 我/每天/去/学校. App tự xáo trộn.',
  ),
  'pinyin' => (
    label: 'Chữ Hán đọc mẫu cho từng đáp án',
    help: 'Theo thứ tự đáp án, cách nhau bằng dấu /, ví dụ: 妈/麻/马/骂.',
  ),
  _ => null,
};

/// Why the lesson cannot be saved yet. The server repeats these checks.
List<String> lessonProblems(Json lesson) {
  final kind = lesson['kind'] as String;
  final options = [
    for (final option in lesson['options'] as List) (option as String).trim(),
  ];
  final text = (lesson['text'] as String).trim();
  final parts = [
    for (final part in text.split(RegExp('[/／]')))
      if (part.trim().isNotEmpty) part.trim(),
  ];
  final hanzi = RegExp(r'[\u3400-\u9fff]');
  final field = lessonTextField(kind);
  return [
    for (final (key, label, limit) in const [
      ('title', 'tên bài', 120),
      ('explanation', 'giải thích', 4000),
      ('prompt', 'câu hỏi', 1000),
      ('feedback', 'nhận xét', 2000),
    ])
      if ((lesson[key] as String).trim().isEmpty)
        'thiếu $label'
      else if ((lesson[key] as String).trim().length > limit)
        '$label dài quá $limit ký tự',
    if (field != null && text.isEmpty)
      'thiếu ${field.label.toLowerCase()}'
    else ...[
      if (kind == 'reading' && text.length > 3000)
        'đoạn văn dài quá 3000 ký tự',
      if (const {'listening', 'dictation', 'pronunciation'}.contains(kind)) ...[
        if (!hanzi.hasMatch(text)) 'câu để nghe hoặc nói phải có chữ Hán',
        if (text.length > (kind == 'listening' ? 500 : 200))
          'câu để nghe hoặc nói quá dài',
      ],
      if (kind == 'sentence_order') ...[
        if (parts.length < 2 || parts.length > 15)
          'câu ghép cần 2–15 phần, cách nhau bằng dấu /',
        if (parts.toSet().length != parts.length)
          'câu ghép có hai phần giống nhau',
      ],
      if (kind == 'pinyin' &&
          (parts.length != options.length || !parts.every(hanzi.hasMatch)))
        'mỗi đáp án pinyin cần một chữ Hán đọc mẫu',
    ],
    if (lessonChoiceKinds.contains(kind)) ...[
      if (options.length < 2) 'cần ít nhất hai đáp án',
      if (options.any((option) => option.isEmpty))
        'có đáp án bị bỏ trống ở giữa',
      if (options.any((option) => option.length > 300))
        'đáp án dài quá 300 ký tự',
      if (options.toSet().length != options.length) 'có hai đáp án giống nhau',
      if (switch (lesson['correct_index']) {
        final int index => index >= options.length,
        _ => true,
      })
        'chưa có đáp án đúng',
    ],
  ];
}

class LessonSheetResult {
  const LessonSheetResult(this.lessons, this.errors);

  /// Lessons in the shape the server saves.
  final List<Json> lessons;

  /// One message per bad row, starting with the row number shown in Excel.
  final List<String> errors;
}

typedef _Column = ({String key, String title, int width});

const List<_Column> _columns = [
  (key: 'kind', title: 'Dạng bài', width: 20),
  (key: 'level', title: 'Cấp HSK', width: 9),
  (key: 'title', title: 'Tên bài', width: 28),
  (key: 'explanation', title: 'Giải thích', width: 40),
  (key: 'text', title: 'Nội dung tiếng Trung', width: 40),
  (key: 'pinyin', title: 'Pinyin câu mẫu', width: 24),
  (key: 'prompt', title: 'Câu hỏi', width: 36),
  (key: 'a', title: 'Đáp án A', width: 18),
  (key: 'b', title: 'Đáp án B', width: 18),
  (key: 'c', title: 'Đáp án C', width: 18),
  (key: 'd', title: 'Đáp án D', width: 18),
  (key: 'correct', title: 'Đáp án đúng', width: 12),
  (key: 'feedback', title: 'Nhận xét', width: 40),
];

// Only the pronunciation kind uses pinyin, so older files may leave it out.
const _optionalColumns = {'pinyin', 'c', 'd'};

LessonSheetResult parseLessonSheet(Uint8List bytes, String filename) {
  final filled = readAdminSheet(bytes, filename, maxRows: 501);
  final header = [for (final cell in filled.first.cells) sheetLabel(cell)];
  final at = {
    for (final column in _columns)
      if (header.indexOf(sheetLabel(column.title)) case final int index
          when index >= 0)
        column.key: index,
  };
  final missing = [
    for (final column in _columns)
      if (!_optionalColumns.contains(column.key) && !at.containsKey(column.key))
        column.title,
  ];
  if (missing.isNotEmpty) {
    throw AdminSheetException(
      'Thiếu cột: ${missing.join(', ')}. Hãy dùng tệp mẫu.',
    );
  }
  final kinds = {
    for (final type in studyLessonTypes.entries) ...{
      sheetLabel(type.value): type.key,
      type.key: type.key,
    },
  };
  final lessons = <Json>[];
  final errors = <String>[];
  final seen = <String, int>{};
  for (final row in filled.skip(1)) {
    String cell(String key) {
      final index = at[key];
      return index == null || index >= row.cells.length ? '' : row.cells[index];
    }

    final found = <String>[];
    final kind = kinds[sheetLabel(cell('kind'))];
    final level = int.tryParse(
      sheetLabel(cell('level')).replaceFirst('hsk', '').trim(),
    );
    final options = [for (final key in 'abcd'.split('')) cell(key)];
    while (options.isNotEmpty && options.last.isEmpty) {
      options.removeLast();
    }
    final choice = lessonChoiceKinds.contains(kind);
    final correct = 'ABCD'.indexOf(cell('correct').toUpperCase());
    final lesson = <String, dynamic>{
      'kind': kind ?? 'grammar',
      'hsk_level': level ?? 1,
      'title': cell('title'),
      'explanation': cell('explanation'),
      'prompt': cell('prompt'),
      'text': kind != null && lessonTextField(kind) == null ? '' : cell('text'),
      'pinyin': kind == 'pronunciation' ? cell('pinyin') : '',
      'options': choice ? options : <String>[],
      'correct_index': choice && cell('correct').length == 1 && correct >= 0
          ? correct
          : null,
      'feedback': cell('feedback'),
    };
    if (level == null || level < 1 || level > 6) {
      found.add('cấp HSK phải từ 1 đến 6');
    }
    if (kind == null) {
      found.add('dạng bài phải là ${studyLessonTypes.values.join(', ')}');
    } else {
      found.addAll(lessonProblems(lesson));
      if (lessonTextField(kind) == null && cell('text').isNotEmpty) {
        found.add(
          'dạng ${studyLessonTypes[kind]} không dùng cột Nội dung tiếng Trung',
        );
      }
    }
    final name = '$kind:$level:${cell('title').toLowerCase()}';
    if (cell('title').isNotEmpty && seen.containsKey(name)) {
      found.add('trùng tên bài với dòng ${seen[name]}');
    }
    seen.putIfAbsent(name, () => row.line);
    if (found.isNotEmpty) errors.add('Dòng ${row.line}: ${found.join('; ')}.');
    lessons.add(lesson);
  }
  if (lessons.isEmpty) {
    throw const AdminSheetException('Chưa có bài học nào trong tệp.');
  }
  if (lessons.length > lessonSheetMaxRows) {
    errors.insert(
      0,
      'Tệp có ${lessons.length} bài, mỗi lần nhập tối đa $lessonSheetMaxRows bài.',
    );
  }
  return LessonSheetResult(lessons, errors);
}

/// One valid lesson of every kind, shown on the second sheet.
const lessonSheetExamples = [
  [
    'Ngữ pháp',
    '1',
    'Câu hỏi với 吗',
    'Đặt 吗 cuối câu trần thuật để tạo câu hỏi có/không.',
    '',
    '',
    'Câu nào hỏi “Bạn là học sinh à?”',
    '你是学生吗？',
    '我是学生。',
    '',
    '',
    'A',
    '吗 đánh dấu câu hỏi có/không.',
  ],
  [
    'Đọc hiểu',
    '2',
    'Một ngày của Tiểu Minh',
    'Đọc đoạn văn rồi chọn đáp án đúng.',
    '小明每天七点起床，八点去学校。',
    '',
    'Tiểu Minh đi học lúc mấy giờ?',
    '7 giờ',
    '8 giờ',
    '9 giờ',
    '',
    'B',
    '八点去学校: 8 giờ đi học.',
  ],
  [
    'Nghe hiểu',
    '1',
    'Gọi đồ uống',
    'Nghe câu nói rồi chọn đồ uống được nhắc tới.',
    '我想喝茶。',
    '',
    'Người nói muốn uống gì?',
    'Trà',
    'Cà phê',
    'Nước',
    'Sữa',
    'A',
    '我想喝茶: Tôi muốn uống trà.',
  ],
  [
    'Chính tả',
    '1',
    'Viết câu về món ăn',
    'Nghe rồi gõ lại bằng chữ Hán.',
    '我吃米饭。',
    '',
    'Nghe và viết lại câu.',
    '',
    '',
    '',
    '',
    '',
    '我吃米饭: Tôi ăn cơm.',
  ],
  [
    'Luyện nói',
    '1',
    'Hỏi thăm',
    'Nghe câu mẫu rồi nói theo.',
    '你好吗？',
    'Nǐ hǎo ma?',
    'Nói câu hỏi thăm.',
    '',
    '',
    '',
    '',
    '',
    '你好吗: Bạn khỏe không?',
  ],
  [
    'Ghép câu',
    '2',
    'Đi học mỗi ngày',
    'Thời gian đứng trước động từ.',
    '我/每天/去/学校',
    '',
    'Xếp thành câu “Mỗi ngày tôi đến trường”.',
    '',
    '',
    '',
    '',
    '',
    '我每天去学校。',
  ],
  [
    'Pinyin và thanh điệu',
    '1',
    'Thanh điệu của ba',
    'Bā cao ngang, bá đi lên, bǎ hạ rồi lên, bà đi xuống.',
    '八/拔/把/爸',
    '',
    'Âm nào mang thanh 4?',
    'bā',
    'bá',
    'bǎ',
    'bà',
    'D',
    'bà đi xuống, là thanh 4.',
  ],
  [
    'Bộ thủ',
    '1',
    'Bộ Thủy trong 河',
    '氵 là dạng đứng của 水.',
    '',
    '',
    'Chữ 河 có bộ nào?',
    '氵',
    '亻',
    '木',
    '',
    'A',
    '河 (hé) có bộ 氵, liên quan đến nước.',
  ],
];

/// An empty form, with one filled example of every kind on a second sheet.
Uint8List buildLessonTemplate() => buildAdminWorkbook(
  [for (final column in _columns) (title: column.title, width: column.width)],
  [
    for (final (name, rows) in [
      ('Bài học', <List<String>>[]),
      ('Ví dụ', lessonSheetExamples),
    ])
      (
        name: name,
        rows: rows,
        choices: [
          (range: 'A2:A201', values: studyLessonTypes.values.toList()),
          (range: 'B2:B201', values: const ['1', '2', '3', '4', '5', '6']),
          (range: 'L2:L201', values: const ['A', 'B', 'C', 'D']),
        ],
      ),
  ],
);
