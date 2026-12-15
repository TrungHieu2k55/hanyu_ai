import 'dart:convert';

import '../data/greeting_content.dart';

enum GreetingStep {
  words('Học từ'),
  listening('Nghe hiểu'),
  reading('Đọc hiểu'),
  speaking('Nói lại'),
  practice('Thực hành'),
  intro('Tự giới thiệu'),
  summary('Tổng kết');

  const GreetingStep(this.label);
  final String label;
}

enum GreetingSpeaking {
  recorded('Đã ghi âm'),
  typed('Đã nhập câu'),
  skipped('Đã bỏ qua');

  const GreetingSpeaking(this.label);
  final String label;
}

enum GreetingPractice {
  sample('Đã luyện theo mẫu'),
  ai('Đã thực hành với AI');

  const GreetingPractice(this.label);
  final String label;
}

enum GreetingIntroResult {
  independent('Tự làm'),
  hinted('Có gợi ý'),
  skipped('Bỏ qua');

  const GreetingIntroResult(this.label);
  final String label;
}

class GreetingProgress {
  const GreetingProgress({
    this.step = GreetingStep.words,
    this.index = 0,
    this.answers = const {},
    this.readingAnswer,
    this.speaking,
    this.practice,
    this.introResult,
    this.introHintShown = false,
    this.introNeedsReview = false,
    this.intent,
    this.sessionId,
  });

  final GreetingStep step;
  final int index;
  final Map<int, int> answers;
  final int? readingAnswer;
  final GreetingSpeaking? speaking;
  final GreetingPractice? practice;
  final GreetingIntroResult? introResult;
  final bool introHintShown, introNeedsReview;
  final String? intent, sessionId;

  GreetingProgress update({
    GreetingStep? step,
    int? index,
    Map<int, int>? answers,
    int? readingAnswer,
    GreetingSpeaking? speaking,
    GreetingPractice? practice,
    GreetingIntroResult? introResult,
    bool? introHintShown,
    bool? introNeedsReview,
    String? intent,
    String? sessionId,
  }) => GreetingProgress(
    step: step ?? this.step,
    index: index ?? this.index,
    answers: answers ?? this.answers,
    readingAnswer: readingAnswer ?? this.readingAnswer,
    speaking: speaking ?? this.speaking,
    practice: practice ?? this.practice,
    introResult: introResult ?? this.introResult,
    introHintShown: introHintShown ?? this.introHintShown,
    introNeedsReview: introNeedsReview ?? this.introNeedsReview,
    intent: intent ?? this.intent,
    sessionId: sessionId ?? this.sessionId,
  );

  Map<String, Object?> toJson() => {
    'step': step.name,
    'index': index,
    'answers': {
      for (final entry in answers.entries) '${entry.key}': entry.value,
    },
    'readingAnswer': readingAnswer,
    'speaking': speaking?.name,
    'practice': practice?.name,
    'introResult': introResult?.name,
    'introHintShown': introHintShown,
    'introNeedsReview': introNeedsReview,
    'intent': intent,
    'sessionId': sessionId,
  };

  factory GreetingProgress.decode(String raw, {GuidedLesson? lesson}) {
    final content = lesson ?? greetingLesson;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final savedStep = GreetingStep.values.byName(json['step'] as String);
      final step = savedStep == GreetingStep.reading && content.reading == null
          ? GreetingStep.speaking
          : savedStep;
      final index = json['index'] as int;
      final answers = json['answers'] as Map<String, dynamic>;
      final lastIndex = switch (step) {
        GreetingStep.words => content.words.length - 1,
        GreetingStep.listening => content.listening.length - 1,
        _ => 0,
      };
      return GreetingProgress(
        step: step,
        index: index.clamp(0, lastIndex),
        answers: {
          for (var i = 0; i < content.listening.length; i++)
            if (answers['$i'] case final int answer
                when answer >= 0 &&
                    answer < content.listening[i].choices.length)
              i: answer,
        },
        readingAnswer: switch (json['readingAnswer']) {
          final int answer
              when answer >= 0 &&
                  answer < (content.reading?.choices.length ?? 0) =>
            answer,
          _ => null,
        },
        speaking: json['speaking'] == null
            ? null
            : GreetingSpeaking.values.byName(json['speaking'] as String),
        practice: json['practice'] == null
            ? null
            : GreetingPractice.values.byName(json['practice'] as String),
        introResult: GreetingIntroResult.values
            .where((result) => result.name == json['introResult'])
            .firstOrNull,
        introHintShown: json['introHintShown'] == true,
        introNeedsReview: json['introNeedsReview'] == true,
        intent: json['intent'] as String?,
        sessionId: json['sessionId'] as String?,
      );
    } on FormatException {
      return const GreetingProgress();
    } on ArgumentError {
      return const GreetingProgress();
    } on TypeError {
      return const GreetingProgress();
    }
  }
}
