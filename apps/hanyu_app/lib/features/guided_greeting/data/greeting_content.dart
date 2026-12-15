import '../../vocabulary_path/data/local_path_content.dart';
import '../../vocabulary_path/domain/path_models.dart';

const greetingTitle = 'Chào hỏi và làm quen';

final greetingWords = ['你好', '我', '你', '名字', '再见']
    .map(
      (hanzi) => localPathLessons[firstLocalPathLessonId]!.words.firstWhere(
        (word) => word.hanzi == hanzi,
      ),
    )
    .toList(growable: false);

typedef GreetingLine = ({
  String hanzi,
  String pinyin,
  String meaning,
  String audio,
});

const introduction = (
  hanzi: '你好，我叫小明。',
  pinyin: 'Nǐ hǎo, wǒ jiào Xiǎomíng.',
  meaning: 'Xin chào, mình tên là Tiểu Minh.',
  audio: 'greeting-listen-1.wav',
);
const farewell = (
  hanzi: '小明，再见！',
  pinyin: 'Xiǎomíng, zàijiàn!',
  meaning: 'Tạm biệt Tiểu Minh!',
  audio: 'greeting-listen-2.wav',
);
const opening = (
  hanzi: '你好！你叫什么名字？',
  pinyin: 'Nǐ hǎo! Nǐ jiào shénme míngzi?',
  meaning: 'Xin chào! Bạn tên gì?',
  audio: 'greeting-role-opening.wav',
);
const reply = (
  hanzi: '你好！很高兴认识你。',
  pinyin: 'Nǐ hǎo! Hěn gāoxìng rènshi nǐ.',
  meaning: 'Xin chào! Rất vui được gặp bạn.',
  audio: 'greeting-role-reply.wav',
);

const greetingListening = [
  (
    line: introduction,
    prompt: 'Người nói tên gì?',
    choices: ['Tiểu Vũ', 'Tiểu Minh', 'A Linh'],
    answer: 1,
    review: ['我', '名字'],
  ),
  (
    line: farewell,
    prompt: 'Người nói đang làm gì?',
    choices: ['Nói lời tạm biệt', 'Hỏi tên', 'Cảm ơn'],
    answer: 0,
    review: ['再见'],
  ),
];

// Check the lesson's sentence pattern. The learner's name is never saved.
bool matchesGreetingIntroduction(String input) {
  final statement = input.trim().replaceFirst(
    RegExp(r'^(?:你好|您好)[，,！!。\s]*'),
    '',
  );
  final match = RegExp(
    r'^(?:我叫|我的名字是)\s*([\p{L}\p{M}]+(?:[ ·’\x27-][\p{L}\p{M}]+)*)[。.!！]?$',
    unicode: true,
  ).firstMatch(statement);
  final name = match?.group(1);
  return name != null &&
      name.length <= 40 &&
      !RegExp(r'什么|怎么|哪位').hasMatch(name);
}

GreetingLine wordExample(PathWord word) => switch (word.hanzi) {
  '你好' || '我' => introduction,
  '你' || '名字' => opening,
  _ => farewell,
};

typedef GuidedListening = ({
  GreetingLine line,
  String prompt,
  List<String> choices,
  int answer,
  List<String> review,
});

typedef GuidedReading = ({
  String passage,
  String prompt,
  List<String> choices,
  int answer,
  List<String> review,
});

class GuidedLesson {
  const GuidedLesson({
    required this.id,
    required this.title,
    required this.shortTitle,
    required this.objective,
    required this.words,
    required this.example,
    required this.pattern,
    required this.listening,
    required this.sample,
    required this.opening,
    required this.reply,
    required this.task,
    required this.taskQuestion,
    required this.checkAnswer,
    required this.review,
    this.recap,
    this.reading,
  });

  final String id, title, shortTitle, objective, pattern, task, taskQuestion;
  final String? recap;
  final GuidedReading? reading;
  final List<PathWord> words;
  final GreetingLine Function(PathWord) example;
  final List<GuidedListening> listening;
  final GreetingLine sample, opening, reply;
  final bool Function(String) checkAnswer;
  final List<String> review;
}

