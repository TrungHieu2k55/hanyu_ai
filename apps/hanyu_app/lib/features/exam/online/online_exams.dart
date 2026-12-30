import '../hsk3/hsk_exam_link.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/online/learning_illustration.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/status_panel.dart';
import '../../extended_learning/online/online_study.dart';

import 'online_exam_mistakes.dart';

class OnlineExams extends StatelessWidget {
  const OnlineExams({super.key, required this.api, this.soundEnabled = true});
  final LearnerApi api;
  final bool soundEnabled;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      HskExamLink(api: api),
      OnlineResource(() => api.get('/v1/tests'), (data, reload) {
        final exams = <int, List<Json>>{};
        for (final exam in jsonRows(data)) {
          exams.putIfAbsent(exam['hsk_level'] as int, () => []).add(exam);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (exams.isEmpty)
              StatusPanel(
                icon: Icons.assignment_outlined,
                highlighted: true,
                title: 'Chưa có đề thi',
                message: 'Bạn vẫn có thể luyện bằng các bài tập theo cấp HSK.',
                actionLabel: 'Xem bài tập HSK',
                onAction: () => openOnlinePage(
                  context,
                  'Bài tập HSK',
                  OnlineLessonCatalog(api: api, soundEnabled: soundEnabled),
                ),
              ),
            if (exams.isNotEmpty) ...[
              Text(
                'Chọn cấp HSK',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              for (var level = 1; level <= 6; level++)
                for (final exam in exams[level] ?? <Json?>[null])
                  Padding(
                    key: ValueKey(exam?['id'] ?? level),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ExamCatalogCard(
                      level: level,
                      exam: exam,
                      api: api,
                      reload: reload,
                    ),
                  ),
            ],
          ],
        );
      }),
      const SizedBox(height: 8),
      OnlineLink(
        leading: const ToneIcon(Icons.history_rounded, tone: HanyuTone.indigo),
        'Lịch sử thi',
        OnlineResource(
          () => api.get('/v1/test-attempts'),
          (data, _) => Column(
            children: [
              if (jsonRows(data).isEmpty) const Text('Chưa có bài làm.'),
              for (final row in jsonRows(data))
                if (row['status'] != 'legacy_unverified')
                  OnlineLink(
                    "${row['started_at']} · ${row['score'] == null ? 'Tiếp tục' : '${row['score']} điểm'}",
                    _Attempt(api: api, id: row['id'] as String),
                  )
                else
                  ListTile(
                    title: Text(row['started_at'] as String),
                    subtitle: const Text('Kết quả cũ chưa xác minh'),
                  ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _ExamCatalogCard extends StatelessWidget {
  const _ExamCatalogCard({
    required this.level,
    required this.exam,
    required this.api,
    required this.reload,
  });

  final int level;
  final Json? exam;
  final LearnerApi api;
  final VoidCallback reload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.hanyu;
    final entry = exam;
    final activeId = entry?['active_attempt_id'] as String?;
    final title = entry?['title'] as String? ?? 'Đề luyện HSK $level';
    final titleShowsLevel = title.toUpperCase().contains('HSK $level');
    return _ExamPanel(
      highlighted: activeId != null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ToneIcon(
                Icons.assignment_rounded,
                tone: entry == null ? HanyuTone.teal : HanyuTone.amber,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(title, style: theme.textTheme.titleLarge),
                    if (!titleShowsLevel)
                      _ExamTag(
                        label: 'HSK $level',
                        foreground: palette.heading,
                        background: activeId == null
                            ? palette.soft
                            : palette.surface,
                      ),
                    if (activeId != null)
                      _ExamDetail(
                        icon: Icons.pending_actions_outlined,
                        label: 'Đang làm',
                        color: palette.heading,
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (entry == null)
            Text(
              'Chưa công bố đề nghe–đọc',
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            )
          else ...[
            Wrap(
              spacing: 14,
              runSpacing: 8,
              children: [
                _ExamDetail(
                  icon: Icons.headphones_outlined,
                  label: "${entry['listening_count']} câu nghe",
                ),
                _ExamDetail(
                  icon: Icons.menu_book_outlined,
                  label: "${entry['reading_count']} câu đọc",
                ),
                _ExamDetail(
                  icon: Icons.schedule,
                  label:
                      "${(entry['duration_seconds'] as int? ?? 1200) ~/ 60} phút",
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (activeId != null)
              FilledButton(
                onPressed: () => _open(context, activeId),
                child: const Text('Tiếp tục bài làm'),
              )
            else
              OnlineAction(
                label: 'Bắt đầu thi',
                intent: "exam:${entry['id']}",
                secondary: true,
                busyLabel: 'Đang mở đề…',
                submit: (key) async {
                  final attempt = await api.write('/v1/test-attempts', key, {
                    'test_id': entry['id'],
                  });
                  if (context.mounted) {
                    await _open(context, attempt['id'] as String);
                  }
                },
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, String attemptId) async {
    await openOnlinePage(context, 'Bài thi', _Attempt(api: api, id: attemptId));
    if (context.mounted) reload();
  }
}

class _ExamDetail extends StatelessWidget {
  const _ExamDetail({required this.icon, required this.label, this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final foreground = color ?? context.hanyu.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: foreground),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: foreground),
          ),
        ),
      ],
    );
  }
}

class _ExamTag extends StatelessWidget {
  const _ExamTag({
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String label;
  final Color foreground, background;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: foreground),
      ),
    ),
  );
}

class _ExamPanel extends StatelessWidget {
  const _ExamPanel({required this.child, this.highlighted = false});

  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return LearnerSurface(
      color: highlighted ? context.hanyu.soft : null,
      child: child,
    );
  }
}

class _Attempt extends StatefulWidget {
  const _Attempt({required this.api, required this.id});
  final LearnerApi api;
  final String id;
  @override
  State<_Attempt> createState() => _AttemptState();
}

class _AttemptState extends State<_Attempt> {
  String get path => '/v1/test-attempts/${widget.id}';
  int index = 0;
  int? selected;
  late Future<Json> data = load();
  final answers = <String, Json>{};
  final questionStart = GlobalKey();
  Timer? timer;
  int remaining = 0;
  final elapsed = Stopwatch();
  int budget = 0;
  bool saving = false;
  late int visibleVersion;
  ({String question, int option})? conflictingAnswer;
  String? notice;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<Json> load() async {
    final attempt = await widget.api.get(path);
    if (attempt['status'] != 'in_progress') {
      timer?.cancel();
      return widget.api.get('$path/result');
    }
    if (!mounted) return attempt;
    visibleVersion = attempt['version'] as int;
    final deadline = DateTime.parse(attempt['deadline_at'] as String);
    final now = DateTime.parse(attempt['server_time'] as String);
    budget = deadline.difference(now).inSeconds.clamp(0, 24 * 3600);
    remaining = budget;
    elapsed
      ..reset()
      ..start();
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(
        () => remaining = (budget - elapsed.elapsed.inSeconds).clamp(0, budget),
      );
      if (remaining == 0) timer?.cancel();
    });
    answers
      ..clear()
      ..addEntries(
        jsonRows(
          attempt,
          'answers',
        ).map((row) => MapEntry(row['question_id'] as String, row)),
      );
    final questions = jsonRows(attempt, 'questions');
    index = index.clamp(0, questions.length - 1);
    final question = questions[index]['id'];
    final saved = answers[question]?['selected_index'] as int?;
    final conflict = conflictingAnswer;
    selected = conflict?.question == question ? conflict!.option : saved;
    if (conflict?.question == question && saved == selected) {
      conflictingAnswer = null;
      notice = 'Đáp án này đã được lưu.';
    }
    return attempt;
  }

  void reload() {
    _scrollToQuestionStart(animate: false);
    setState(() {
      data = load();
    });
  }

  String get clock =>
      '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => OnlineData(
    future: data,
    retry: reload,
    content: (attempt) {
      if (attempt['status'] != 'in_progress') {
        return _ExamResult(
          api: widget.api,
          attemptId: widget.id,
          result: attempt,
        );
      }
      final questions = jsonRows(attempt, 'questions');
      final question = questions[index];
      final id = question['id'] as String;
      final saved = answers[id];
      final changed = selected != saved?['selected_index'];
      final conflict = conflictingAnswer?.question == id;
      final options = (question['options'] as List).cast<String>();
      final theme = Theme.of(context);
      final palette = context.hanyu;
      final listening = question['kind'] == 'listening';
      final answerSaved = saved?['selected_index'] != null;
      final answerStatus = changed
          ? 'Đáp án chưa lưu'
          : answerSaved
          ? 'Đáp án đã lưu'
          : 'Chưa trả lời';
      final statusColor = answerSaved && !changed
          ? palette.success
          : palette.muted;
      return Column(
        key: questionStart,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ExamProgress(
            current: index + 1,
            total: questions.length,
            clock: clock,
            ending: remaining <= 60,
            listening: listening,
          ),
          const SizedBox(height: 16),
          if (notice case final String message) ...[
            Semantics(liveRegion: true, child: Text(message)),
            const SizedBox(height: 12),
          ],
          _ExamPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text.rich(
                    _examText(
                      context,
                      question['prompt'] as String,
                      theme.textTheme.titleLarge,
                    ),
                  ),
                ),
                if (question['illustration'] case final Json image) ...[
                  const SizedBox(height: 12),
                  LearningIllustration(
                    api: widget.api,
                    image: image,
                    zoom: true,
                  ),
                ],
                if (question['audio_media_id'] case final String audio) ...[
                  const SizedBox(height: 12),
                  OnlineAudio(
                    key: ValueKey(audio),
                    load: (_) => signedAudio(widget.api, audio),
                    label: 'Nghe đoạn ghi âm',
                    secondary: true,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final (choice, label) in options.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ExamChoice(
                label: label,
                selected: selected == choice,
                onTap: saving || conflict || remaining == 0
                    ? null
                    : () => setState(() => selected = choice),
              ),
            ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              liveRegion: true,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    changed
                        ? Icons.edit_outlined
                        : answerSaved
                        ? Icons.check_circle_outline
                        : Icons.circle_outlined,
                    color: statusColor,
                    size: 18,
                  ),
                  Text(
                    answerStatus,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: statusColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (conflict && remaining > 0) ...[
            Text(
              'Đã lưu trên máy chủ: ${saved == null ? 'Chưa trả lời' : options[saved['selected_index'] as int]}',
            ),
            Text('Lựa chọn của bạn: ${options[selected!]}'),
          ],
          if (remaining > 0 && changed) ...[
            OnlineAction(
              label: conflict ? 'Lưu lựa chọn của tôi' : 'Lưu đáp án',
              intent:
                  'answer:$id:$selected:${saved?['answer_version']}:$conflict',
              enabled: changed && !saving,
              submit: (key) async {
                final choice = selected!;
                setState(() => saving = true);
                try {
                  final answer = await widget.api.write(
                    '$path/answers/$id',
                    key,
                    {
                      'selected_index': choice,
                      'expected_answer_version': saved?['answer_version'] ?? 0,
                    },
                    method: 'PUT',
                  );
                  if (mounted) {
                    setState(() {
                      answers[id] = answer;
                      // Each acknowledged answer advances the attempt once. Remote
                      // answer saves must still cause a conflict at submission.
                      visibleVersion++;
                      notice = null;
                      conflictingAnswer = null;
                    });
                  }
                } on LearnerApiError catch (error) {
                  if (!mounted) return;
                  if (error.code == 'STALE_VERSION') {
                    setState(() {
                      conflictingAnswer = (question: id, option: choice);
                      notice = 'Đáp án đã thay đổi ở thiết bị khác. Hãy chọn đáp án muốn giữ.';
                      data = load();
                    });
                  } else if (error.code == 'TEST_EXPIRED' ||
                      error.code == 'TEST_LOCKED') {
                    reload();
                  } else {
                    rethrow;
                  }
                } finally {
                  if (mounted) setState(() => saving = false);
                }
              },
            ),
            if (!saving)
              TextButton(
                onPressed: () => setState(() {
                  selected = saved?['selected_index'] as int?;
                  conflictingAnswer = null;
                  notice = null;
                }),
                child: Text(conflict ? 'Giữ đáp án đã lưu' : 'Bỏ thay đổi'),
              ),
            const SizedBox(height: 8),
          ],
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: index == 0 || changed || saving || remaining == 0
                      ? null
                      : () => move(questions, -1),
                  child: const Text('Câu trước', textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonal(
                  onPressed:
                      index == questions.length - 1 ||
                          changed ||
                          saving ||
                          remaining == 0
                      ? null
                      : () => move(questions, 1),
                  child: const Text('Câu tiếp', textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (remaining == 0)
            FilledButton(
              onPressed: saving ? null : reload,
              child: const Text('Tải kết quả khi hết giờ'),
            )
          else
            OnlineAction(
              label: 'Nộp bài',
              secondary: true,
              busyLabel: 'Đang nộp bài…',
              intent: 'submit:${widget.id}:$visibleVersion',
              enabled: !changed && !saving,
              submit: (key) async {
                final confirmedVersion = visibleVersion;
                final accepted = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Nộp bài thi?'),
                    content: const Text('Các đáp án đã lưu sẽ được chấm.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Làm tiếp'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Xác nhận nộp'),
                      ),
                    ],
                  ),
                );
                if (accepted != true || !mounted) return;
                setState(() => saving = true);
                try {
                  final result = await widget.api.write('$path/submit', key, {
                    'expected_version': confirmedVersion,
                    'confirm': true,
                  });
                  timer?.cancel();
                  if (mounted) {
                    _scrollToQuestionStart(animate: false);
                    setState(() {
                      data = Future.value(result);
                    });
                  }
                } on LearnerApiError catch (error) {
                  if (error.code != 'STALE_VERSION' || !mounted) rethrow;
                  setState(() {
                    notice = 'Đáp án đã thay đổi ở thiết bị khác. Hãy xem lại rồi xác nhận nộp bài.';
                    data = load();
                  });
                } finally {
                  if (mounted) setState(() => saving = false);
                }
              },
            ),
        ],
      );
    },
  );

  void move(List<Json> questions, int change) {
    setState(() {
      index += change;
      selected = answers[questions[index]['id']]?['selected_index'] as int?;
    });
    _scrollToQuestionStart();
  }

  void _scrollToQuestionStart({bool animate = true}) {
    final start = questionStart.currentContext;
    if (start != null) {
      final scroll = Scrollable.of(start);
      if (!animate || MediaQuery.disableAnimationsOf(start)) {
        scroll.position.jumpTo(scroll.position.minScrollExtent);
      } else {
        unawaited(
          scroll.position.animateTo(
            scroll.position.minScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          ),
        );
      }
    }
  }
}

class _ExamProgress extends StatelessWidget {
  const _ExamProgress({
    required this.current,
    required this.total,
    required this.clock,
    required this.ending,
    required this.listening,
  });

  final int current, total;
  final String clock;
  final bool ending, listening;

  @override
  Widget build(BuildContext context) {
    final palette = context.hanyu;
    final theme = Theme.of(context);
    final clockColor = ending ? palette.danger : palette.heading;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.soft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(
                  'Câu $current / $total',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: palette.heading,
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: ending ? palette.dangerSurface : palette.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Semantics(
                      label: 'Thời gian còn lại',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.schedule, size: 18, color: clockColor),
                          const SizedBox(width: 6),
                          Text(
                            clock,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: clockColor,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              listening ? 'Phần nghe' : 'Phần đọc',
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: LinearProgressIndicator(
                value: current / total,
                minHeight: 4,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: palette.surface,
                color: palette.interactive,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final _hanzi = RegExp(r'[\u4e00-\u9fff]');

/// Longer lines are passages to read, so they are not set as headings.
const _passageLength = 40;

/// HSK 1 and 2 questions carry pinyin on the line below the characters.
TextSpan _examText(BuildContext context, String text, TextStyle? style) {
  final theme = Theme.of(context).textTheme;
  final lines = text.split('\n');
  return TextSpan(
    children: [
      for (final (index, line) in lines.indexed)
        TextSpan(
          text: index == lines.length - 1 ? line : '$line\n',
          style:
              index > 0 &&
                  !line.contains(_hanzi) &&
                  lines[index - 1].contains(_hanzi)
              ? theme.bodyMedium?.copyWith(color: context.hanyu.muted)
              : lines.length > 1 && line.length > _passageLength
              ? theme.bodyLarge?.copyWith(height: 1.7)
              : style,
        ),
    ],
  );
}

String _oneLine(Object? option) => '$option'.replaceAll('\n', ' · ');

class _ExamChoice extends StatelessWidget {
  const _ExamChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.hanyu;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: selected ? palette.interactive : palette.border),
    );
    return Material(
      color: selected ? palette.soft : palette.surface,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        shape: shape,
        selected: selected,
        enabled: onTap != null,
        onTap: onTap,
        minTileHeight: 52,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        horizontalTitleGap: 10,
        leading: ExcludeSemantics(
          child: Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_off,
            color: selected ? palette.interactive : palette.control,
            size: 20,
          ),
        ),
        title: Text.rich(
          _examText(
            context,
            label,
            Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: palette.ink,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _ExamResult extends StatefulWidget {
  const _ExamResult({
    required this.api,
    required this.attemptId,
    required this.result,
  });

  final LearnerApi api;
  final String attemptId;
  final Json result;

  @override
  State<_ExamResult> createState() => _ExamResultState();
}

class _ExamResultState extends State<_ExamResult> {
  bool onlyMistakes = false;

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final theme = Theme.of(context);
    final palette = context.hanyu;
    final answers = jsonRows(result, 'answers');
    final mistakes = answers.where((row) => row['is_correct'] != true).length;
    final unanswered = answers.where(_isBlank).length;
    final timedOut = result['status'] == 'timed_out';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ExamPanel(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ExamDetail(
                icon: timedOut ? Icons.timer_off_outlined : Icons.task_alt,
                label: timedOut ? 'Đã nộp khi hết giờ' : 'Đã nộp bài',
                color: palette.heading,
              ),
              const SizedBox(height: 10),
              Semantics(
                header: true,
                child: Text(
                  "Kết quả · ${result['score']} điểm",
                  style: theme.textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _ExamTag(
                    label:
                        '${answers.length - mistakes}/${answers.length} câu đúng',
                    foreground: palette.heading,
                    background: palette.surface,
                  ),
                  if (unanswered > 0)
                    _ExamTag(
                      label: 'Bỏ trống $unanswered câu',
                      foreground: palette.ink,
                      background: palette.surface,
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _ExamPanel(
          child: Column(
            children: [
              _ExamSectionScore(
                icon: Icons.headphones_outlined,
                label: 'Phần nghe',
                score: result['listening_score'] as int,
              ),
              const Divider(height: 24),
              _ExamSectionScore(
                icon: Icons.menu_book_outlined,
                label: 'Phần đọc',
                score: result['reading_score'] as int,
              ),
            ],
          ),
        ),
        if (answers.any(isSavedExamMistake)) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => openExamMistakePractice(
              context,
              api: widget.api,
              attemptId: widget.attemptId,
            ),
            child: const Text('Luyện lại câu sai'),
          ),
        ],
        if (answers.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Xem lại đáp án', style: theme.textTheme.titleLarge),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: Text('Tất cả (${answers.length})'),
                selected: !onlyMistakes,
                onSelected: (_) => setState(() => onlyMistakes = false),
              ),
              ChoiceChip(
                label: Text('Cần ôn ($mistakes)'),
                selected: onlyMistakes,
                onSelected: (_) => setState(() => onlyMistakes = true),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (onlyMistakes && mistakes == 0)
            const Text('Bạn đã trả lời đúng tất cả các câu.'),
          for (final (index, row) in answers.indexed)
            if (!onlyMistakes || row['is_correct'] != true)
              _ExamAnswerReview(
                key: ValueKey(index),
                number: index + 1,
                answer: row,
                api: widget.api,
              ),
        ],
      ],
    );
  }
}

bool _isBlank(Json answer) =>
    answer.containsKey('selected_index') && answer['selected_index'] == null;

class _ExamSectionScore extends StatelessWidget {
  const _ExamSectionScore({
    required this.icon,
    required this.label,
    required this.score,
  });

  final IconData icon;
  final String label;
  final int score;

  @override
  Widget build(BuildContext context) {
    final palette = context.hanyu;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _ExamDetail(icon: icon, label: label, color: palette.ink),
            Text('$score / 50 điểm'),
          ],
        ),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: (score / 50).clamp(0.0, 1.0),
            minHeight: 5,
            borderRadius: BorderRadius.circular(4),
            backgroundColor: palette.soft,
            color: palette.interactive,
          ),
        ),
      ],
    );
  }
}

class _ExamAnswerReview extends StatelessWidget {
  const _ExamAnswerReview({
    super.key,
    required this.number,
    required this.answer,
    required this.api,
  });

