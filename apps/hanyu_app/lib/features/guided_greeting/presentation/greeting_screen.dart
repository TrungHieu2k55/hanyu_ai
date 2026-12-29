import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../home/presentation/today_lesson_card.dart';
import '../../practice/domain/local_practice.dart';
import '../../practice/presentation/local_audio_player.dart';
import '../../practice/presentation/recording_controls.dart';
import '../../vocabulary_path/presentation/lesson_word_practice.dart';
import '../../vocabulary_path/presentation/lesson_word_preview.dart';
import '../../vocabulary_path/domain/path_models.dart';
import '../data/greeting_content.dart';
import '../domain/greeting_progress.dart';
import '../data/greeting_store.dart';
import 'guided_greeting_config.dart';
import '../data/hsk4_content.dart';

class GuidedGreetingEntry extends StatefulWidget {
  const GuidedGreetingEntry({
    required this.config,
    required this.soundEnabled,
    this.level = 1,
    this.onBrowse,
    this.onStudied,
    super.key,
  });

  final GuidedGreetingConfig config;
  final bool soundEnabled;
  final int level;
  final VoidCallback? onBrowse, onStudied;

  @override
  State<GuidedGreetingEntry> createState() => _GuidedGreetingEntryState();
}

class _GuidedGreetingEntryState extends State<GuidedGreetingEntry> {
  late Future<Map<GuidedLesson, GreetingProgress?>> progress = _loadCourse();

  bool opening = false;

  List<GuidedLesson> get _lessons => guidedCourses[widget.level]!;

  Future<Map<GuidedLesson, GreetingProgress?>> _loadCourse() async {
    final lessons = _lessons;
    final store = widget.config.store;
    final values = await Future.wait(
      lessons.map((lesson) => store.forLesson(lesson).load()),
    );
    return Map.fromIterables(lessons, values);
  }

  void _reload() {
    final updated = _loadCourse();
    setState(() {
      progress = updated;
    });
  }

  @override
  void didUpdateWidget(GuidedGreetingEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.level != widget.level ||
        oldWidget.config.store.key != widget.config.store.key) {
      progress = _loadCourse();
    }
  }

  Future<void> _open(BuildContext context, GuidedLesson lesson) async {
    if (opening) return;
    setState(() => opening = true);
    final config = widget.config;
    final soundEnabled = widget.soundEnabled;
    final level = widget.level;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _GuidedGreetingLesson(
            config: config,
            soundEnabled: soundEnabled,
            initialLesson: lesson,
            level: level,
          ),
        ),
      );
    } finally {
      if (mounted) {
        opening = false;
        _reload();
        widget.onStudied?.call();
      }
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<Map<GuidedLesson, GreetingProgress?>>(
    future: progress,
    builder: (context, snapshot) {
      final entries = snapshot.data ?? {};
      final next = _lessons
          .where((lesson) => entries[lesson]?.step != GreetingStep.summary)
          .firstOrNull;
      final completed = _lessons.where(
        (lesson) => entries[lesson]?.step == GreetingStep.summary,
      );
      final loading = snapshot.connectionState != ConnectionState.done;
      final ready = !loading && !snapshot.hasError;
      final active = ready ? next : null;
      final browse = widget.onBrowse;
      final lessonAction = active == null
          ? null
          : FilledButton(
              onPressed: opening ? null : () => _open(context, active),
              child: Text(
                entries[active] == null
                    ? 'Bắt đầu bài ${active.shortTitle}'
                    : 'Học tiếp bài ${active.shortTitle}',
              ),
            );

      if (browse != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TodayLessonCard(
              label: active == null
                  ? 'HSK ${widget.level}'
                  : 'HSK ${widget.level} · Bài ${_lessons.indexOf(active) + 1}',
              title: ready
                  ? active?.title ?? 'Đã học hết cụm bài'
                  : 'Bài tiếp theo',
              word: active?.words.firstOrNull?.hanzi,
              description: active?.id == greetingLesson.id
                  ? 'Chào hỏi và giới thiệu tên.'
                  : active?.objective,
              reply: active?.id == greetingLesson.id ? '我叫…' : null,
              browseAction: TextButton(
                onPressed: opening ? null : browse,
                child: const Text('Đổi bài'),
              ),
              progress: loading
                  ? const LinearProgressIndicator(
                      color: onBrand,
                      backgroundColor: Colors.white24,
                    )
                  : ready
                  ? _GuidedCourseProgress(
                      completed: completed.length,
                      total: _lessons.length,
                    )
                  : null,
              actions: [
                if (ready && active == null)
                  FilledButton(
                    onPressed: opening ? null : browse,
                    child: const Text('Xem lộ trình'),
                  ),
                if (snapshot.hasError)
                  FilledButton(
                    onPressed: _reload,
                    child: const Text('Tải lại tiến độ'),
                  ),
                ?lessonAction,
              ],
            ),
            if (active != null)
              LessonWordPreview(
                words: active.words,
                soundEnabled: widget.soundEnabled,
              ),
          ],
        );
      }

      return LearnerSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Lộ trình HSK ${widget.level}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(_lessons.map((lesson) => lesson.shortTitle).join(' → ')),
            const SizedBox(height: 8),
            if (loading)
              const LinearProgressIndicator()
            else if (snapshot.hasError)
              OutlinedButton(
                onPressed: _reload,
                child: const Text('Tải lại tiến độ'),
              )
            else ...[
              Text('Đã hoàn thành ${completed.length}/${_lessons.length} bài'),
              if (active != null && lessonAction != null) ...[
                Text(
                  active.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(active.objective),
                const SizedBox(height: 12),
                lessonAction,
              ],
              for (final lesson in completed)
                TextButton(
                  onPressed: opening ? null : () => _open(context, lesson),
                  child: Text('Xem tổng kết bài ${lesson.shortTitle}'),
                ),
            ],
          ],
        ),
      );
    },
  );
}

