import 'dart:math';

import 'bank.dart';

const skills = ['Nghe', 'Đọc', 'Viết'];

// Paper-based timing including answer transfer. Excludes personal details.
class Format {
  final List<List<int>> parts;
  final List<int> minutes;
  final int transfer;
  const Format(this.parts, this.minutes, this.transfer);
  int get total => minutes.reduce((a, b) => a + b);
  int count(int s) => parts[s].reduce((a, b) => a + b);
  int part(int s, int index) {
    for (var p = 0; p < parts[s].length; p++) {
      index -= parts[s][p];
      if (index < 0) return p + 1;
    }
    throw RangeError('Outside section');
  }
}

const formats = [
  Format(
    [
      [5, 5, 5, 5],
      [5, 5, 5, 5],
    ],
    [15, 20],
    3,
  ),
  Format(
    [
      [5, 10, 10],
      [5, 5, 10, 5],
      [5, 5],
    ],
    [20, 25, 10],
    3,
  ),
  Format(
    [
      [10, 10, 10],
      [10, 10, 10],
      [5, 5],
    ],
    [28, 30, 20],
    5,
  ),
  Format(
    [
      [14, 18],
      [10, 15, 7],
      [5, 1],
    ],
    [25, 30, 25],
    5,
  ),
  Format(
    [
      [19, 16],
      [10, 10, 15],
      [1, 1],
    ],
    [30, 35, 40],
    5,
  ),
  Format(
    [
      [8, 20, 12],
      [10, 10, 20],
      [1, 1],
    ],
    [35, 40, 45],
    5,
  ),
];
const sprint = Format(
  [
    [10],
    [10],
  ],
  [15],
  0,
);

class Item {
  final int skill, part;
  final String passage, prompt, key;
  final List<String> options;
  final int minChars;
  const Item(
    this.skill,
    this.part,
    this.passage,
    this.prompt,
    this.key,
    this.options, [
    this.minChars = 0,
  ]);
  factory Item.fromJson(Map<String, dynamic> q) => Item(
    q['skill'],
    q['part'],
    q['passage'],
    q['prompt'],
    q['key'] ?? '',
    List<String>.from(q['options']),
    q['minimum'],
  );
  Map<String, dynamic> toJson() => {
    'skill': skill,
    'part': part,
    'passage': passage,
    'prompt': prompt,
    'key': key,
    'options': options,
    'minimum': minChars,
  };
  bool get open => minChars > 0;
  String get text => [passage, prompt].where((x) => x.isNotEmpty).join('\n');
}

int hanCount(String value) => RegExp(r'[一-鿿]').allMatches(value).length;