final greetingLesson = GuidedLesson(
  id: 'greetings',
  title: greetingTitle,
  shortTitle: 'Chào hỏi',
  objective: 'Chào và giới thiệu tên trong một cuộc gặp ngắn.',
  words: greetingWords,
  example: wordExample,
  pattern: 'Mẫu giới thiệu tên · 我叫 + tên',
  listening: greetingListening,
  sample: introduction,
  opening: opening,
  reply: reply,
  task: 'Gặp một người bạn mới. Hãy viết một câu giới thiệu tên bằng tiếng Trung.',
  taskQuestion: '你叫什么名字？',
  checkAnswer: matchesGreetingIntroduction,
  review: const ['我', '名字'],
);

GreetingLine _line(String hanzi, String pinyin, String meaning) =>
    (hanzi: hanzi, pinyin: pinyin, meaning: meaning, audio: '');

final _familyDad = _line('这是我爸爸。', 'Zhè shì wǒ bàba.', 'Đây là bố mình.');
final _familyMom = _line('这是我妈妈。', 'Zhè shì wǒ māma.', 'Đây là mẹ mình.');
final _familyBrother = _line(
  '这是我哥哥。',
  'Zhè shì wǒ gēge.',
  'Đây là anh trai mình.',
);
final _familySister = _line(
  '这是我姐姐。',
  'Zhè shì wǒ jiějie.',
  'Đây là chị gái mình.',
);
final _familyHome = _line('我在家。', 'Wǒ zài jiā.', 'Mình đang ở nhà.');
final _today = _line(
  '今天下午三点见。',
  'Jīntiān xiàwǔ sān diǎn jiàn.',
  'Gặp lúc ba giờ chiều nay nhé.',
);
final _tomorrow = _line('我们明天见。', 'Wǒmen míngtiān jiàn.', 'Ngày mai gặp nhé.');
final _now = _line('现在几点？', 'Xiànzài jǐ diǎn?', 'Bây giờ mấy giờ?');
final _timeAnswer = _line(
  '明天下午三点见。',
  'Míngtiān xiàwǔ sān diǎn jiàn.',
  'Mai gặp lúc ba giờ chiều nhé.',
);
final _rice = _line('我想吃米饭。', 'Wǒ xiǎng chī mǐfàn.', 'Mình muốn ăn cơm.');
final _tea = _line('我想喝茶。', 'Wǒ xiǎng hē chá.', 'Mình muốn uống trà.');
final _water = _line('我想喝水。', 'Wǒ xiǎng hē shuǐ.', 'Mình muốn uống nước.');

List<PathWord> _words(String id, List<String> focus) {
  final words = localPathLessons[id]!.words;
  return [
    for (final hanzi in focus) words.firstWhere((word) => word.hanzi == hanzi),
  ];
}

bool Function(String) _acceptPattern(RegExp pattern) => (input) {
  final normalized = input.replaceAll(RegExp(r'\s+'), '');
  return pattern.hasMatch(normalized);
};