class _GuidedCourseProgress extends StatelessWidget {
  const _GuidedCourseProgress({required this.completed, required this.total});

  final int completed, total;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    alignment: WrapAlignment.spaceBetween,
    spacing: 12,
    runSpacing: 6,
    children: [
      Text(
        '$completed/$total bài hoàn thành',
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: onBrandMuted),
      ),
      ExcludeSemantics(
        child: SizedBox(
          width: 96,
          child: Row(
            children: [
              for (var index = 0; index < total; index++)
                Expanded(
                  child: Container(
                    height: 4,
                    margin: EdgeInsets.only(left: index == 0 ? 0 : 4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: index < completed ? onBrand : Colors.white38,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _GuidedGreetingLesson extends StatefulWidget {
  const _GuidedGreetingLesson({
    required this.config,
    required this.initialLesson,
    required this.level,
    required this.soundEnabled,
  });
  final GuidedGreetingConfig config;
  final bool soundEnabled;

  final GuidedLesson initialLesson;
  final int level;

  @override
  State<_GuidedGreetingLesson> createState() => _GuidedGreetingLessonState();
}

class _GuidedGreetingLessonState extends State<_GuidedGreetingLesson> {
  GreetingProgress? progress;
  late GuidedLesson lesson = widget.initialLesson;
  GreetingStore get _store => widget.config.store.forLesson(lesson);

  GuidedLesson? get _nextLesson {
    final lessons = guidedCourses[widget.level]!;
    final nextIndex = lessons.indexOf(lesson) + 1;
    return nextIndex < lessons.length ? lessons[nextIndex] : null;
  }

  Future<void> _advance(GuidedLesson next) => _run(() async {
    final loaded = await widget.config.store.forLesson(next).load();
    if (!mounted) return;
    lesson = next;
    progress = loaded ?? const GreetingProgress();
    choice = null;
    recorded = null;
    showSample = false;
    noScenario = false;
    practiceInput.clear();
    selectedWords.clear();
    savedWords.clear();
  }, failure: 'Chưa mở được bài tiếp theo. Hãy thử lại.');

  late final Future<Set<String>> assets = _installedAudio();
  final practiceInput = TextEditingController();
  final selectedWords = <PathWord>{};
  final savedWords = <PathWord>{};
  int? choice;
  String? error;
  bool busy = false, recording = false, showSample = false;
  bool noScenario = false;
  LocalMediaInput? recorded;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => _run(() async {
    progress = await _store.load() ?? const GreetingProgress();
  }, failure: 'Chưa đọc được tiến độ bài học. Hãy thử lại.');

  Future<void> _run(
    Future<void> Function() action, {
    required String failure,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) error = failure;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _write(GreetingProgress next) async {
    await _store.save(next);
    if (!mounted) return;
    if (progress?.step != next.step || progress?.index != next.index) {
      choice = null;
      recorded = null;
      practiceInput.clear();
    }
    progress = next;
  }

  void _save(GreetingProgress next) =>
      _run(() => _write(next), failure: 'Chưa lưu được bước này. Hãy thử lại.');

  Future<Set<String>> _installedAudio() async {
    try {
      return (await AssetManifest.loadFromAssetBundle(rootBundle))
          .listAssets()
          .toSet();
    } catch (_) {
      return const {};
    }
  }

  Widget _audio(GreetingLine line, {bool enabled = true}) {
    final asset = 'assets/dev_guided_audio/${line.audio}';
    return FutureBuilder<Set<String>>(
      future: assets,
      builder: (_, snapshot) => snapshot.data?.contains(asset) == true
          ? LocalAudioPlayer(
              key: ValueKey(asset),
              asset: asset,
              enabled: enabled && widget.soundEnabled,
            )
          : PronunciationButton(
              key: ValueKey(line.hanzi),
              hanzi: line.hanzi,
              soundEnabled: enabled && widget.soundEnabled,
              label: 'Nghe mẫu',
            ),
    );
  }

  Widget _line(GreetingLine line) => LearnerSurface(
    color: context.hanyu.soft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(line.hanzi, style: Theme.of(context).textTheme.headlineSmall),
        Text(line.pinyin, style: TextStyle(color: context.hanyu.interactive)),
        Text(line.meaning),
      ],
    ),
  );

  List<Widget> _words(GreetingProgress current) {
    final word = lesson.words[current.index];
    final last = current.index == lesson.words.length - 1;
    return [
      if (current.index == 0 && lesson.recap != null) Text(lesson.recap!),
      Text('Từ ${current.index + 1}/${lesson.words.length}'),
      LearnerSurface(
        color: context.hanyu.soft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(word.hanzi, style: Theme.of(context).textTheme.displaySmall),
            Text(
              word.pinyin,
              style: TextStyle(color: context.hanyu.interactive),
            ),
            Text(word.meaning),
            PronunciationButton(
              hanzi: word.hanzi,
              soundEnabled: widget.soundEnabled,
            ),
          ],
        ),
      ),
      _line(lesson.example(word)),
      OutlinedButton.icon(
        onPressed: busy || savedWords.contains(word)
            ? null
            : () => _saveWords([word]),
        icon: Icon(
          savedWords.contains(word) ? Icons.check : Icons.bookmark_add_outlined,
        ),
        label: Text(
          savedWords.contains(word) ? 'Đã lưu vào bộ ôn' : 'Lưu để ôn',
        ),
      ),
      if (last) Text(lesson.pattern),
      FilledButton(
        onPressed: busy
            ? null
            : () => _save(
                current.update(
                  step: last ? GreetingStep.listening : GreetingStep.words,
                  index: last ? 0 : current.index + 1,
                ),
              ),
        child: Text(last ? 'Sang phần nghe' : 'Từ tiếp theo'),
      ),
      if (current.index > 0)
        TextButton(
          onPressed: busy
              ? null
              : () => _save(current.update(index: current.index - 1)),
          child: const Text('Từ trước'),
        ),
      LessonWordPracticeButton(
        words: lesson.words,
        soundEnabled: widget.soundEnabled,
        enabled: !busy,
      ),
    ];
  }

  List<Widget> _listening(GreetingProgress current) {
    final exercise = lesson.listening[current.index];
    final answer = current.answers[current.index];
    final last = current.index == lesson.listening.length - 1;
    final nextStep = lesson.reading == null
        ? GreetingStep.speaking
        : GreetingStep.reading;
    return [
      Text('Câu ${current.index + 1}/${lesson.listening.length}'),
      Text(exercise.prompt, style: Theme.of(context).textTheme.titleLarge),
      _audio(exercise.line),
      _choices(exercise.choices, answer),
      if (answer == null)
        FilledButton(
          onPressed: busy || choice == null
              ? null
              : () => _save(
                  current.update(
                    answers: {...current.answers, current.index: choice!},
                  ),
                ),
          child: const Text('Xác nhận đáp án'),
        )
      else ...[
        Text(
          answer == exercise.answer
              ? 'Chính xác'
              : 'Đáp án đúng · ${exercise.choices[exercise.answer]}',
        ),
        _line(exercise.line),
        FilledButton(
          onPressed: busy
              ? null
              : () => _save(
                  current.update(
                    step: last ? nextStep : GreetingStep.listening,
                    index: last ? 0 : current.index + 1,
                  ),
                ),
          child: Text(
            last
                ? (nextStep == GreetingStep.reading
                      ? 'Sang phần đọc'
                      : 'Sang phần nói')
                : 'Câu tiếp theo',
          ),
        ),
      ],
    ];
  }

  Widget _choices(List<String> labels, int? answer) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (index, label) in labels.indexed)
        ChoiceChip(
          label: Text(label),
          selected: (answer ?? choice) == index,
          onSelected: busy || answer != null
              ? null
              : (_) => setState(() => choice = index),
        ),
    ],
  );

  List<Widget> _reading(GreetingProgress current) {
    final exercise = lesson.reading!;
    final answer = current.readingAnswer;
    return [
      LearnerSurface(child: Text(exercise.passage)),
      Text(exercise.prompt, style: Theme.of(context).textTheme.titleLarge),
      _choices(exercise.choices, answer),
      if (answer == null)
        FilledButton(
          onPressed: busy || choice == null
              ? null
              : () => _save(current.update(readingAnswer: choice)),
          child: const Text('Xác nhận đáp án'),
        )
      else ...[
        Text(
          answer == exercise.answer
              ? 'Chính xác'
              : 'Đáp án đúng · ${exercise.choices[exercise.answer]}',
        ),
        FilledButton(
          onPressed: busy
              ? null
              : () => _save(current.update(step: GreetingStep.speaking)),
          child: const Text('Sang phần nói'),
        ),
      ],
    ];
  }

  List<Widget> _speaking(GreetingProgress current) => [
    _line(lesson.sample),
    _audio(lesson.sample, enabled: !recording),
    RecordingControls(
      enabled: !busy,
      recordedMessage: 'Bản thu tạm đã sẵn sàng để nghe lại.',
      onRecording: (active) => setState(() => recording = active),
      onRecorded: (input) => setState(() => recorded = input),
    ),
    if (recorded case final input?)
      LocalAudioPlayer(
        key: ValueKey(input.id),
        input: input,
        enabled: !recording,
      ),
    TextField(
      controller: practiceInput,
      enabled: !recording && !busy,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: lesson == greetingLesson
            ? 'Hoặc nhập câu giới thiệu'
            : 'Hoặc nhập câu nói lại',
      ),
    ),
    FilledButton(
      onPressed:
          busy ||
              recording ||
              (recorded == null && practiceInput.text.trim().isEmpty)
          ? null
          : () => _save(
              current.update(
                step: GreetingStep.practice,
                speaking: practiceInput.text.trim().isNotEmpty
                    ? GreetingSpeaking.typed
                    : GreetingSpeaking.recorded,
              ),
            ),
      child: const Text('Sang phần thực hành'),
    ),
    TextButton(
      onPressed: busy || recording
          ? null
          : () => _save(
              current.update(
                step: GreetingStep.practice,
                speaking: GreetingSpeaking.skipped,
              ),
            ),
      child: const Text('Bỏ qua phần nói lại'),
    ),
  ];

  Future<void> _practiceAi(GreetingProgress current) => _run(() async {
    final intent = current.intent ?? const Uuid().v4();
    if (current.intent == null) await _write(current.update(intent: intent));
    if (!mounted) return;
    final id =
        current.sessionId ?? await widget.config.startConversation!(intent);
    if (!mounted) return;
    if (id == null) {
      noScenario = true;
      showSample = true;
      return;
    }
    if (progress!.sessionId != id) {
      await _write(progress!.update(sessionId: id));
    }
    if (!mounted) return;
    final done = await widget.config.openConversation!(context, id);
    if (mounted && done) {
      await _write(
        progress!.update(
          step: GreetingStep.intro,
          practice: GreetingPractice.ai,
        ),
      );
    }
  }, failure: 'Chưa kết nối được hội thoại. Hãy thử lại hoặc luyện theo mẫu.');

  List<Widget> _practice(GreetingProgress current) => [
    Text(lesson.objective),
    if (lesson == greetingLesson &&
        widget.config.startConversation != null &&
        widget.config.openConversation != null)
      FilledButton(
        onPressed: busy ? null : () => _practiceAi(current),
        child: Text(
          current.sessionId == null
              ? 'Thực hành với AI'
              : 'Mở lại hội thoại AI',
        ),
      ),
    if (noScenario) const Text('Chưa có tình huống chào hỏi được công bố.'),
    if (!showSample)
      OutlinedButton(
        onPressed: busy ? null : () => setState(() => showSample = true),
        child: const Text('Luyện theo mẫu'),
      ),
    if (showSample) ...[
      const Text('Luyện theo mẫu'),
      _line(lesson.opening),
      _audio(lesson.opening),
      Text(lesson.pattern),
      TextField(
        controller: practiceInput,
        enabled: !busy,
        onChanged: (_) => setState(() => error = null),
        decoration: InputDecoration(
          labelText: lesson == greetingLesson
              ? 'Nhập câu giới thiệu'
              : 'Nhập lời đáp của bạn',
        ),
      ),
      if (lesson.checkAnswer(practiceInput.text)) ...[
        _line(lesson.reply),
        _audio(lesson.reply),
      ],
      FilledButton(
        onPressed: busy || practiceInput.text.trim().isEmpty
            ? null
            : () {
                if (!lesson.checkAnswer(practiceInput.text)) {
                  setState(() => error = 'Hãy thử lại với mẫu câu vừa học.');
                  return;
                }
                _save(
                  current.update(
                    step: GreetingStep.intro,
                    practice: GreetingPractice.sample,
                  ),
                );
              },
        child: const Text('Hoàn thành luyện mẫu'),
      ),
    ],
  ];

  List<Widget> _intro(GreetingProgress current) => [
    Text(lesson.task),
    LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Câu hỏi', style: Theme.of(context).textTheme.titleMedium),
          Text(lesson.taskQuestion),
        ],
      ),
    ),
    if (current.introHintShown)
      LearnerSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mẫu câu', style: Theme.of(context).textTheme.titleMedium),
            Text(lesson.sample.hanzi),
            Text(lesson.sample.meaning),
          ],
        ),
      ),
    TextField(
      controller: practiceInput,
      enabled: !busy,
      maxLines: null,
      onChanged: (_) => setState(() => error = null),
      decoration: InputDecoration(
        labelText: lesson == greetingLesson
            ? 'Câu giới thiệu của bạn'
            : 'Câu trả lời của bạn',
        hintText: 'Nhập câu bằng tiếng Trung',
      ),
    ),
    FilledButton(
      onPressed: busy || practiceInput.text.trim().isEmpty
          ? null
          : () {
              if (!lesson.checkAnswer(practiceInput.text)) {
                _run(() async {
                  if (!current.introNeedsReview) {
                    await _write(current.update(introNeedsReview: true));
                  }
                  if (mounted) {
                    error = lesson == greetingLesson
                        ? 'Hãy kiểm tra câu giới thiệu tên rồi thử lại.'
                        : 'Câu này chưa khớp mẫu đã học. Hãy thử lại hoặc xem gợi ý.';
                  }
                }, failure: 'Chưa lưu được lần thử. Hãy thử lại.');
                return;
              }
              _finishIntro(
                current,
                current.introHintShown
                    ? GreetingIntroResult.hinted
                    : GreetingIntroResult.independent,
              );
            },
      child: const Text('Kiểm tra câu'),
    ),
    if (!current.introHintShown)
      OutlinedButton(
        onPressed: busy
            ? null
            : () => _save(current.update(introHintShown: true)),
        child: const Text('Xem gợi ý'),
      ),
    TextButton(
      onPressed: busy
          ? null
          : () => _finishIntro(current, GreetingIntroResult.skipped),
      child: Text(
        lesson == greetingLesson ? 'Bỏ qua tự giới thiệu' : 'Bỏ qua bài tự làm',
      ),
    ),
  ];

  void _finishIntro(GreetingProgress current, GreetingIntroResult result) {
    FocusScope.of(context).unfocus();
    _save(current.update(step: GreetingStep.summary, introResult: result));
  }

  void _saveWords(Iterable<PathWord> words) => _run(() async {
    for (final word in words) {
      await widget.config.saveWord(word);
      if (!mounted) return;
      savedWords.add(word);
      selectedWords.remove(word);
    }
  }, failure: 'Còn từ chưa lưu được. Hãy thử lại.');

  List<Widget> _summary(GreetingProgress current) {
    final score = current.answers.entries
        .where((e) => lesson.listening[e.key].answer == e.value)
        .length;
    final reading = lesson.reading;
    final readingCorrect =
        reading != null && current.readingAnswer == reading.answer;
    final review = {
      if (reading != null && current.readingAnswer != null && !readingCorrect)
        ...reading.review,
      for (final answer in current.answers.entries)
        if (lesson.listening[answer.key].answer != answer.value)
          ...lesson.listening[answer.key].review,
      if (current.introNeedsReview ||
          current.introResult == GreetingIntroResult.hinted)
        ...lesson.review,
    };
    return [
      if (_nextLesson == null) Text('Hoàn thành cụm học HSK ${widget.level}'),
      Text('Nghe hiểu · $score/${lesson.listening.length} câu đúng'),
      if (reading != null && current.readingAnswer != null)
        Text(
          readingCorrect
              ? 'Đọc hiểu · 1/1 câu đúng'
              : 'Đọc hiểu · 0/1 câu đúng',
        ),
      if (current.speaking case final speaking?)
        Text('Nói lại · ${speaking.label}'),
      if (current.practice case final practice?) Text(practice.label),
      if (current.introResult case final result?)
        Text(
          '${lesson == greetingLesson ? 'Tự giới thiệu' : 'Nhiệm vụ'} · ${result.label}',
        ),
      if (review.isNotEmpty)
        const Text('Các từ có nhãn Gợi ý ôn liên quan đến phần cần luyện lại.'),
      Text(
        'Chọn từ để đưa vào bộ ôn',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const Text('Từ đã lưu sẽ xuất hiện trong Ôn tập khi đến hạn.'),
      for (final word in lesson.words)
        CheckboxListTile(
          value: selectedWords.contains(word) || savedWords.contains(word),
          title: Text('${word.hanzi} · ${word.pinyin}'),
          subtitle: Text(
            savedWords.contains(word)
                ? 'Đã lưu vào bộ ôn'
                : [
                    word.meaning,
                    if (review.contains(word.hanzi)) 'Gợi ý ôn',
                  ].join(' · '),
          ),
          onChanged: busy || savedWords.contains(word)
              ? null
              : (selected) => setState(() {
                  if (selected == true) {
                    selectedWords.add(word);
                  } else {
                    selectedWords.remove(word);
                  }
                }),
        ),
      FilledButton(
        onPressed: busy || selectedWords.isEmpty
            ? null
            : () => _saveWords(selectedWords.toList()),
        child: const Text('Lưu vào bộ ôn'),
      ),
      if (_nextLesson case final next?)
        OutlinedButton(
          onPressed: busy ? null : () => _advance(next),
          child: Text('Học bài ${next.shortTitle}'),
        ),
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Đóng bài'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final current = progress;
    final step = current?.step;
    final steps = GreetingStep.values
        .where((step) => step != GreetingStep.reading || lesson.reading != null)
        .toList();
    final children = current == null
        ? <Widget>[
            if (!busy)
              FilledButton(onPressed: _load, child: const Text('Thử lại')),
          ]
        : switch (current.step) {
            GreetingStep.words => _words(current),
            GreetingStep.listening => _listening(current),
            GreetingStep.reading => _reading(current),
            GreetingStep.speaking => _speaking(current),
            GreetingStep.practice => _practice(current),
            GreetingStep.intro => _intro(current),
            GreetingStep.summary => _summary(current),
          };
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(lesson.title)),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 660),
              child: SingleChildScrollView(
                key: ValueKey((lesson.id, step, current?.index)),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (step != null) ...[
                      Text(
                        'HSK ${widget.level} · Bước ${steps.indexOf(step) + 1}/${steps.length}',
                        style: TextStyle(color: context.hanyu.interactive),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        step == GreetingStep.intro && lesson != greetingLesson
                            ? 'Tự làm'
                            : step.label,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 12),
                      if (step == GreetingStep.words) Text(lesson.objective),
                      const Text('Bài mẫu · Chưa kiểm duyệt'),
                    ],
                    if (busy) const LinearProgressIndicator(),
                    if (error case final message?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    for (final child in children) ...[
                      const SizedBox(height: 12),
                      child,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    practiceInput.dispose();
    super.dispose();
  }
}
