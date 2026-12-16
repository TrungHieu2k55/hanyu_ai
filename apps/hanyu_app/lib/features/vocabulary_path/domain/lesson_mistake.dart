import 'dart:convert';

import 'path_models.dart';

enum LessonMistakeKind {
  listening('Nghe chọn chữ'),
  meaning('Đoán nghĩa');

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
  });

  factory LessonMistake.fromJson(Map<String, dynamic> data) => LessonMistake(
    kind: LessonMistakeKind.values.byName(data['kind'] as String),
    word: PathWord.fromJson(data['word'] as Map<String, dynamic>),
    options: List<String>.from(data['options'] as List),
    chosen: data['chosen'] as String,
    correct: data['correct'] as String,
    at: DateTime.parse(data['at'] as String),
  );

  final LessonMistakeKind kind;
  final PathWord word;
  final List<String> options;
  final String chosen, correct;
  final DateTime at;

  String get key => jsonEncode([kind.name, word.id, word.hanzi, correct]);

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'word': {
      'entry_id': word.id,
      'hanzi': word.hanzi,
      'pinyin': word.pinyin,
      'vietnamese': word.meaning,
      'example_hanzi': word.example,
      'example_vietnamese': word.translation,
    },
    'options': options,
    'chosen': chosen,
    'correct': correct,
    'at': at.toIso8601String(),
  };
}