List<Item> writing(int level) {
  Item fill(int part, String text, String key) =>
      Item(2, part, '', text, key, []);
  Item essay(int part, String text, int n, String guide) =>
      Item(2, part, '', text, guide, [], n);
  Item sentence(String word, String sample) =>
      essay(level == 3 ? 2 : 1, '看图，用指定的词造句。\n$word', 1, sample);
  return switch (level) {
    1 => [],
    2 => [
      fill(1, 'Chép lại chữ Hán · 山', '山'),
      fill(1, 'Chép lại chữ Hán · 水', '水'),
      fill(1, 'Chép lại chữ Hán · 手', '手'),
      fill(1, 'Chép lại chữ Hán · 月', '月'),
      fill(1, 'Chép lại chữ Hán · 门', '门'),
      fill(2, '我想喝（shuǐ）。', '水'),
      fill(2, '他是我的朋（you）。', '友'),
      fill(2, '今天是星（qī）一。', '期'),
      fill(2, '她喜欢看（shū）。', '书'),
      fill(2, '我的家在北（jīng）。', '京'),
    ],
    3 => [
      fill(1, '这条（lù）很长。', '路'),
      fill(1, '请把窗户（guān）上。', '关'),
      fill(1, '他在图书（guǎn）工作。', '馆'),
      fill(1, '请再说一（biàn）。', '遍'),
      fill(1, '姐姐比我（gāo）。', '高'),
      sentence('🏊 游泳', '他每天都去游泳。'),
      sentence('🎁 礼物', '这是妈妈送给我的礼物。'),
      sentence('🌧️ 下雨', '外面正在下雨。'),
      sentence('🚲 骑', '我骑自行车去学校。'),
      sentence('🍜 面条', '他正在吃面条。'),
    ],
    4 => [
      sentence('🧳 收拾', '她在收拾行李。'),
      sentence('🏆 获得', '他获得了比赛的第一名。'),
      sentence('🚦 等待', '行人正在等待绿灯。'),
      sentence('📸 拍照', '游客在湖边拍照。'),
      sentence('🎹 练习', '她正在练习弹钢琴。'),
      essay(
        2,
        '请介绍一次你帮助别人的经历，写出事情的经过和感受。',
        80,
        'Nêu hoàn cảnh, hành động cụ thể, kết quả và cảm xúc.',
      ),
    ],
    5 => [
      essay(
        1,
        '请根据四幅图写一个完整的故事。\n🚴‍♀️🌳 → 🐶🩹 → 🏥👩‍⚕️ → 🏡🐕',
        100,
        'Kết nối bốn cảnh thành câu chuyện có nguyên nhân, diễn biến và kết thúc.',
      ),
      essay(
        2,
        '有人喜欢独自学习，有人喜欢和同伴一起学习。请结合自己的经历，谈谈你更适合哪种方式。',
        200,
        'So sánh hai cách học, nêu lựa chọn và minh họa bằng trải nghiệm.',
      ),
    ],
    _ => [
      essay(
        1,
        '社区计划举办旧书交换活动。请写一则招募志愿者的启事，说明活动时间、地点、工作内容、报名条件和联系方式。',
        150,
        'Thông báo cần có tiêu đề, thời gian, địa điểm, nhiệm vụ, điều kiện và cách đăng ký. Dùng thông tin giả định.',
      ),
      essay(
        2,
        '在算法推荐日益普及的今天，人们获取信息的视野是扩大了还是缩小了？请结合具体事例阐述你的观点。',
        300,
        'Nêu luận điểm, đưa dẫn chứng, xem xét ý kiến đối lập và kết luận.',
      ),
    ],
  };
}

List<Item> makePaper(int level, bool quick, int seed) {
  final random = Random(seed);
  final out = <Item>[];
  for (var s = 0; s < 2; s++) {
    final pool = <Item>[];
    for (final row in (s == 0 ? listening : reading)[level - 1].trim().split(
      '\n',
    )) {
      final fields = row.trim().split('|');
      if (row.startsWith('↕')) {
        final clauses = row.substring(1).trim().split('/')..shuffle(random);
        const labels = 'ABC';
        final correct = row
            .substring(1)
            .trim()
            .split('/')
            .map((x) => labels[clauses.indexOf(x)])
            .join();
        fields.clear();
        fields.add(
          'Sắp xếp đoạn văn\n${[for (int i = 0; i < 3; i++) "${labels[i]}  ${clauses[i]}"].join("\n")}',
        );
        fields.add(
          [
            correct,
            ...(['ABC', 'ACB', 'BAC', 'BCA', 'CAB', 'CBA']
                  ..remove(correct)
                  ..shuffle(random))
                .take(3),
          ].join(' '),
        );
      }
      final passage = fields.length.isOdd ? fields.removeAt(0) : '';
      for (int i = 0; i < fields.length; i += 2) {
        final opts = fields[i + 1].split(' ');
        final key = opts.first;
        pool.add(
          Item(
            s,
            quick ? 1 : formats[level - 1].part(s, pool.length),
            passage,
            fields[i],
            key,
            opts..shuffle(random),
          ),
        );
      }
    }
    if (quick) pool.shuffle(random);
    out.addAll(quick ? pool.take(10) : pool);
  }
  if (!quick) out.addAll(writing(level));
  return out;
}

