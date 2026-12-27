import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';

import 'admin_sheet.dart';
import 'pinyin_key.dart';

const wordSheetMaxRows = 1000;

typedef WordField = ({
  String key,
  String title,
  List<String> aliases,
  int width,
  int limit,
});

/// Columns of the template, in order. Older files with the technical names in
/// [key] are still read.
const List<WordField> wordFields = [
  (
    key: 'hanzi',
    title: 'Hán tự',
    aliases: ['chữ hán', 'hán ngữ', 'từ', 'từ vựng', 'chinese', '汉字', '词语'],
    width: 14,
    limit: 100,
  ),
  (
    key: 'pinyin_display',
    title: 'Pinyin',
    aliases: ['phiên âm', 'pinyin có dấu', 'cách đọc', '拼音'],
    width: 16,
    limit: 300,
  ),
  (
    key: 'vietnamese',
    title: 'Nghĩa tiếng Việt',
    aliases: ['nghĩa', 'nghĩa việt', 'dịch nghĩa', 'tiếng việt', 'vietnamese'],
    width: 28,
    limit: 1000,
  ),
  (
    key: 'hsk_level',
    title: 'Cấp HSK',
    aliases: ['hsk', 'cấp', 'cấp độ', 'level'],
    width: 10,
    limit: 20,
  ),
  (
    key: 'part_of_speech',
    title: 'Từ loại',
    aliases: ['loại từ', '词性'],
    width: 13,
    limit: 100,
  ),
  (
    key: 'example_hanzi',
    title: 'Ví dụ',
    aliases: ['câu ví dụ', 'ví dụ hán tự', '例句'],
    width: 30,
    limit: 500,
  ),
  (
    key: 'example_pinyin',
    title: 'Pinyin ví dụ',
    aliases: ['pinyin câu ví dụ', 'phiên âm ví dụ'],
    width: 34,
    limit: 1000,
  ),
  (
    key: 'example_vietnamese',
    title: 'Nghĩa ví dụ',
    aliases: ['nghĩa câu ví dụ', 'dịch ví dụ'],
    width: 34,
    limit: 1000,
  ),
  (key: 'topic', title: 'Chủ đề', aliases: ['chủ điểm'], width: 16, limit: 100),
  (key: 'radical', title: 'Bộ thủ', aliases: ['bộ'], width: 10, limit: 100),
  (
    key: 'structure',
    title: 'Cấu tạo',
    aliases: ['cấu trúc chữ'],
    width: 18,
    limit: 300,
  ),
];

/// Read when a file has them, never asked for.
const _extraFields = [
  'reading_key',
  'sense_id',
  'source_name',
  'source_external_id',
  'source_version',
  'license',
  'image_media_id',
  'image_alt',
  'image_source',
];
const _required = ['hanzi', 'pinyin_display', 'vietnamese'];
const _examples = ['example_hanzi', 'example_pinyin', 'example_vietnamese'];

String wordFieldTitle(String key) =>
    wordFields.firstWhere((field) => field.key == key).title;

/// One word, with the row number people see in Excel.
class WordRow {
  const WordRow(this.line, this.values);
  final int line;
  final Map<String, String> values;
  String operator [](String key) => values[key] ?? '';
}

/// The table of a file and which of its columns holds what.
class WordSheet {
  const WordSheet(this.header, this.rows, this.at);
  final List<String> header;
  final List<SheetRow> rows;
  final Map<String, int> at;

  /// Needed columns that were not recognised by their header.
  List<String> get missing => [
    for (final key in _required)
      if (!at.containsKey(key)) key,
  ];

  /// Columns nobody claimed: the choices for [missing], otherwise left out.
  List<int> get unused => [
    for (var index = 0; index < header.length; index++)
      if (header[index].isNotEmpty && !at.containsValue(index)) index,
  ];

  WordSheet assign(String key, int column) =>
      WordSheet(header, rows, {...at, key: column});

  List<WordRow> get words => [
    for (final row in rows)
      if (at.values.any(
        (index) => index < row.cells.length && row.cells[index].isNotEmpty,
      ))
        WordRow(row.line, {
          for (final entry in at.entries)
            entry.key: entry.value < row.cells.length
                ? row.cells[entry.value].trim()
                : '',
        }),
  ];
}

WordSheet parseWordSheet(Uint8List bytes, String filename) {
  final rows = readAdminSheet(bytes, filename, maxRows: wordSheetMaxRows + 1);
  final sheet = wordSheet(rows.first.cells, rows.skip(1).toList());
  if (sheet.rows.isEmpty) {
    throw const AdminSheetException('Chưa có từ nào trong tệp.');
  }
  return sheet;
}

WordSheet wordSheet(
  List<String> header,
  List<SheetRow> rows, [
  Map<String, String> known = const {},
]) {
  final labels = [for (final cell in header) sheetLabel(cell)];
  final at = <String, int>{};
  void claim(String key, bool Function(int index) matches) {
    if (at.containsKey(key)) return;
    for (var index = 0; index < header.length; index++) {
      if (!at.containsValue(index) && matches(index)) {
        at[key] = index;
        return;
      }
    }
  }

  for (final entry in known.entries) {
    claim(entry.value, (index) => header[index] == entry.key);
  }
  for (final field in wordFields) {
    claim(
      field.key,
      (index) =>
          labels[index] == field.key ||
          labels[index] == sheetLabel(field.title),
    );
  }
  for (final key in _extraFields) {
    claim(key, (index) => labels[index] == key);
  }
  for (final field in wordFields) {
    claim(field.key, (index) => field.aliases.contains(labels[index]));
  }
  return WordSheet(header, rows, at);
}

const _autoId = 'word:';
const _autoVersion = 'auto-';

