import 'dart:convert';
import 'dart:io';

import 'package:doanchuyennganh2/features/exam/data/local_exam_packages.dart';
import 'package:doanchuyennganh2/features/exam/domain/local_exam.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run tool/export_dev_exams.dart <output.json>');
    exitCode = 64;
    return;
  }
  final exams = [
    for (final pack in localExamPackages)
      {
        'level': pack.targetLevel,
        'version': pack.version,
        'questions': [
          for (final (index, question) in pack.questions.indexed)
            {
              'position': index + 1,
              'kind': question.section.name,
              'prompt': question.prompt,
              'options': question.choices,
              'correct_index': question.correct,
              'explanation': question.explanation,
              'audio_file': question.section == ExamSection.listening
                  ? devExamAudioAsset(question).split('/').last
                  : null,
            },
        ],
      },
  ];
  File(args.single)
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(exams));
}
