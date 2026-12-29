import 'dart:io';

import 'package:doanchuyennganh2/features/admin/online/exam_audio_batch.dart';
import 'package:doanchuyennganh2/features/admin/online/exam_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final hanzi = RegExp(r'[\u4e00-\u9fff]');
  final vietnamese = RegExp(
    '[ăđơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]',
  );

  for (var level = 1; level <= 6; level++) {
    test('the HSK $level paper imports with Chinese questions and audio', () {
      final folder = '../../content/hsk_exams/de_thi/hsk$level';
      final name = 'de-hsk$level.xlsx';
      final sheet = parseExamSheet(
        File('$folder/$name').readAsBytesSync(),
        name,
      );
      expect(sheet.errors, isEmpty);
      expect(sheet.questions, hasLength(20));
      for (final question in sheet.questions) {
        for (final text in [
          question['prompt'] as String,
          ...question['options'] as List<String>,
        ]) {
          expect(
            text.contains(hanzi) || RegExp(r'^[ABC ]+$').hasMatch(text),
            isTrue,
            reason: text,
          );
          expect(
            text.toLowerCase().contains(vietnamese),
            isFalse,
            reason: text,
          );
        }
      }
      final listening = {
        for (final question in sheet.questions)
          if (question['kind'] == 'listening') question['position'],
      };
      final audio = {
        for (final file in Directory(folder).listSync())
          if (file.path.endsWith('.mp3'))
            questionInFilename(file.uri.pathSegments.last),
      };
      expect(audio, listening);
    });
  }
}
