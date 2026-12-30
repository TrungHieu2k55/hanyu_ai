import 'dart:typed_data';

import '../../../core/network/learner_api.dart';
import '../../exam/hsk3/exam.dart';
import 'admin_sheet.dart';

const _titles = [
  'STT',
  'HSK',
  'Chế độ',
  'Kỹ năng',
  'Phần',
  'Bài nghe / đoạn đọc',
  'Câu hỏi',
  'A',
  'B',
  'C',
  'D',
  'Đáp án / bài mẫu',
  'Số chữ tối thiểu',
];
const _widths = [8, 8, 18, 12, 10, 52, 42, 22, 22, 22, 22, 40, 18];
String hskMode(bool quick) => quick ? 'Luyện nhanh' : 'Thi mô phỏng';

List<({int skill, int part, int min})> hskLayout(int level, bool quick) {
  final f = quick ? sprint : formats[level - 1];
  final written = quick ? <Item>[] : writing(level);
  return [
    for (int s = 0; s < f.parts.length; s++)
      for (int i = 0; i < f.count(s); i++)
        (skill: s, part: f.part(s, i), min: s == 2 ? written[i].minChars : 0),
  ];
}

Uint8List hskTemplate(int level, bool quick, {List<Json>? filled}) {
  final layout = hskLayout(level, quick);
  List<String> row(int i) {
    final slot = layout[i];
    final q = filled?[i];
    final options = List<String>.from(q?['options'] ?? []);
    final key = q == null
        ? ''
        : slot.skill == 2
        ? q['key'] as String
        : String.fromCharCode(65 + options.indexOf(q['key']));
    return [
      '${i + 1}',
      '$level',
      hskMode(quick),
      skills[slot.skill],
      '${slot.part}',
      q?['passage'] ?? '',
      q?['prompt'] ?? '',
      ...options,
      ...List.filled(4 - options.length, ''),
      key,
      '${slot.min}',
    ];
  }

  return buildAdminWorkbook(
    [
      for (int i = 0; i < _titles.length; i++)
        (title: _titles[i], width: _widths[i]),
    ],
    [
      (
        name: 'HSK $level',
        rows: [for (int i = 0; i < layout.length; i++) row(i)],
        choices: [
          (
            range: 'L2:L${layout.where((e) => e.skill != 2).length + 1}',
            values: ['A', 'B', 'C', 'D'],
          ),
        ],
      ),
      (
        name: 'Ví dụ',
        rows: [
          [
            '1',
            '$level',
            hskMode(quick),
            'Nghe',
            '1',
            '我要买苹果。',
            '他要买什么？',
            '苹果',
            '香蕉',
            '茶',
            '',
            'A',
            '0',
          ],
          [
            '2',
            '$level',
            hskMode(quick),
            'Đọc',
            '1',
            '小李在学校。',
            '小李在哪儿？',
            '家',
            '学校',
            '',
            '',
            'B',
            '0',
          ],
          if (!quick && level > 1)
            [
              '3',
              '$level',
              hskMode(quick),
              'Viết',
              '1',
              '',
              '我想喝（shuǐ）。',
              '',
              '',
              '',
              '',
              '水',
              '0',
            ],
          if (!quick && level > 2)
            [
              '4',
              '$level',
              hskMode(quick),
              'Viết',
              '2',
              '',
              '请用“希望”造句。',
              '',
              '',
              '',
              '',
              '我希望明天不下雨。',
              '1',
            ],
        ],
        choices: <SheetChoice>[],
      ),
    ],
  );
}

List<Json> readHskSheet(Uint8List bytes, String name, int level, bool quick) {
  final rows = readAdminSheet(bytes, name, maxRows: 150);
  final layout = hskLayout(level, quick);
  if (rows.first.cells.join('|') != _titles.join('|')) {
    throw const AdminSheetException(
      'Sai tiêu đề cột. Dùng mẫu HSK 3.0 đúng cấp và chế độ.',
    );
  }
  if (rows.length - 1 != layout.length) {
    throw AdminSheetException(
      'Cần ${layout.length} câu, tệp có ${rows.length - 1}.',
    );
  }
  final questions = <Json>[];
  final seen = <(int, String, String)>{};
  final errors = <String>[];
  for (var i = 0; i < layout.length; i++) {
    final row = rows[i + 1], slot = layout[i];
    final cells = row.cells;
    String at(int c) => c < cells.length ? cells[c].trim() : '';
    void error(String msg) => errors.add('Dòng ${row.line} · $msg');
    final passage = at(5), prompt = at(6), key = at(11);
    if (at(0) != '${i + 1}' ||
        at(1) != '$level' ||
        at(2) != hskMode(quick) ||
        at(3) != skills[slot.skill] ||
        at(4) != '${slot.part}' ||
        at(12) != '${slot.min}') {
      error(
        'Cần HSK $level, ${hskMode(quick)}, câu ${i + 1}, ${skills[slot.skill]} phần ${slot.part}, tối thiểu ${slot.min} chữ.',
      );
    }
    if (slot.skill == 0 && passage.isEmpty) {
      error('Thiếu lời thoại tiếng Trung ở cột F.');
    }
    if (prompt.isEmpty) error('Thiếu câu hỏi.');
    if (passage.length > 6000 || prompt.length > 2200 || key.length > 1200) {
      error('Quá dài. Giới hạn F/G/L là 6000/2200/1200 ký tự.');
    }
    if (!seen.add((slot.skill, passage, prompt))) {
      error('Trùng đoạn và câu hỏi.');
    }
    final opts = [
      for (var c = 7; c <= 10; c++)
        if (at(c).isNotEmpty) at(c),
    ];
    String answer = key;
    if (slot.skill == 2) {
      if (opts.isNotEmpty || key.isEmpty) {
        error('Viết cần đáp án hoặc bài mẫu ở L, để trống A–D.');
      }
    } else {
      if (opts.length < 2 ||
          opts.toSet().length != opts.length ||
          opts.any((x) => x.length > 1200) ||
          at(7).isEmpty ||
          at(8).isEmpty ||
          at(9).isEmpty && at(10).isNotEmpty) {
        error('Cần 2–4 lựa chọn khác nhau, liên tiếp từ A, tối đa 1200 ký tự.');
      }
      final k = ['A', 'B', 'C', 'D'].indexOf(key.toUpperCase());
      if (k < 0 || k >= opts.length) {
        error('Đáp án phải là chữ cái ứng với lựa chọn đã điền.');
      } else {
        answer = opts[k];
      }
    }
    questions.add({
      'skill': slot.skill,
      'part': slot.part,
      'passage': passage,
      'prompt': prompt,
      'options': opts,
      'key': answer,
      'minimum': slot.min,
    });
  }
  if (errors.isNotEmpty) {
    throw AdminSheetException(
      '${errors.length} lỗi.\n${errors.take(8).join("\n")}',
    );
  }
  return questions;
}
