import 'dart:convert';

import 'path_models.dart';

enum LessonMistakeKind {
  listening('Nghe chọn chữ'),
  meaning('Đoán nghĩa'),
  hanzi('Nhập Hán tự'),
  pinyin('Nhập Pinyin'),
  fill('Điền từ'),
  matching('Ghép cặp'),
  image('Nhìn hình đoán từ'),
  sentence('Ghép câu');

  const LessonMistakeKind(this.label);
  final String label;
}

class LessonMistake {
  const LessonMistake({
    required this.kind,
    required this.word,
    required this.options,
    required this.chosen,
    required this.correct,
    required this.at,
    this.resolved = false,
    this.revisionKey,
  });

  factory LessonMistake.fromJson(Map<String, dynamic> data) => LessonMistake(
    kind: LessonMistakeKind.values.byName(data['kind'] as String),
    word: PathWord.fromJson(data['word'] as Map<String, dynamic>),
    options: List<String>.from(data['options'] as List),
    chosen: data['chosen'] as String,
    correct: data['correct'] as String,
    at: DateTime.parse(data['at'] as String),
    resolved: data['resolved'] == true,
    revisionKey: data['lesson_revision'] as String?,
  );

  final LessonMistakeKind kind;
  final PathWord word;
  final List<String> options;
  final String chosen, correct;
  final DateTime at;
  final bool resolved;
  final String? revisionKey;

  String get key => jsonEncode([
    kind.name,
    word.id,
    word.hanzi,
    correct,
    if (revisionKey != null) revisionKey,
  ]);

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (revisionKey != null) 'lesson_revision': revisionKey,
    'word': word.toJson(),
    'options': options,
    'chosen': chosen,
    'correct': correct,
    'at': at.toIso8601String(),
    'resolved': resolved,
  };
}
