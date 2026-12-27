import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:xml/xml.dart';

import '../../../core/network/learner_api.dart';

const examSheetMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const examSheetMaxBytes = 5 * 1024 * 1024;
const examSheetMaxQuestions = 20;

const _maxExpandedBytes = 25 * 1024 * 1024;
const _maxRows = 500;

/// The file itself cannot be used, as opposed to a problem in one of its rows.
class ExamSheetException implements Exception {
  const ExamSheetException(this.message);
  final String message;
}

class ExamSheetResult {
  const ExamSheetResult(this.questions, this.errors);

  /// Questions in the shape the exam editor already saves.
  final List<Json> questions;

  /// One message per problem, starting with the row number shown in Excel.
  final List<String> errors;
}

typedef _Row = ({int line, List<String> cells});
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
  if (bytes.length > examSheetMaxBytes) {
    throw const ExamSheetException('Tệp lớn hơn 5 MB.');
  }
  final name = filename.toLowerCase();
  final List<_Row> rows;
  try {
    if (name.endsWith('.xlsx')) {
      rows = _xlsxRows(bytes);
    } else if (name.endsWith('.csv')) {
      rows = _csvRows(bytes);
    } else {
      throw const ExamSheetException('Chọn tệp Excel .xlsx hoặc CSV.');
    }
  } on ExamSheetException {
    rethrow;
  } catch (_) {
    throw const ExamSheetException(
      'Không đọc được tệp. Mở bằng Excel, lưu lại dạng .xlsx rồi thử lại.',
    );
  }
  return _questions(rows);
}