class Attempt {
  final int level, seed, start;
  final bool quick;
  final String? paperTitle, ticket, submitKey;
  final List<Item>? snapshot;
  late final List<Item> items = snapshot ?? makePaper(level, quick, seed);
  bool get pending => end != null && ticket != null && items.first.key.isEmpty;
  void applyKeys(List<String> keys) {
    if (keys.length != items.length || keys.any((k) => k.isEmpty)) {
      throw const FormatException();
    }
    for (int i = 0; i < keys.length; i++) {
      final q = items[i];
      items[i] = Item(
        q.skill,
        q.part,
        q.passage,
        q.prompt,
        keys[i],
        q.options,
        q.minChars,
      );
    }
  }

  Format get format => quick ? sprint : formats[level - 1];
  late final List<String> answers = List.filled(items.length, '');
  final Map<String, int> marks = {};
  final Map<String, String> feedback = {};
  int index = 0, stage = 0, earlySeconds = 0;
  int? end;
  Attempt(
    this.level,
    this.quick,
    this.start,
    this.seed, {
    this.paperTitle,
    this.snapshot,
    this.ticket,
    this.submitKey,
  });
  String get title => paperTitle == null
      ? 'HSK $level · ${quick ? "Luyện nhanh" : "Thi mô phỏng"}'
      : 'HSK $level · ${quick ? "Luyện nhanh" : "Thi mô phỏng"} · $paperTitle';
  int left(int now) =>
      format.minutes.take(stage + 1).fold<int>(0, (a, b) => a + b * 60) -
      earlySeconds -
      ((now - start) ~/ 1000);
  bool transfer(int now) =>
      !quick && stage == 0 && left(now) <= format.transfer * 60;
  List<int> indices(int s) => [
    for (int i = 0; i < items.length; i++)
      if (items[i].skill == s) i,
  ];
  List<int> get current =>
      quick ? List.generate(items.length, (i) => i) : indices(stage);
  bool advance(int now, {bool early = false}) {
    if (end != null) return false;
    if (early) earlySeconds += max(0, left(now));
    bool changed = false;
    while (left(now) <= 0) {
      changed = true;
      if (stage == format.minutes.length - 1) {
        end = min(now, start + (format.total * 60 - earlySeconds) * 1000);
        break;
      }
      stage++;
      index = current.first;
    }
    return changed;
  }

  double? credit(int i) {
    if (answers[i].trim().isEmpty) return 0;
    if (!items[i].open) return answers[i].trim() == items[i].key ? 1 : 0;
    return marks['$i'] == null ? null : marks['$i']! / 100;
  }

  int? score(int s) {
    final ids = indices(s);
    if (ids.any((i) => credit(i) == null)) return null;
    return (100 * ids.fold<double>(0, (v, i) => v + credit(i)!) / ids.length)
        .round();
  }

  int get maxScore => quick ? 100 : format.parts.length * 100;
  int? get total {
    if (pending) return null;
    if (quick) {
      return indices(0)
              .followedBy(indices(1))
              .where((i) => credit(i) == 1)
              .length *
          5;
    }
    int t = 0;
    for (int s = 0; s < format.parts.length; s++) {
      final n = score(s);
      if (n == null) return null;
      t += n;
    }
    return t;
  }

  Map<String, dynamic> json() => {
    'level': level,
    'quick': quick,
    'seed': seed,
    if (ticket != null) ...{
      'ticket': ticket,
      'paperTitle': paperTitle,
      'submitKey': submitKey,
    },
    'snapshot': items.map((q) => q.toJson()).toList(),
    'start': start,
    'answers': answers,
    'index': index,
    'stage': stage,
    'early': earlySeconds,
    'end': end,
    'marks': marks,
    'feedback': feedback,
  };
  factory Attempt.read(Map<String, dynamic> m) {
    final a = Attempt(
      m['level'],
      m['quick'],
      m['start'],
      m['seed'],
      ticket: m['ticket'],
      paperTitle: m['paperTitle'],
      submitKey: m['submitKey'],
      snapshot: (m['snapshot'] as List?)?.map((q) => Item.fromJson(q)).toList(),
    );
    a.answers.setAll(0, List<String>.from(m['answers']));
    a.index = m['index'];
    a.stage = m['stage'];
    a.earlySeconds = m['early'];
    a.end = m['end'];
    a.marks.addAll(Map<String, int>.from(m['marks']));
    a.feedback.addAll(Map<String, String>.from(m['feedback']));
    return a;
  }
}
