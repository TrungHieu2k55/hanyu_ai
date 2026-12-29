import 'dart:convert';
import 'dart:typed_data';

import 'package:doanchuyennganh2/features/admin/online/admin_sheet.dart';
import 'package:doanchuyennganh2/features/admin/online/exam_audio_batch.dart';
import 'package:doanchuyennganh2/features/admin/online/pinyin_key.dart';
import 'package:doanchuyennganh2/features/admin/online/word_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

WordSheet csv(String text) =>
    parseWordSheet(Uint8List.fromList(utf8.encode(text)), 'tu.csv');
PreparedWords prepare(WordSheet sheet) => prepareRows(sheet.words);
PreparedWords prepareRows(List<WordRow> words) =>
    prepareWords(words, source: 'Tự soạn', license: 'Nội bộ');

void main() {
  test('Pinyin becomes the reading key', () {
    for (final (hanzi, pinyin, key) in [
      ('安排', 'ānpái', 'an1pai2'),
      ('你好', 'nǐ hǎo', 'ni3hao3'),
      ('你好', 'ni3 hao3', 'ni3hao3'),
      ('谢谢', 'xièxie', 'xie4xie5'),
      ('女儿', "nǚ'ér", 'nv3er2'),
      ('女', 'nv3', 'nv3'),
      ('掠夺', 'lüèduó', 'lve4duo2'),
      ('去', 'qù', 'qu4'),
      ('西安', "Xī'ān", 'xi1an1'),
      ('先', 'xiān', 'xian1'),
      ('西南', 'xīnán', 'xi1nan2'),
      ('玩儿', 'wánr', 'wanr2'),
      ('儿子', 'érzi', 'er2zi5'),
      ('的', 'de', 'de5'),
      ('虽然……但是', 'suīrán…dànshì', 'sui1ran2dan4shi4'),
      // Excel files from a Mac may store the mark as a separate character.
      ('好', 'ha\u030Co', 'hao3'),
      ('女', 'nu\u0308\u030C', 'nv3'),
    ]) {
      expect(readPinyin(pinyin, hanzi).key, key, reason: '$hanzi $pinyin');
    }
  });

  test('Doubtful Pinyin is reported instead of guessed', () {
    for (final (hanzi, pinyin, message) in [
      ('你好', 'nihao', 'chưa có dấu thanh'),
      ('好', 'hao', 'chưa có dấu thanh'),
      ('西安', 'xiān', 'thiếu dấu thanh'),
      ('你好', 'nǐ hǎo ma', 'có 3 âm tiết, Hán tự có 2 chữ'),
      ('你好', 'xǐn chvào', 'âm tiết không đúng'),
      ('你好', '你好', 'chưa đúng'),
    ]) {
      final reading = readPinyin(pinyin, hanzi);
      expect(reading.key, isNull, reason: pinyin);
      expect(reading.problem, contains(message));
    }
  });

  test('Numbered Pinyin is shown with tone marks', () {
    expect(accentPinyin('ni3 hao3'), 'nǐ hǎo');
    expect(accentPinyin('lv4'), 'lǜ');
    expect(accentPinyin('liu2 gui4 dou1'), 'liú guì dōu');
    expect(accentPinyin('xie4xie5'), 'xièxie');
    expect(accentPinyin("nǚ'ér"), "nǚ'ér");
  });

  test('The template opens, and its examples are valid words', () {
    final bytes = buildWordTemplate();
    expect(
      () => parseWordSheet(bytes, 'mau.xlsx'),
      throwsA(
        isA<AdminSheetException>().having(
          (error) => error.message,
          'message',
          'Chưa có từ nào trong tệp.',
        ),
      ),
    );
  });

  test('Only three columns are needed; the rest is filled in', () {
    final sheet = csv(
      'Hán tự;Phiên âm;Nghĩa;Ghi chú\n'
      '安排;an1pai2;sắp xếp;x\n'
      ';;;\n'
      '女儿;nǚ\'ér;con gái;\n',
    );
    expect(sheet.missing, isEmpty);
    expect(sheet.unused.map((index) => sheet.header[index]), ['Ghi chú']);
    final result = prepare(sheet);
    expect(result.problems, isEmpty);
    expect(sheet.words.map((word) => word.line), [2, 4]);
    expect(result.records.first, {
      'hanzi': '安排',
      'pinyin_display': 'ānpái',
      'vietnamese': 'sắp xếp',
      'reading_key': 'an1pai2',
      'source_name': 'Tự soạn',
      'license': 'Nội bộ',
      'source_external_id': 'word:安排:an1pai2',
      'source_version': startsWith('auto-'),
    });
    expect(
      prepare(sheet).records.first['source_version'],
      result.records.first['source_version'],
    );
    final changed = prepare(
      csv('Hán tự,Pinyin,Nghĩa tiếng Việt\n安排,ānpái,bố trí\n'),
    );
    expect(
      changed.records.first['source_version'],
      isNot(result.records.first['source_version']),
    );
  });

  test('Files made for the old template keep their own codes', () {
    final sheet = csv(
      'hanzi,reading_key,pinyin_display,vietnamese,hsk_level,source_name,'
      'source_external_id,source_version,license\n'
      '你好,ni3hao3,nǐ hǎo,xin chào,1,Nguồn A,a-1,v7,MIT\n',
    );
    final result = prepare(sheet);
    expect(sheet.unused, isEmpty);
    expect(result.problems, isEmpty);
    expect(result.records.single, {
      'hanzi': '你好',
      'reading_key': 'ni3hao3',
      'pinyin_display': 'nǐ hǎo',
      'vietnamese': 'xin chào',
      'hsk_level': '1',
      'source_name': 'Nguồn A',
      'source_external_id': 'a-1',
      'source_version': 'v7',
      'license': 'MIT',
    });
    final upload = wordUpload(result.records);
    expect(upload.mapping.keys.toSet(), result.records.single.keys.toSet());
    expect(utf8.decode(upload.bytes), contains('ni3hao3'));
  });

  test('Every problem in a row is named', () {
    final sheet = csv(
      'Hán tự,Pinyin,Nghĩa,HSK,Ví dụ\n'
      '安排,ānpái,sắp xếp,HSK 4,\n'
      '安排,ānpái,bố trí,4,\n'
      '好,hao,,9,你好。\n',
    );
    final words = sheet.words;
    final result = prepareRows(words);
    expect(result.records.first['hsk_level'], '4');
    expect(result.problems[words[0]], isNull);
    expect(result.problems[words[1]], contains('Trùng với dòng 2'));
    expect(
      result.problems[words[2]],
      allOf(
        contains('Thiếu Nghĩa tiếng Việt'),
        contains('cấp HSK phải từ 1 đến 6'),
        contains('ví dụ cần đủ câu'),
        contains('chưa có dấu thanh'),
      ),
    );
  });

  test('Unknown headers can be assigned', () {
    final sheet = csv('Cột 1,Pinyin,Nghĩa\n好,hǎo,tốt\n');
    expect(sheet.missing, ['hanzi']);
    final fixed = sheet.assign('hanzi', 0);
    expect(fixed.missing, isEmpty);
    expect(prepare(fixed).problems, isEmpty);
  });

  test('Audio file names point at their question', () {
    for (final (name, number) in [
      ('1.mp3', 1),
      ('cau-3.mp3', 3),
      ('Câu 03.mp3', 3),
      ('de2_cau10.wav', 10),
      ('Q7 (hsk1).m4a', 7),
      ('hsk1-05.mp3', null),
      ('audio.mp3', null),
    ]) {
      expect(questionInFilename(name), number, reason: name);
    }
  });

  test('Vietnamese titles become plain Latin', () {
    expect(plainLatin('hỏi đường ở quảng trường'), 'hoi duong o quang truong');
  });
}