  final int number;
  final Json answer;
  final LearnerApi api;

  @override
  Widget build(BuildContext context) {
    final palette = context.hanyu;
    final theme = Theme.of(context);
    final correct = answer['is_correct'] == true;
    final blank = _isBlank(answer);
    final label = correct
        ? 'Đúng'
        : blank
        ? 'Bỏ trống'
        : 'Sai';
    final foreground = correct
        ? palette.success
        : blank
        ? palette.muted
        : palette.danger;
    final background = correct
        ? palette.successSurface
        : blank
        ? palette.page
        : palette.dangerSurface;
    final options = answer['options'] as List?;
    final chosen = answer['selected_index'] as int?;
    final expected = answer['correct_index'] as int?;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: palette.border),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: palette.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          shape: shape,
          collapsedShape: shape,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Câu $number', style: theme.textTheme.titleMedium),
              _ExamTag(
                label: label,
                foreground: foreground,
                background: background,
              ),
            ],
          ),
          children: [
            if (answer['prompt'] case final String prompt) ...[
              Text.rich(_examText(context, prompt, theme.textTheme.bodyLarge)),
              const SizedBox(height: 8),
            ],
            if (answer['illustration'] case final Json image) ...[
              LearningIllustration(api: api, image: image, zoom: true),
              const SizedBox(height: 8),
            ],
            if (options != null) ...[
              if (chosen != null)
                Text('Bạn chọn: ${_oneLine(options[chosen])}'),
              if (expected != null)
                Text('Đáp án đúng: ${_oneLine(options[expected])}'),
            ],
            if (answer['explanation'] case final String explanation)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  explanation,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.muted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