/// The code of a word whose source has none. The import service also looks up
/// words by it, so the prefix must stay the same there.
String automaticWordId(String hanzi, String reading) {
  final id = '$_autoId$hanzi:$reading';
  return id.length <= 200 ? id : '$_autoId${sha256.convert(utf8.encode(id))}';
}

/// Rows ready to send, and what is wrong with the ones that are not.
typedef PreparedWords = ({
  List<Map<String, String>> records,
  Map<WordRow, String> problems,
});

/// Fills in everything the dictionary needs that people should not have to
/// know about: the reading key, the word's identity and its version.
PreparedWords prepareWords(
  List<WordRow> words, {
  required String source,
  required String license,
}) {
  final records = <Map<String, String>>[];
  final problems = <WordRow, String>{};
  final seen = <String, int>{};
  for (final word in words) {
    final found = <String>[];
    final record = {
      for (final entry in word.values.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value,
    };
    for (final key in _required) {
      if (word[key].isEmpty) found.add('thiếu ${wordFieldTitle(key)}');
    }
    for (final field in wordFields) {
      if (word[field.key].length > field.limit) {
        found.add('${field.title} dài quá ${field.limit} ký tự');
      }
    }
    if (word['hsk_level'].isNotEmpty) {
      final level = RegExp(r'^(?:hsk|cấp)?\s*([1-6])$')
          .firstMatch(word['hsk_level'].toLowerCase())?[1];
      if (level == null) {
        found.add('cấp HSK phải từ 1 đến 6');
      } else {
        record['hsk_level'] = level;
      }
    }
    final example = _examples.where((key) => word[key].isNotEmpty).length;
    if (example > 0 && example < _examples.length) {
      found.add('ví dụ cần đủ câu, Pinyin và nghĩa');
    }
    if (word['pinyin_display'].isNotEmpty && word['hanzi'].isNotEmpty) {
      record['pinyin_display'] = accentPinyin(word['pinyin_display']);
      final given = word['reading_key'];
      final reading = given.isEmpty
          ? readPinyin(word['pinyin_display'], word['hanzi'])
          : (key: normalReading(given), problem: 'cách đọc dạng số chưa đúng');
      if (reading.key case final String key) {
        record['reading_key'] = key;
      } else {
        found.add(reading.problem!);
      }
    }
    if (word['source_name'].isEmpty) record['source_name'] = source.trim();
    if (word['license'].isEmpty) record['license'] = license.trim();
    if (found.isEmpty) {
      if (!word['source_external_id'].startsWith(_autoId) &&
          word['source_external_id'].isNotEmpty) {
        // The file has its own codes, so it also decides what is a duplicate.
      } else {
        final id = automaticWordId(word['hanzi'], record['reading_key']!);
        record['source_external_id'] = id;
        if (seen[id] case final int line) {
          found.add('trùng với dòng $line, hãy gộp nghĩa vào một dòng');
        } else {
          seen[id] = word.line;
        }
      }
      if (word['source_version'].isEmpty ||
          word['source_version'].startsWith(_autoVersion)) {
        // Same content keeps its version, so importing a file twice is harmless.
        record.remove('source_version');
        final keys = record.keys.toList()..sort();
        final digest = sha256.convert(
          utf8.encode(
            jsonEncode([
              for (final key in keys) [key, record[key]],
            ]),
          ),
        );
        record['source_version'] =
            '$_autoVersion${digest.toString().substring(0, 16)}';
      }
    }
    if (found.isNotEmpty) {
      final message = found.join('; ');
      problems[word] = '${message[0].toUpperCase()}${message.substring(1)}.';
    }
    records.add(record);
  }
  return (records: records, problems: problems);
}

/// The reading key as the server stores it, or null when it is not one.
String? normalReading(String value) {
  final key = value
      .toLowerCase()
      .replaceAll('u:', 'v')
      .replaceAll('ü', 'v')
      .replaceAll(RegExp(r'\s+'), '');
  return RegExp(r'^(?:[a-z]+[1-5])+$').hasMatch(key) ? key : null;
}

/// The table the import service reads, and the column mapping to go with it.
({Uint8List bytes, Map<String, String> mapping}) wordUpload(
  List<Map<String, String>> records,
) {
  final columns = [
    for (final key in [
      for (final field in wordFields) field.key,
      ..._extraFields,
    ])
      if (records.any((record) => record.containsKey(key))) key,
  ];
  final csv = const ListToCsvConverter().convert([
    columns,
    for (final record in records)
      [for (final key in columns) record[key] ?? ''],
  ]);
  return (
    bytes: utf8.encode(csv),
    mapping: {for (final key in columns) key: key},
  );
}

/// A blank form, with filled examples on a second sheet.
Uint8List buildWordTemplate() => buildAdminWorkbook(
  [for (final field in wordFields) (title: field.title, width: field.width)],
  [
    for (final (name, rows) in [
      ('Từ vựng', const <List<String>>[]),
      (
        'Ví dụ',
        const [
          [
            '安排',
            'ānpái',
            'sắp xếp',
            '4',
            'động từ',
            '我安排了会议。',
            'Wǒ ānpái le huìyì.',
            'Tôi đã sắp xếp cuộc họp.',
            'Công việc',
            '扌',
            'Trái – phải',
          ],
          ['女儿', "nǚ'ér", 'con gái', '1', 'danh từ'],
          ['谢谢', 'xie4xie5', 'cảm ơn', '1'],
        ],
      ),
    ])
      (
        name: name,
        rows: rows,
        choices: const [
          (
            range: 'D2:D${wordSheetMaxRows + 1}',
            values: ['1', '2', '3', '4', '5', '6'],
          ),
        ],
      ),
  ],
);
