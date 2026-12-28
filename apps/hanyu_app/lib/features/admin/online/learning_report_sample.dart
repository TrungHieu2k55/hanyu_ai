import '../../../core/network/learner_api.dart';

/// Invented figures that show what a full report looks like. They never leave
/// this screen, and the page labels them, so real totals stay untouched.
Json sampleLearningReport(int days, DateTime today) {
  final end = DateTime.utc(today.year, today.month, today.day);
  String text(DateTime day) => day.toIso8601String().split('T').first;
  DateTime before(int count) => end.subtract(Duration(days: count));
  final reviews = days * 62;
  final steps = [
    for (final (label, share, percent) in [
      ('1', 34, 61),
      ('2', 26, 70),
      ('3', 18, 79),
      ('4-5', 14, 86),
      ('6+', 8, 91),
    ])
      {'label': label, 'reviews': reviews * share ~/ 100, 'percent': percent},
  ];
  Json word(String hanzi, String pinyin, String meaning, int wrong) => {
    'entry_id': hanzi,
    'hanzi': hanzi,
    'pinyin': pinyin,
    'vietnamese': meaning,
    'total': 50,
    'wrong': wrong,
    'percent': wrong * 2,
  };
  Json question(int position, String prompt, int wrong) => {
    'question_id': '$position',
    'prompt': prompt,
    'position': position,
    'test_title': 'Đề thi mẫu',
    'total': 20,
    'wrong': wrong,
    'percent': wrong * 5,
  };
  return {
    'from': text(before(days - 1)),
    'to': text(end),
    'learners': {
      'total': 64,
      'new': switch (days) {
        7 => 5,
        30 => 14,
        _ => 31,
      },
      'active': switch (days) {
        7 => 29,
        30 => 41,
        _ => 52,
      },
    },
    'daily': [
      for (var i = days - 1; i >= 0; i--)
        {
          'day': text(before(i)),
          // Busier on some weekdays, and slowly growing.
          'active':
              7 +
              const [3, 5, 4, 6, 2, 0, 1][before(i).weekday - 1] +
              (days - i) * 6 ~/ days +
              i * 7 % 3,
        },
    ],
    'returning': {
      'week': {'eligible': 58, 'percent': 47},
      'month': {'eligible': 39, 'percent': 28},
    },
    'recall': {
      'reviews': reviews,
      'percent': 72,
      'previous_percent': 67,
      'steps': steps,
    },
    'exams': {
      'takers': 22,
      'compared': 14,
      'improved': 11,
      'first_average': 52.5,
      'latest_average': 67.0,
    },
    'words': [
      word('影响', 'yǐngxiǎng', 'ảnh hưởng', 27),
      word('经验', 'jīngyàn', 'kinh nghiệm', 23),
      word('安排', 'ānpái', 'sắp xếp', 20),
      word('按时', 'ànshí', 'đúng giờ', 16),
    ],
    'questions': [
      question(14, '他今天为什么没来上班？', 15),
      question(8, '男的打算怎么去机场？', 12),
      question(17, '根据这段话，可以知道什么？', 11),
    ],
  };
}
