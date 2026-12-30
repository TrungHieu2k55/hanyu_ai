import 'dart:async';

import 'progress_sync.dart';

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/learner_api.dart';
import '../../../core/theme/app_theme.dart';
import 'exam.dart';

const green = AppTheme.jade;
const pale = Color(0xffe6f4f1);
const titleStyle = TextStyle(
  fontWeight: FontWeight.w700,
  fontSize: 19,
  color: AppTheme.ink,
);
const gap = SizedBox(height: 16);

class ExamScreen extends StatefulWidget {
  const ExamScreen({super.key, this.api});
  final LearnerApi? api;
  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> with WidgetsBindingObserver {
  final scroll = ScrollController();
  final sessions = <Attempt>[];
  HskProgress? progress;
  String? account() =>
      widget.api == null ? null : Supabase.instance.client.auth.currentUser?.id;
  bool pulling = false;
  FlutterTts? speaker;
  Timer? clock;
  int level = 1;
  bool quick = true,
      loading = true,
      failed = false,
      busy = false,
      wrongOnly = false;
  Attempt? active;
  int? review;
  int get now => DateTime.now().millisecondsSinceEpoch;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (sessions.isEmpty || sessions.first.end != null) return;
      if (!tick() && active == sessions.first) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      progress?.flush();
    } else if (!loading && !starting && active == null) {
      unawaited(refreshProgress());
      unawaited(fetchPapers());
    } else {
      progress?.flush();
    }
  }

  List<Json> catalog = [];
  bool fetching = false, starting = false;
  String? chosen, catalogError;
  final submitting = <String>{};
  List<Json> get matching =>
      catalog.where((p) => p['level'] == level && p['quick'] == quick).toList();
  Json? get selected => chosen == 'local'
      ? null
      : matching.where((p) => chosen == null || p['id'] == chosen).firstOrNull;
  Future<void> fetchPapers() async {
    final api = widget.api;
    if (api == null || fetching) return;
    setState(() {
      fetching = true;
      catalogError = null;
    });
    try {
      final data = await api.get('/v1/hsk-papers');
      if (!mounted) return;
      catalog = List<Json>.from(data['papers']);
      if (chosen != 'local' && selected == null) chosen = null;
    } catch (_) {
      catalogError = 'Không tải được kho đề. Bạn vẫn có thể dùng đề có sẵn.';
    } finally {
      if (mounted) setState(() => fetching = false);
    }
  }

  Future<void> submitPaper(Attempt a) async {
    if (progress?.valid == false ||
        !a.pending ||
        widget.api == null ||
        !submitting.add(a.ticket!)) {
      return;
    }
    if (mounted) setState(() {});
    try {
      final data = await widget.api!.write(
        '/v1/hsk-papers/submit',
        a.submitKey!,
        {'ticket': a.ticket, 'answers': a.answers},
      );
      if (!mounted) return;
      a.applyKeys(List<String>.from(data['keys']));
      await save(a);
    } catch (_) {
      message('Đã giữ bài trên máy. Kết nối mạng rồi thử nộp lại.');
    } finally {
      submitting.remove(a.ticket);
      if (mounted) setState(() {});
    }
  }

  Future<void> refreshProgress() async {
    final p = progress;
    if (p == null || p.syncing || pulling || active != null) return;
    setState(() => pulling = true);
    try {
      await p.sync(pull: true);
      if (!mounted || !p.valid || active != null) return;
      sessions
        ..clear()
        ..addAll(p.attempts());
      tick();
    } finally {
      if (mounted) setState(() => pulling = false);
    }
  }

  Future<void> load() async {
    unawaited(fetchPapers());
    try {
      final owner = account() ?? 'guest';
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final p = HskProgress(prefs, widget.api, owner, account, () {
        if (mounted) setState(() {});
      });
      p.load();
      progress = p;
      sessions.addAll(p.attempts());
      if (p.enabled) {
        await refreshProgress();
      } else {
        tick();
      }
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> save(Attempt a) async {
    await progress?.save(a);
  }

  bool tick({bool early = false}) {
    if (sessions.isEmpty) return false;
    final a = sessions.first;
    if (!a.advance(now, early: early)) return false;
    if (a.pending) unawaited(submitPaper(a));
    if (active == a) {
      resetView();
    }
    save(a);
    setState(() {});
    return true;
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void resetView() {
    speaker?.stop();
    FocusManager.instance.primaryFocus?.unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void showAttempt(Attempt? a) {
    resetView();
    setState(() {
      active = a;
      review = null;
      wrongOnly = false;
    });
  }

  Future<void> start() async {
    if (pulling ||
        starting ||
        sessions.isNotEmpty && sessions.first.end == null) {
      return;
    }
    final published = selected;
    final seed = Random().nextInt(1 << 30);
    Attempt a;
    if (published == null) {
      a = Attempt(level, quick, now, seed);
    } else {
      setState(() => starting = true);
      try {
        final data = await widget.api!.write(
          '/v1/hsk-papers/start',
          const Uuid().v4(),
          {'id': published['id']},
        );
        if (!mounted) return;
        final snapshot = (data['items'] as List)
            .map((q) => Item.fromJson(q))
            .toList();
        a = Attempt(
          data['level'],
          data['quick'],
          now,
          seed,
          paperTitle: data['title'],
          ticket: data['ticket'],
          submitKey: const Uuid().v4(),
          snapshot: snapshot,
        );
      } catch (_) {
        message('Không mở được đề này. Hãy tải lại kho đề.');
        return;
      } finally {
        if (mounted) setState(() => starting = false);
      }
    }
    sessions.insert(0, a);
    if (sessions.length > 21) {
      final old = sessions.lastIndexWhere((x) => x.end != null && !x.pending);
      if (old >= 0) sessions.removeAt(old);
    }
    save(a);
    showAttempt(a);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock?.cancel();
    progress?.flush();
    speaker?.stop();
    scroll.dispose();
    super.dispose();
  }

  Future<void> speak(String text) async {
    const error =
        'Không phát được tiếng Trung. Hãy kiểm tra giọng zh-CN trên thiết bị hoặc trình duyệt.';
    final a = active;
    final i = a?.index;
    final t = speaker ??= FlutterTts();
    t.setErrorHandler((_) {
      message(error);
    });
    try {
      await t.stop();
      if (kIsWeb && await t.isLanguageAvailable('zh-CN') != true) {
        throw StateError('voice');
      }
      final ok = await t.setLanguage('zh-CN');
      if (ok == 0 || ok == false) throw StateError('voice');
      await t.setSpeechRate((a?.level ?? level) <= 2 ? 0.38 : 0.47);
      if (!mounted ||
          active != a ||
          a?.index != i ||
          a != null && a.end != null && review == null) {
        return;
      }
      if (await t.speak(text) == 0) message(error);
    } catch (_) {
      message(error);
    }
  }

  Future<bool> confirm(String heading, String body, String label) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(heading),
          content: SingleChildScrollView(child: Text(body)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(label),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> finish(Attempt a) async {
    if (tick()) return;
    final stage = a.stage;
    final last = stage == a.format.minutes.length - 1;
    final n = a.current.where((i) => a.answers[i].trim().isEmpty).length;
    if (await confirm(
          last ? 'Nộp bài?' : 'Kết thúc phần ${skills[stage]}?',
          'Còn $n câu trống. ${last ? "Bài sẽ được chấm ngay." : "Bạn sẽ chuyển sang phần ${skills[stage + 1]} và không thể quay lại."}',
          last ? 'Nộp bài' : 'Chuyển phần',
        ) &&
        mounted &&
        stage == a.stage &&
        a.end == null &&
        !tick()) {
      tick(early: true);
    }
  }

  void go(Attempt a, int i) {
    if (tick() || a.end != null || !a.current.contains(i)) return;
    resetView();
    setState(() => a.index = i);
    save(a);
  }

  void answer(Attempt a, int i, String text) {
    if (tick() || a.end != null || a.index != i) return;
    setState(() => a.answers[i] = text);
    save(a);
  }

  Future<void> grid(Attempt a) async {
    final ids = a.current;
    final i = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Text('Chọn câu · Màu xanh là đã trả lời'),
              gap,
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final i in ids)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: EdgeInsets.zero,
                        backgroundColor: a.answers[i].trim().isEmpty
                            ? null
                            : pale,
                      ),
                      onPressed: () => Navigator.pop(ctx, i),
                      child: Text('${i + 1}'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && i != null) go(a, i);
  }

  Widget box(List<Widget> children, {Color? color}) => Card(
    color: color,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  String time(int sec) =>
      '${max(sec, 0) ~/ 60}:${(max(sec, 0) % 60).toString().padLeft(2, "0")}';
  Widget mode(bool fast, String label, String desc, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: quick == fast ? pale : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: quick == fast ? green : Colors.black12),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Icon(icon, color: green),
        title: Text(label, style: titleStyle),
        subtitle: Text(desc),
        trailing: Icon(
          quick == fast ? Icons.check_circle : Icons.circle_outlined,
          color: green,
        ),
        onTap: starting
            ? null
            : () => setState(() {
                quick = fast;
                chosen = null;
              }),
      ),
    ),
  );
  List<Widget> home() {
    final f = formats[level - 1];
    final draft = sessions.firstOrNull?.end == null
        ? sessions.firstOrNull
        : null;
    final p = progress;
    return [
      if (p != null && p.enabled) ...[
        Row(
          children: [
            Icon(
              p.offline ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
              color: green,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                p.syncing || pulling
                    ? 'Đang đồng bộ…'
                    : p.offline
                    ? 'Chưa đồng bộ. Thử lại khi có mạng.'
                    : p.dirty.isNotEmpty
                    ? 'Đang chờ lưu'
                    : 'Đã đồng bộ theo tài khoản',
              ),
            ),
            IconButton(
              tooltip: 'Đồng bộ lại',
              onPressed: p.syncing || pulling || starting
                  ? null
                  : () {
                      refreshProgress();
                      fetchPapers();
                    },
              icon: const Icon(Icons.sync),
            ),
          ],
        ),
        gap,
      ],
      if (draft != null) ...[
        box([
          Text(draft.title, style: titleStyle),
          Text(
            'Đang làm · ${draft.answers.where((x) => x.trim().isNotEmpty).length}/${draft.items.length} câu',
          ),
          gap,
          FilledButton(
            onPressed: () {
              if (pulling) return;
              tick();
              showAttempt(draft);
            },
            child: const Text('Tiếp tục làm bài'),
          ),
          TextButton(
            onPressed: () async {
              if (await confirm(
                    'Bỏ bài đang làm?',
                    'Các câu trả lời của lượt này sẽ bị xóa.',
                    'Bỏ bài',
                  ) &&
                  mounted &&
                  draft.end == null) {
                setState(() => sessions.remove(draft));
                progress?.save(draft, discard: true);
              }
            },
            child: const Text('Bỏ bài đang làm'),
          ),
        ], color: pale),
        gap,
      ] else ...[
        const Text('Chọn cấp độ', style: titleStyle),
        gap,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (int l = 1; l <= 6; l++)
              ChoiceChip(
                label: Text(
                  'HSK $l',
                  style: TextStyle(
                    color: l == level ? Colors.white : AppTheme.ink,
                  ),
                ),
                showCheckmark: false,
                selected: l == level,
                selectedColor: green,
                onSelected: starting
                    ? null
                    : (_) => setState(() {
                        level = l;
                        chosen = null;
                      }),
              ),
          ],
        ),
        gap,
        mode(
          true,
          'Luyện nhanh',
          '20 câu · 15 phút · 100 điểm',
          Icons.bolt_outlined,
        ),
        mode(
          false,
          'Thi mô phỏng',
          '${f.parts.expand((x) => x).reduce((a, b) => a + b)} câu · ${f.total} phút · ${f.parts.length * 100} điểm',
          Icons.timer_outlined,
        ),
        gap,
        if (widget.api != null) ...[
          Row(
            children: [
              const Expanded(child: Text('Chọn đề', style: titleStyle)),
              IconButton(
                tooltip: 'Tải lại kho đề',
                onPressed: fetching || starting ? null : fetchPapers,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (fetching)
            const LinearProgressIndicator()
          else if (catalogError != null)
            Text(catalogError!)
          else if (matching.isEmpty)
            const Text('Chưa có đề công bố cho lựa chọn này.'),
          for (final p in matching)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                selected?['id'] == p['id']
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                color: green,
              ),
              title: Text(p['title']),
              subtitle: const Text('Đề đã công bố'),
              onTap: starting ? null : () => setState(() => chosen = p['id']),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              selected == null
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off,
              color: green,
            ),
            title: const Text('Đề có sẵn trên máy'),
            onTap: starting ? null : () => setState(() => chosen = 'local'),
          ),
          gap,
        ],
        box([
          Text(
            'HSK $level  ·  ${quick ? "Nghe và đọc" : "Bài thi viết"}',
            style: titleStyle,
          ),
          const Divider(height: 26),
          if (quick)
            const Text('10 câu nghe và 10 câu đọc. Mỗi câu đúng được 5 điểm.'),
          if (!quick) ...[
            for (var s = 0; s < f.parts.length; s++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${skills[s]}   ·   ${f.count(s)} câu   ·   ${f.minutes[s]} phút',
                ),
              ),
            Text(
              'Phần nghe gồm ${f.transfer} phút chuyển đáp án. Hết giờ sẽ tự chuyển phần. Mỗi kỹ năng tối đa 100 điểm.',
            ),
            if (level >= 3)
              const Text('Bài viết mở cần tự đánh giá hoặc nhờ AI nhận xét.'),
          ],
          gap,
          OutlinedButton.icon(
            onPressed: () => speak('你好，欢迎参加汉语水平考试。'),
            icon: const Icon(Icons.volume_up_outlined),
            label: const Text('Thử âm thanh'),
          ),
          gap,
          FilledButton(
            onPressed: starting || fetching || pulling ? null : start,
            child: const Text('Bắt đầu làm bài'),
          ),
          gap,
          const Text(
            'Đề tự soạn theo cấu trúc HSK 3.0. Dùng giọng đọc của máy. Thời gian vẫn chạy khi rời bài.',
            style: TextStyle(fontSize: 14),
          ),
        ]),
      ],
      gap,
      const Text('Lịch sử thi', style: titleStyle),
      const Text('Hiển thị 20 bài gần nhất.'),
      for (final a in sessions.where((x) => x.end != null).take(20))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(a.title),
          subtitle: Text(
            '${DateTime.fromMillisecondsSinceEpoch(a.end!).toString().substring(0, 16)} · ${scoreLabel(a)}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showAttempt(a),
        ),
    ];
  }

  String scoreLabel(Attempt a) => a.pending
      ? 'Chờ nộp'
      : a.total == null
      ? 'Chờ chấm viết'
      : '${a.total}/${a.maxScore} điểm';
  List<Widget> paper(Attempt a) {
    final i = a.index, q = a.items[i], ids = a.current;
    final transfer = a.transfer(now);
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              '${skills[q.skill]} · Phần ${q.part}',
              style: titleStyle,
            ),
          ),
          Text(
            time(a.left(now)),
            style: titleStyle.copyWith(
              color: a.left(now) < 60 ? Colors.red : green,
            ),
          ),
        ],
      ),
      gap,
      LinearProgressIndicator(
        value:
            ids.where((j) => a.answers[j].trim().isNotEmpty).length /
            ids.length,
      ),
      gap,
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Câu ${i + 1} / ${a.items.length}', style: titleStyle),
          TextButton.icon(
            onPressed: () => grid(a),
            icon: const Icon(Icons.grid_view_rounded),
            label: const Text('Danh sách câu'),
          ),
        ],
      ),
      if (transfer)
        const Text(
          'Đang trong thời gian chuyển đáp án. Phần phát âm thanh đã kết thúc.',
        ),
      gap,
      box([
        if (q.skill == 0) ...[
          FilledButton.tonalIcon(
            onPressed: transfer ? null : () => speak(q.passage),
            icon: const Icon(Icons.volume_up),
            label: const Text('Nghe câu hỏi'),
          ),
          gap,
        ],
        if (q.skill != 0 && q.passage.isNotEmpty) ...[
          Text(q.passage, style: const TextStyle(fontSize: 19, height: 1.65)),
          gap,
        ],
        Text(q.prompt, style: titleStyle),
        gap,
        if (q.options.isNotEmpty)
          for (final opt in q.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  backgroundColor: a.answers[i] == opt ? pale : null,
                  side: BorderSide(
                    color: a.answers[i] == opt ? green : Colors.black26,
                  ),
                ),
                onPressed: () => answer(a, i, opt),
                child: Row(
                  children: [
                    Text(String.fromCharCode(65 + q.options.indexOf(opt))),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(opt, style: const TextStyle(fontSize: 19)),
                    ),
                    if (a.answers[i] == opt)
                      const Icon(Icons.check_circle, size: 20),
                  ],
                ),
              ),
            )
        else ...[
          TextFormField(
            key: ValueKey('${a.start}-$i'),
            initialValue: a.answers[i],
            minLines: q.minChars > 1 ? 5 : 1,
            maxLines: 12,
            maxLength: 3000,
            decoration: const InputDecoration(
              hintText: 'Nhập chữ Hán',
              counterText: '',
            ),
            onChanged: (v) => answer(a, i, v),
          ),
          if (q.open)
            Text(
              '${hanCount(a.answers[i])} chữ Hán · ${q.minChars > 1 ? "Tối thiểu ${q.minChars} chữ" : "Viết một câu hoàn chỉnh"}',
            ),
        ],
      ]),
      gap,
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton(
            onPressed: i == ids.first ? null : () => go(a, i - 1),
            child: const Text('Câu trước'),
          ),
          if (i != ids.last)
            FilledButton(
              onPressed: () => go(a, i + 1),
              child: const Text('Câu tiếp'),
            ),
        ],
      ),
      gap,
      TextButton(
        onPressed: () => finish(a),
        child: Text(
          a.stage == a.format.minutes.length - 1
              ? 'Nộp bài'
              : 'Kết thúc phần ${skills[a.stage]}',
        ),
      ),
    ];
  }

  Future<void> askAI(Attempt a, int i) async {
    final q = a.items[i];
    if (!await confirm(
          'Nhờ AI giải thích?',
          'Gửi câu hỏi, đáp án tham khảo và câu trả lời này đến máy chủ Hanyu và nhà cung cấp AI để phân tích. Không nhập thông tin riêng tư.',
          'Gửi câu này',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      final api = widget.api;
      if (api == null) {
        message('Đăng nhập để nhờ AI giải thích.');
        return;
      }
      final body = await api.write('/v1/exams/review', const Uuid().v4(), {
        'level': a.level,
        'item': q.text,
        'answer': a.answers[i],
        'reference': q.key,
        'minimum': q.minChars,
      });
      if (!mounted) return;
      a.feedback['$i'] = body['feedback'] as String;
      if (q.open && a.answers[i].trim().isNotEmpty) {
        a.marks['$i'] = body['score'] as int;
      }
      save(a);
    } catch (_) {
      message(
        'Chưa kết nối được AI. Bạn vẫn có thể đối chiếu đáp án và tự đánh giá.',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> mark(Attempt a, int i) async {
    double value = (a.marks['$i'] ?? 0).toDouble();
    final score = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Tự đánh giá'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Đúng yêu cầu 40 điểm\nNgữ pháp và từ vựng 30 điểm\nMạch lạc 20 điểm\nĐủ độ dài 10 điểm',
                ),
                gap,
                Text('${value.round()} / 100', style: titleStyle),
                Slider(
                  value: value,
                  max: 100,
                  divisions: 100,
                  onChanged: (v) => update(() => value = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, value.round()),
              child: const Text('Lưu điểm'),
            ),
          ],
        ),
      ),
    );
    if (score == null || !mounted) return;
    setState(() {
      a.marks['$i'] = score;
      a.feedback.remove('$i');
    });
    save(a);
  }

  String status(Attempt a, int i) {
    if (a.answers[i].trim().isEmpty) return 'Bỏ trống';
    if (!a.items[i].open) return a.credit(i) == 1 ? 'Đúng' : 'Sai';
    if (a.credit(i) == null) return 'Chờ đánh giá';
    return '${a.feedback.containsKey("$i") ? "AI" : "Tự chấm"} · ${a.marks["$i"]}/100';
  }

  List<Widget> detail(Attempt a, int i) {
    final q = a.items[i];
    return [
      Text(
        'Câu ${i + 1} · ${skills[q.skill]} · ${status(a, i)}',
        style: titleStyle,
      ),
      gap,
      box([
        if (q.skill == 0)
          OutlinedButton.icon(
            onPressed: () => speak(q.passage),
            icon: const Icon(Icons.volume_up_outlined),
            label: const Text('Nghe lại'),
          ),
        gap,
        SelectableText(
          q.text,
          style: const TextStyle(fontSize: 19, height: 1.6),
        ),
        gap,
        const Text('Bài làm của bạn', style: titleStyle),
        SelectableText(
          a.answers[i].trim().isEmpty ? 'Chưa trả lời' : a.answers[i],
        ),
        gap,
        Text(q.open ? 'Gợi ý đối chiếu' : 'Đáp án', style: titleStyle),
        SelectableText(
          q.key,
          style: const TextStyle(fontSize: 18, color: green),
        ),
        if (q.open) ...[
          gap,
          Text(
            '${hanCount(a.answers[i])} chữ Hán${q.minChars > 1 ? " · Yêu cầu ${q.minChars} chữ" : ""}',
          ),
          if (a.answers[i].trim().isNotEmpty)
            OutlinedButton(
              onPressed: busy ? null : () => mark(a, i),
              child: const Text('Tự đánh giá'),
            ),
        ],
        gap,
        if (a.feedback.containsKey('$i')) ...[
          const Text('Nhận xét AI', style: titleStyle),
          SelectableText(a.feedback['$i']!),
        ] else
          FilledButton.tonalIcon(
            onPressed: busy ? null : () => askAI(a, i),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: Text(busy ? 'Đang phân tích…' : 'Giải thích bằng AI'),
          ),
      ]),
      gap,
      OutlinedButton(
        onPressed: () => setState(() => review = null),
        child: const Text('Về kết quả'),
      ),
    ];
  }

  List<Widget> result(Attempt a) {
    if (a.pending) {
      return [
        box([
          Text(a.title, style: titleStyle),
          gap,
          const Text(
            'Bài đã kết thúc và được lưu trên máy. Cần kết nối máy chủ để nhận đáp án.',
          ),
          gap,
          if (submitting.contains(a.ticket))
            const LinearProgressIndicator()
          else
            FilledButton(
              onPressed: () => submitPaper(a),
              child: const Text('Nộp lại để nhận kết quả'),
            ),
          TextButton(
            onPressed: () => showAttempt(null),
            child: const Text('Về phòng thi'),
          ),
        ]),
      ];
    }
    final scores = [for (int s = 0; s < a.format.parts.length; s++) a.score(s)];
    final low = scores.contains(null)
        ? 2
        : scores.indexOf(scores.whereType<int>().reduce(min));
    final target = a.level == 1 ? 120 : 180;
    final ids = [
      for (int i = 0; i < a.items.length; i++)
        if (!wrongOnly || a.credit(i) != 1) i,
    ];
    return [
      box([
        Text(a.title, style: titleStyle),
        gap,
        Text(
          scoreLabel(a),
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
            color: green,
          ),
        ),
        if (!a.quick && a.level <= 4 && a.total != null)
          Text(
            '${a.total! >= target ? "Đạt" : "Chưa đạt"} mốc tham khảo $target điểm',
          ),
        gap,
        for (var s = 0; s < scores.length; s++) ...[
          Text(
            '${skills[s]} · ${scores[s] == null ? "Chờ đánh giá" : "${scores[s]}/100"}',
          ),
          if (scores[s] != null)
            LinearProgressIndicator(value: scores[s]! / 100),
          gap,
        ],
        Text(
          a.quick
              ? 'Từng kỹ năng hiển thị theo tỉ lệ đúng. Tổng điểm bằng số câu đúng × 5.'
              : 'Điểm ước tính theo trung bình các câu trong từng kỹ năng. Không phải điểm chính thức.',
        ),
      ], color: pale),
      gap,
      Text(
        scores.contains(null)
            ? 'Mở câu viết để tự chấm hoặc nhờ AI đánh giá.'
            : a.total == a.maxScore
            ? 'Bạn đã hoàn thành tốt cả bài. Hãy thử cấp độ hoặc chế độ khác.'
            : [
                'Nên luyện nghe lại từng đoạn, sau đó đối chiếu lời thoại.',
                'Nên tìm từ khóa trong đoạn đọc và giải thích vì sao các lựa chọn khác sai.',
                'Nên luyện viết lại câu, kiểm tra trật tự từ và độ dài.',
              ][low],
      ),
      gap,
      FilledButton(
        onPressed: () => showAttempt(null),
        child: const Text('Về phòng thi'),
      ),
      gap,
      const Text('Xem lại bài', style: titleStyle),
      Align(
        alignment: Alignment.centerLeft,
        child: FilterChip(
          label: const Text('Câu sai hoặc chưa đủ điểm'),
          selected: wrongOnly,
          onSelected: (v) => setState(() => wrongOnly = v),
        ),
      ),
      if (ids.isEmpty) const Text('Không có câu nào cần xem lại.'),
      for (final i in ids)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Câu ${i + 1} · ${skills[a.items[i].skill]}'),
          subtitle: Text(status(a, i)),
          leading: Icon(
            a.credit(i) == 1 ? Icons.check_circle_outline : Icons.edit_note,
            color: a.credit(i) == 1 ? green : Colors.deepOrange,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            resetView();
            setState(() => review = i);
          },
        ),
    ];
  }

  void back() {
    if (review != null) {
      setState(() => review = null);
    } else {
      showAttempt(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = active;
    return PopScope(
      canPop: a == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: a == null ? null : BackButton(onPressed: back),
          title: Text(
            a == null
                ? 'Thi thử HSK 3.0'
                : a.end == null
                ? 'HSK ${a.level}'
                : review == null
                ? 'Kết quả'
                : 'Xem lại',
            style: titleStyle,
          ),
        ),
        body: progress?.valid == false
            ? const Center(
                child: Text('Tài khoản đã đổi. Hãy mở lại phòng thi.'),
              )
            : SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: loading
                        ? const CircularProgressIndicator()
                        : ListView(
                            controller: scroll,
                            padding: const EdgeInsets.fromLTRB(18, 12, 18, 36),
                            children: [
                              if (failed || progress?.failed == true)
                                const Text(
                                  'Không thể lưu trên thiết bị này. Tiến độ có thể mất khi thoát.',
                                  style: TextStyle(color: Colors.red),
                                ),
                              ...a == null
                                  ? home()
                                  : a.end == null
                                  ? paper(a)
                                  : review == null
                                  ? result(a)
                                  : detail(a, review!),
                            ],
                          ),
                  ),
                ),
              ),
      ),
    );
  }
}
