import '../../vocabulary_path/data/local_path_content.dart';
import '../../vocabulary_path/domain/path_models.dart';
import 'greeting_content.dart';

GreetingLine _line(String hanzi, String pinyin, String meaning) =>
    (hanzi: hanzi, pinyin: pinyin, meaning: meaning, audio: '');

List<PathWord> _words(List<String> focus) {
  final words = localPathLessons['sample-work-study']!.words;
  return [
    for (final hanzi in focus) words.firstWhere((word) => word.hanzi == hanzi),
  ];
}

bool Function(String) _check(RegExp pattern) =>
    (input) => pattern.hasMatch(input.replaceAll(RegExp(r'\s+'), ''));

final _deadline = _line(
  '请按时提交报名材料。',
  'Qǐng ànshí tíjiāo bàomíng cáiliào.',
  'Hãy nộp hồ sơ đăng ký đúng hạn.',
);
final _material = _line(
  '我会在周五之前提交报名材料。',
  'Wǒ huì zài zhōuwǔ zhīqián tíjiāo bàomíng cáiliào.',
  'Mình sẽ nộp hồ sơ đăng ký trước thứ Sáu.',
);
final _reference = _line(
  '填写表格时，可以参考这份说明。',
  'Tiánxiě biǎogé shí, kěyǐ cānkǎo zhè fèn shuōmíng.',
  'Khi điền biểu mẫu, có thể tham khảo hướng dẫn này.',
);
final _participate = _line(
  '我想参与这个研究项目。',
  'Wǒ xiǎng cānyù zhège yánjiū xiàngmù.',
  'Mình muốn tham gia dự án nghiên cứu này.',
);
final _test = _line(
  '新功能通过了测试。',
  'Xīn gōngnéng tōngguò le cèshì.',
  'Tính năng mới đã vượt qua thử nghiệm.',
);
final _operate = _line(
  '请先学习如何操作设备。',
  'Qǐng xiān xuéxí rúhé cāozuò shèbèi.',
  'Hãy học cách vận hành thiết bị trước.',
);
final _product = _line(
  '这款产品下个月上市。',
  'Zhè kuǎn chǎnpǐn xià ge yuè shàngshì.',
  'Sản phẩm này sẽ ra mắt vào tháng sau.',
);
final _report = _line(
  '我们已经完成了测试，但是还没有解决这个问题。',
  'Wǒmen yǐjīng wánchéng le cèshì, dànshì hái méiyǒu jiějué zhège wèntí.',
  'Nhóm mình đã thử nghiệm xong, nhưng vẫn chưa giải quyết được vấn đề này.',
);

