import 'dart:typed_data';

import '../../../core/network/learner_api.dart';
import 'admin_sheet.dart';

const examSheetMaxQuestions = 20;

const _maxRows = 501;

class ExamSheetResult {
  const ExamSheetResult(this.questions, this.errors);

  /// Questions in the shape the exam editor already saves.
  final List<Json> questions;

  /// One message per problem, starting with the row number shown in Excel.
  final List<String> errors;
}

typedef _Column = ({String key, String title, List<String> aliases, int width});

const List<_Column> _columns = [
  (key: 'position', title: 'Số câu', aliases: ['câu', 'stt'], width: 9),
  (key: 'kind', title: 'Phần thi', aliases: ['phần', 'loại'], width: 11),
  (key: 'prompt', title: 'Câu hỏi', aliases: ['nội dung câu hỏi'], width: 42),
  (key: 'a', title: 'Đáp án A', aliases: ['a'], width: 20),
  (key: 'b', title: 'Đáp án B', aliases: ['b'], width: 20),
  (key: 'c', title: 'Đáp án C', aliases: ['c'], width: 20),
  (key: 'd', title: 'Đáp án D', aliases: ['d'], width: 20),
  (key: 'correct', title: 'Đáp án đúng', aliases: ['đúng'], width: 14),
  (key: 'explanation', title: 'Giải thích', aliases: [], width: 42),
];

/// Reads the first sheet of an Excel file, or a CSV, into exam questions.
ExamSheetResult parseExamSheet(Uint8List bytes, String filename) {
  final filled = readAdminSheet(bytes, filename, maxRows: _maxRows);
  final header = [for (final cell in filled.first.cells) sheetLabel(cell)];
  final at = <String, int>{};
  for (final column in _columns) {
    final index = header.indexWhere(
      (label) =>
          label == sheetLabel(column.title) || column.aliases.contains(label),
    );
    if (index >= 0) at[column.key] = index;
  }
  final missing = [
    for (final column in _columns)
      if (column.key != 'position' && !at.containsKey(column.key)) column.title,
  ];
  if (missing.isNotEmpty) {
    throw AdminSheetException(
      'Thiếu cột: ${missing.join(', ')}. Hãy dùng tệp mẫu.',
    );
  }

  final questions = <Json>[];
  final errors = <String>[];
  final lines = <int, int>{};
  for (final row in filled.skip(1)) {
    String cell(String key) {
      final index = at[key];
      return index == null || index >= row.cells.length ? '' : row.cells[index];
    }

    // The template already numbers its rows, so an unused one is not an error.
    if (_columns.every(
      (column) =>
          const {'position', 'kind'}.contains(column.key) ||
          cell(column.key).isEmpty,
    )) {
      continue;
    }
    final found = <String>[];
    final number = cell('position');
    final position = number.isEmpty
        ? questions.length + 1
        : int.tryParse(number);
    if (position == null || position < 1 || position > examSheetMaxQuestions) {
      found.add('số câu phải từ 1 đến $examSheetMaxQuestions');
    } else if (lines[position] case final int line) {
      found.add('trùng số câu $position với dòng $line');
    } else {
      lines[position] = row.line;
    }
    final kind = switch (sheetLabel(cell('kind'))) {
      'nghe' || 'listening' => 'listening',
      'đọc' || 'đọc hiểu' || 'reading' => 'reading',
      _ => null,
    };
    if (kind == null) found.add('phần thi phải là Nghe hoặc Đọc');
    for (final (key, limit) in [
      ('prompt', 2000),
      ('a', 500),
      ('b', 500),
      ('c', 500),
      ('d', 500),
      ('explanation', 4000),
    ]) {
      final title = _columns.firstWhere((column) => column.key == key).title;
      final value = cell(key);
      if (value.isEmpty) found.add('thiếu $title');
      if (value.length > limit) found.add('$title dài quá $limit ký tự');
    }
    final options = [for (final key in 'abcd'.split('')) cell(key)];
    final given = options.where((option) => option.isNotEmpty).toList();
    if (given.toSet().length != given.length) {
      found.add('có hai đáp án giống nhau');
    }
    final correct = switch (cell('correct').toUpperCase()) {
      'A' || '1' => 0,
      'B' || '2' => 1,
      'C' || '3' => 2,
      'D' || '4' => 3,
      _ => null,
    };
    if (correct == null) found.add('đáp án đúng phải là A, B, C hoặc D');
    if (found.isNotEmpty) {
      errors.add('Dòng ${row.line}: ${found.join('; ')}.');
    }
    questions.add({
      'position': position ?? 0,
      'kind': kind ?? 'reading',
      'prompt': cell('prompt'),
      'options': options,
      'correct_index': correct ?? 0,
      'explanation': cell('explanation'),
      'audio_media_id': null,
    });
  }
  if (questions.isEmpty) {
    throw const AdminSheetException('Chưa có câu hỏi nào trong tệp.');
  }
  if (questions.length > examSheetMaxQuestions) {
    errors.insert(
      0,
      'Tệp có ${questions.length} câu, mỗi đề tối đa $examSheetMaxQuestions câu.',
    );
  }
  questions.sort(
    (a, b) => (a['position'] as int).compareTo(b['position'] as int),
  );
  return ExamSheetResult(questions, errors);
}

/// Keeps the audio and picture of questions the sheet leaves unchanged.
List<Json> mergeExamQuestions(List<Json> current, List<Json> imported) => [
  for (final question in imported)
    switch (current
        .where(
          (row) =>
              row['position'] == question['position'] &&
              row['kind'] == question['kind'] &&
              row['prompt'] == question['prompt'],
        )
        .firstOrNull) {
      final Json old => {
        ...question,
        'audio_media_id': old['audio_media_id'],
        if (old.containsKey('illustration'))
          'illustration': old['illustration'],
        if (old.containsKey('illustration_required'))
          'illustration_required': old['illustration_required'],
      },
      null => question,
    },
];

const _examples = [
  [
    '1',
    'Nghe',
    'Nghe và chọn: Người nói muốn uống gì?',
    '茶 (trà)',
    '咖啡 (cà phê)',
    '水 (nước)',
    '牛奶 (sữa)',
    'A',
    'Trong bài nghe, người nói: 我想喝茶。',
  ],
  [
    '11',
    'Đọc',
    '“谢谢” có nghĩa là gì?',
    'Xin chào',
    'Cảm ơn',
    'Tạm biệt',
    'Xin lỗi',
    'B',
    '谢谢 (xièxie) nghĩa là cảm ơn.',
  ],
];

/// A blank 20-question form, with filled examples on a second sheet.
Uint8List buildExamTemplate() => buildAdminWorkbook(
  [for (final column in _columns) (title: column.title, width: column.width)],
  [
    for (final (name, rows) in [
      (
        'Đề thi',
        [
          for (var number = 1; number <= examSheetMaxQuestions; number++)
            ['$number', number <= 10 ? 'Nghe' : 'Đọc'],
        ],
      ),
      ('Ví dụ', _examples),
    ])
      (
        name: name,
        rows: rows,
        choices: const [
          (range: 'B2:B21', values: ['Nghe', 'Đọc']),
          (range: 'H2:H21', values: ['A', 'B', 'C', 'D']),
        ],
      ),
  ],
);