ExamSheetResult _questions(List<_Row> rows) {
  final filled = rows
      .where((row) => row.cells.any((cell) => cell.isNotEmpty))
      .toList();
  if (filled.isEmpty) throw const ExamSheetException('Trang tính đang trống.');
  final header = [for (final cell in filled.first.cells) _label(cell)];
  final at = <String, int>{};
  for (final column in _columns) {
    final index = header.indexWhere(
      (label) =>
          label == _label(column.title) || column.aliases.contains(label),
    );
    if (index >= 0) at[column.key] = index;
  }
  final missing = [
    for (final column in _columns)
      if (column.key != 'position' && !at.containsKey(column.key)) column.title,
  ];
  if (missing.isNotEmpty) {
    throw ExamSheetException(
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
    final kind = switch (_label(cell('kind'))) {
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
    throw const ExamSheetException('Chưa có câu hỏi nào trong tệp.');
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

String _label(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'[\s*]+'), ' ').trim();

List<_Row> _csvRows(Uint8List bytes) {
  final text = utf8
      .decode(bytes)
      .replaceFirst('\uFEFF', '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  // Excel writes semicolons on computers that use a decimal comma.
  final first = text.split('\n').first;
  final semicolon = ';'.allMatches(first).length > ','.allMatches(first).length;
  final rows = CsvToListConverter(
    eol: '\n',
    fieldDelimiter: semicolon ? ';' : ',',
    shouldParseNumbers: false,
  ).convert(text);
  if (rows.length > _maxRows) {
    throw const ExamSheetException('Tệp có quá nhiều dòng.');
  }
  return [
    for (final (index, row) in rows.indexed)
      (line: index + 1, cells: [for (final cell in row) '$cell'.trim()]),
  ];
}

List<_Row> _xlsxRows(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  if (archive.files.fold<int>(0, (total, file) => total + file.size) >
      _maxExpandedBytes) {
    throw const ExamSheetException('Tệp có quá nhiều dữ liệu.');
  }
  XmlDocument? part(String path) {
    final file = archive.findFile(path);
    return file == null
        ? null
        : XmlDocument.parse(utf8.decode(file.readBytes()!));
  }

  final sheet = part('xl/workbook.xml')!
      .findAllElements('sheet', namespace: '*')
      .firstWhere((element) => element.getAttribute('state') == null);
  final id = sheet.attributes
      .firstWhere((attribute) => attribute.name.local == 'id')
      .value;
  final target = part('xl/_rels/workbook.xml.rels')!
      .findAllElements('Relationship', namespace: '*')
      .firstWhere((element) => element.getAttribute('Id') == id)
      .getAttribute('Target')!;
  final document = part(
    target.startsWith('/') ? target.substring(1) : 'xl/$target',
  )!;
  final shared = [
    for (final item
        in part('xl/sharedStrings.xml')
                ?.findAllElements('si', namespace: '*') ??
            const <XmlElement>[])
      _text(item),
  ];

  final rows = <_Row>[];
  var line = 0;
  for (final row in document.findAllElements('row', namespace: '*')) {
    line = int.tryParse(row.getAttribute('r') ?? '') ?? line + 1;
    final cells = <String>[];
    for (final cell in row.findElements('c', namespace: '*')) {
      final column = _columnOf(cell.getAttribute('r')) ?? cells.length;
      // Anything this far right is not part of the form.
      if (column >= 64) continue;
      while (cells.length <= column) {
        cells.add('');
      }
      final value =
          cell.getElement('v', namespace: '*')?.innerText.trim() ?? '';
      cells[column] = switch (cell.getAttribute('t')) {
        's' => value.isEmpty ? '' : shared[int.parse(value)],
        'inlineStr' => _text(cell.getElement('is', namespace: '*')!),
        'str' || 'b' || 'e' => value,
        _ => _number(value),
      }.trim();
    }
    if (cells.every((cell) => cell.isEmpty)) continue;
    rows.add((line: line, cells: cells));
    if (rows.length > _maxRows) {
      throw const ExamSheetException('Tệp có quá nhiều dòng.');
    }
  }
  return rows;
}

/// Joins rich text runs and skips phonetic guides, which Excel stores beside
/// the Chinese text rather than inside it.
String _text(XmlElement item) => item
    .findAllElements('t', namespace: '*')
    .where((node) => (node.parent as XmlElement?)?.name.local != 'rPh')
    .map((node) => node.innerText)
    .join();

String _number(String value) {
  final number = double.tryParse(value);
  return number != null &&
          number == number.roundToDouble() &&
          number.abs() < 1e15
      ? number.toInt().toString()
      : value;
}

int? _columnOf(String? reference) {
  final letters = RegExp(r'^[A-Z]+').stringMatch(reference ?? '');
  if (letters == null) return null;
  return letters.codeUnits.fold<int>(0, (sum, unit) => sum * 26 + unit - 64) -
      1;
}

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
Uint8List buildExamTemplate() {
  final archive = Archive();
  void add(String path, String content) => archive.addFile(
    ArchiveFile.string(
      path,
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n$content',
    ),
  );
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const package =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  const sheetType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml';

  String sheet(List<List<String>> rows) {
    final body = StringBuffer();
    for (final (index, row) in [
      [for (final column in _columns) column.title],
      ...rows,
    ].indexed) {
      final line = index + 1;
      body.write('<row r="$line">');
      for (var column = 0; column < _columns.length; column++) {
        final text = column < row.length ? row[column] : '';
        final cell = 'r="${String.fromCharCode(65 + column)}$line"';
        final style = index == 0 ? 1 : 2;
        body.write(
          text.isEmpty
              ? '<c $cell s="$style"/>'
              : '<c $cell s="$style" t="inlineStr"><is>'
                    '<t xml:space="preserve">'
                    '${const HtmlEscape(HtmlEscapeMode.element).convert(text)}'
                    '</t></is></c>',
        );
      }
      body.write('</row>');
    }
    final widths = [
      for (final (index, column) in _columns.indexed)
        '<col min="${index + 1}" max="${index + 1}" '
            'width="${column.width}" customWidth="1"/>',
    ].join();
    return '<worksheet xmlns="$main"><sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews><cols>$widths</cols>'
        '<sheetData>$body</sheetData><dataValidations count="2">'
        '<dataValidation type="list" allowBlank="1" showErrorMessage="1" sqref="B2:B21">'
        '<formula1>"Nghe,Đọc"</formula1></dataValidation>'
        '<dataValidation type="list" allowBlank="1" showErrorMessage="1" sqref="H2:H21">'
        '<formula1>"A,B,C,D"</formula1></dataValidation>'
        '</dataValidations></worksheet>';
  }

  add(
    '[Content_Types].xml',
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$sheetType.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$sheetType.worksheet+xml"/>'
        '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="$sheetType.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$sheetType.styles+xml"/></Types>',
  );
  add(
    '_rels/.rels',
    '<Relationships xmlns="$package"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<workbook xmlns="$main" xmlns:r="$rel"><sheets>'
        '<sheet name="Đề thi" sheetId="1" r:id="rId1"/>'
        '<sheet name="Ví dụ" sheetId="2" r:id="rId2"/></sheets></workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<Relationships xmlns="$package">'
        '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="$rel/worksheet" Target="worksheets/sheet2.xml"/>'
        '<Relationship Id="rId3" Type="$rel/styles" Target="styles.xml"/></Relationships>',
  );
  // Text format (49) stops Excel from turning answers such as 3-4 into dates.
  add(
    'xl/styles.xml',
    '<styleSheet xmlns="$main"><fonts count="2">'
        '<font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts>'
        '<fills count="3"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF006E78"/></patternFill></fill></fills>'
        '<borders count="1"><border/></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
        '<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1">'
        '<alignment vertical="top" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
  );
  add(
    'xl/worksheets/sheet1.xml',
    sheet([
      for (var number = 1; number <= examSheetMaxQuestions; number++)
        ['$number', number <= 10 ? 'Nghe' : 'Đọc'],
    ]),
  );
  add('xl/worksheets/sheet2.xml', sheet(_examples));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