final guidedHsk4Lessons = <GuidedLesson>[
  GuidedLesson(
    id: 'hsk4-project-application',
    title: 'Chuẩn bị hồ sơ dự án',
    shortTitle: 'Chuẩn bị hồ sơ dự án',
    objective: 'Đọc thông báo tuyển thành viên và xác nhận hạn gửi hồ sơ.',
    words: _words(['按时', '材料', '参考', '参与']),
    example: (word) => switch (word.hanzi) {
      '材料' => _material,
      '参考' => _reference,
      '参与' => _participate,
      _ => _deadline,
    },
    pattern: 'Xác nhận thời hạn · 我会在…之前提交…',
    listening: [
      (
        line: _deadline,
        prompt: 'Người nghe được nhắc làm gì?',
        choices: [
          'Nộp hồ sơ đúng hạn',
          'Đổi lịch phỏng vấn',
          'Viết báo cáo thử nghiệm',
        ],
        answer: 0,
        review: ['按时', '材料'],
      ),
      (
        line: _reference,
        prompt: 'Khi điền biểu mẫu có thể tham khảo gì?',
        choices: ['Kết quả thử nghiệm', 'Bản hướng dẫn', 'Danh sách thiết bị'],
        answer: 1,
        review: ['参考'],
      ),
    ],
    reading: (
      passage: '学校正在招募研究项目的成员。想参与的同学需要填写报名表，并在周五之前提交报名材料。填写报名表时，可以参考网站上的说明。收到材料后，老师会通知面试时间。',
      prompt: 'Sau khi nhận hồ sơ, giáo viên sẽ làm gì?',
      choices: [
        'Thông báo thời gian phỏng vấn',
        'Gửi kết quả thử nghiệm',
        'Công bố điểm cuối kỳ',
      ],
      answer: 0,
      review: ['材料', '参与'],
    ),
    sample: _material,
    opening: _line(
      '你什么时候能提交报名材料？',
      'Nǐ shénme shíhou néng tíjiāo bàomíng cáiliào?',
      'Khi nào bạn có thể nộp hồ sơ đăng ký?',
    ),
    reply: _line(
      '好的，收到材料后我会联系你。',
      'Hǎo de, shōudào cáiliào hòu wǒ huì liánxì nǐ.',
      'Được, sau khi nhận hồ sơ mình sẽ liên hệ bạn.',
    ),
    task: 'Hãy xác nhận bạn sẽ nộp hồ sơ đăng ký trước thứ Sáu bằng mẫu câu đã học.',
    taskQuestion: '请确认你什么时候提交报名材料。',
    checkAnswer: _check(
      RegExp(r'^我(?:会|将)(?:在)?(?:周五|星期五)(?:之前|前)(?:提交|交)(?:报名)?材料[。.!！]?$'),
    ),
    review: const ['按时', '材料'],
  ),
  GuidedLesson(
    id: 'hsk4-test-report',
    title: 'Báo cáo thử nghiệm',
    shortTitle: 'Báo cáo thử nghiệm',
    objective: 'Tóm tắt điều đã hoàn thành và vấn đề còn mở khi thử sản phẩm.',
    recap: 'Sau khi gửi hồ sơ và vào nhóm ở bài trước, bạn tham gia thử sản phẩm của dự án.',
    words: _words(['操作', '测试', '产品', '按时']),
    example: (word) => switch (word.hanzi) {
      '操作' => _operate,
      '产品' => _product,
      '按时' => _line(
        '请按时提交测试报告。',
        'Qǐng ànshí tíjiāo cèshì bàogào.',
        'Hãy nộp báo cáo thử nghiệm đúng hạn.',
      ),
      _ => _test,
    },
    pattern: 'Báo tiến độ · 已经…，但是还没有…',
    listening: [
      (
        line: _test,
        prompt: 'Kết quả của tính năng mới là gì?',
        choices: [
          'Chưa được thử',
          'Đã vượt qua thử nghiệm',
          'Đã ngừng phát triển',
        ],
        answer: 1,
        review: ['测试'],
      ),
      (
        line: _operate,
        prompt: 'Việc cần học trước là gì?',
        choices: [
          'Cách vận hành thiết bị',
          'Cách viết hồ sơ',
          'Cách bán sản phẩm',
        ],
        answer: 0,
        review: ['操作'],
      ),
    ],
    reading: (
      passage:
          '本周，项目组完成了产品的第一次测试。大多数功能可以正常使用，但是有些同学不知道怎样操作设备。下周我们会更新操作说明，再安排一次测试。',
      prompt: 'Sau khi cập nhật hướng dẫn, nhóm sẽ làm gì?',
      choices: [
        'Ra mắt sản phẩm ngay',
        'Hủy dự án',
        'Tổ chức thêm một lần thử nghiệm',
      ],
      answer: 2,
      review: ['操作', '测试'],
    ),
    sample: _report,
    opening: _line(
      '测试完成了吗？问题解决了吗？',
      'Cèshì wánchéng le ma? Wèntí jiějué le ma?',
      'Thử nghiệm đã xong chưa? Vấn đề đã được giải quyết chưa?',
    ),
    reply: _line(
      '明白了，我们下周再测试一次。',
      'Míngbai le, wǒmen xià zhōu zài cèshì yí cì.',
      'Mình hiểu rồi, tuần sau chúng ta thử lại một lần.',
    ),
    task: 'Dùng mẫu đã học để báo rằng nhóm đã thử nghiệm xong và vấn đề vẫn chưa được giải quyết.',
    taskQuestion: '请汇报测试结果和还没解决的问题。',
    checkAnswer: _check(
      RegExp(
        r'^我们已经完成(?:了)?测试[，,。]?(?:但是|但)(?:(?:还没|还没有)解决(?:这个)?问题|(?:这个)?问题(?:还没|还没有)解决)[。.!！]?$',
      ),
    ),
    review: const ['测试', '产品'],
  ),
];

final guidedCourses = {1: guidedHsk1Lessons, 4: guidedHsk4Lessons};