final guidedHsk1Lessons = <GuidedLesson>[
  greetingLesson,
  GuidedLesson(
    id: 'family',
    title: 'Gia đình',
    shortTitle: 'Gia đình',
    objective: 'Giới thiệu một người thân bằng mẫu 这是我…',
    recap: 'Bài trước: 我叫小明。 Hôm nay, dùng lại 我 để giới thiệu người thân.',
    words: _words('sample-family', ['爸爸', '妈妈', '哥哥', '姐姐', '家']),
    example: (word) => switch (word.hanzi) {
      '爸爸' => _familyDad,
      '妈妈' => _familyMom,
      '哥哥' => _familyBrother,
      '姐姐' => _familySister,
      _ => _familyHome,
    },
    pattern: 'Mẫu giới thiệu người thân · 这是我 + người thân',
    listening: [
      (
        line: _familyDad,
        prompt: 'Người nói giới thiệu ai?',
        choices: ['Bố', 'Mẹ', 'Chị gái'],
        answer: 0,
        review: ['爸爸'],
      ),
      (
        line: _familySister,
        prompt: 'Người được nhắc đến là ai?',
        choices: ['Mẹ', 'Anh trai', 'Chị gái'],
        answer: 2,
        review: ['姐姐'],
      ),
    ],
    sample: _familyMom,
    opening: _line('这是谁？', 'Zhè shì shéi?', 'Đây là ai?'),
    reply: _line('你好！', 'Nǐ hǎo!', 'Xin chào!'),
    task: 'Một người bạn hỏi về bức ảnh gia đình. Hãy giới thiệu một người thân bằng tiếng Trung.',
    taskQuestion: '这是谁？',
    checkAnswer: _acceptPattern(
      RegExp(r'^(?:你好[，,！!]?)?这是我(?:的)?(?:爸爸|妈妈|哥哥|姐姐|弟弟|妹妹)[。.!！]?$'),
    ),
    review: const ['爸爸', '妈妈'],
  ),
  GuidedLesson(
    id: 'time',
    title: 'Ngày và giờ',
    shortTitle: 'Ngày và giờ',
    objective: 'Hẹn gặp một người vào giờ cụ thể.',
    recap: 'Bài trước: 这是我妈妈。 Hôm nay, hẹn giờ gặp mẹ hoặc một người bạn.',
    words: _words('sample-time', ['今天', '明天', '下午', '现在', '点']),
    example: (word) => switch (word.hanzi) {
      '明天' => _tomorrow,
      '现在' => _now,
      '点' => _timeAnswer,
      _ => _today,
    },
    pattern: 'Mẫu hẹn giờ · 明天 + buổi + số giờ + 点见',
    listening: [
      (
        line: _today,
        prompt: 'Hai người hẹn gặp vào lúc nào?',
        choices: ['Ba giờ chiều nay', 'Ba giờ sáng mai', 'Tám giờ tối nay'],
        answer: 0,
        review: ['今天', '下午', '点'],
      ),
      (
        line: _tomorrow,
        prompt: 'Hai người hẹn gặp ngày nào?',
        choices: ['Hôm nay', 'Ngày mai', 'Hôm qua'],
        answer: 1,
        review: ['明天'],
      ),
    ],
    sample: _timeAnswer,
    opening: _line(
      '明天几点见？',
      'Míngtiān jǐ diǎn jiàn?',
      'Ngày mai gặp lúc mấy giờ?',
    ),
    reply: _line('好，明天见！', 'Hǎo, míngtiān jiàn!', 'Được, hẹn gặp ngày mai!'),
    task: 'Một người bạn hỏi giờ gặp ngày mai. Hãy hẹn một giờ cụ thể bằng tiếng Trung.',
    taskQuestion: '明天几点见？',
    checkAnswer: _acceptPattern(
      RegExp(
        r'^(?:我们)?(?:明天)?(?:上午|下午|晚上|早上|中午)?(?:十[一二]?|[一二两三四五六七八九])点(?:半)?见[。.!！]?$',
      ),
    ),
    review: const ['明天', '点'],
  ),
  GuidedLesson(
    id: 'food',
    title: 'Ăn uống',
    shortTitle: 'Ăn uống',
    objective: 'Gọi món hoặc đồ uống trong một quán ăn.',
    recap: 'Bài trước: 明天下午三点见。 Khi đến quán đúng hẹn, mình gọi món bằng 我想…',
    words: _words('sample-food', ['吃', '喝', '水', '茶', '米饭']),
    example: (word) => switch (word.hanzi) {
      '茶' => _tea,
      '水' => _water,
      '喝' => _tea,
      _ => _rice,
    },
    pattern: 'Mẫu gọi món · 我想吃 + món ăn / 我想喝 + đồ uống',
    listening: [
      (
        line: _rice,
        prompt: 'Người nói muốn ăn gì?',
        choices: ['Cơm', 'Trứng', 'Trái cây'],
        answer: 0,
        review: ['吃', '米饭'],
      ),
      (
        line: _tea,
        prompt: 'Người nói muốn uống gì?',
        choices: ['Nước', 'Trà', 'Sữa'],
        answer: 1,
        review: ['喝', '茶'],
      ),
    ],
    sample: _tea,
    opening: _line(
      '你想吃什么？你想喝什么？',
      'Nǐ xiǎng chī shénme? Nǐ xiǎng hē shénme?',
      'Bạn muốn ăn gì? Bạn muốn uống gì?',
    ),
    reply: _line('好的。', 'Hǎo de.', 'Vâng, được ạ.'),
    task: 'Ở quán ăn, hãy viết một câu gọi món hoặc đồ uống bằng tiếng Trung.',
    taskQuestion: '你想吃什么？你想喝什么？',
    checkAnswer: _acceptPattern(
      RegExp(
        r'^(?:我想|我要)(?:吃(?:米饭|水果|鸡蛋|肉|菜)|喝(?:水|茶|牛奶))(?:[，,](?:谢谢))?[。.!！]?$',
      ),
    ),
    review: const ['吃', '喝'],
  ),
];
