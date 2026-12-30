import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/learning_illustration.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../guided_greeting/presentation/guided_greeting_config.dart';
import '../../guided_greeting/presentation/greeting_screen.dart';
import '../../guided_greeting/data/hsk4_content.dart';
import '../../home/presentation/today_lesson_card.dart';
import 'lesson_word_practice.dart';
import 'word_progress_panel.dart';
import 'vocabulary_coach_screen.dart';
import 'learning_plan_screen.dart';
import 'vocabulary_offline_screen.dart';
import '../data/vocabulary_offline_store.dart';
import '../domain/lesson_mistake.dart';
import 'lesson_word_preview.dart';
import '../domain/path_models.dart';
import '../data/path_repositories.dart';

Future<void> _open(BuildContext context, String title, Widget screen) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: screen,
                ),
              ),
            ),
          ),
        ),
      ),
    );

class VocabularyPathEntry extends StatefulWidget {
  const VocabularyPathEntry({
    required this.repository,
    required this.targetLevel,
    required this.soundEnabled,
    this.guided,
    this.onStudied,
    super.key,
  });
  final PathRepository repository;
  final int targetLevel;
  final bool soundEnabled;
  final GuidedGreetingConfig? guided;

  /// Called when the learner comes back from a lesson.
  final VoidCallback? onStudied;

  @override
  State<VocabularyPathEntry> createState() => _VocabularyPathEntryState();
}

class _VocabularyPathEntryState extends State<VocabularyPathEntry> {
  int guidedRefresh = 0;
  bool opening = false;
  late Future<PathCatalog> catalog = widget.repository.catalog();

  @override
  void didUpdateWidget(VocabularyPathEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      catalog = widget.repository.catalog();
    }
  }

  Future<void> launch(String? resume) async {
    if (opening) return;
    setState(() => opening = true);
    final repository = widget.repository;
    try {
      await _launch(repository, resume);
    } finally {
      if (mounted) {
        final changed = !identical(repository, widget.repository);
        final updated = changed ? catalog : repository.catalog();
        setState(() {
          opening = false;
          catalog = updated;
          guidedRefresh++;
        });
        widget.onStudied?.call();
      }
    }
  }

  Future<void> _launch(PathRepository repository, String? resume) async {
    if (resume == null) {
      await _open(
        context,
        'Lộ trình từ vựng',
        VocabularyPathCatalog(
          repository: repository,
          targetLevel: widget.targetLevel,
          soundEnabled: widget.soundEnabled,
          guided: widget.guided,
        ),
      );
    } else {
      await _open(
        context,
        'Học từ vựng',
        VocabularyPathLesson(
          repository: repository,
          id: resume,
          soundEnabled: widget.soundEnabled,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PathCatalog>(
    future: catalog,
    builder: (context, snapshot) {
      final level = widget.targetLevel.clamp(1, 6);
      final guide = guidedCourses.containsKey(level) ? widget.guided : null;
      final result = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      final lessons =
          result?.lessons.where((lesson) => lesson.level == level) ?? [];
      final current = result?.resumeForLevel(level);
      final suggested = level == 1 || guide != null
          ? null
          : lessons
                .where((lesson) => lesson.progress.score == null)
                .firstOrNull;
      if (guide == null || current != null) {
        return _pathEntry(context, level, current, suggested);
      }
      return GuidedGreetingEntry(
        key: ValueKey(guidedRefresh),
        config: guide,
        soundEnabled: widget.soundEnabled,
        level: level,
        onBrowse: () => launch(null),
        onStudied: widget.onStudied,
      );
    },
  );

  Widget _pathEntry(
    BuildContext context,
    int level,
    PathLesson? current,
    PathLesson? suggested,
  ) {
    final primary = current ?? suggested;

    Widget content(List<PathWord> words) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TodayLessonCard(
          label: 'HSK ${primary?.level ?? level}',
          title: primary?.title ?? 'Lộ trình từ vựng',
          description: primary == null
              ? 'Mục tiêu HSK $level · Chọn bài theo chủ đề'
              : '${primary.wordCount} từ trong bài',
          word: words.firstOrNull?.hanzi,
          browseAction: primary == null
              ? null
              : TextButton(
                  onPressed: opening ? null : () => launch(null),
                  child: const Text('Đổi bài'),
                ),
          actions: [
            FilledButton(
              onPressed: opening ? null : () => launch(primary?.id),
              child: Text(switch ((current, suggested)) {
                (_, _) when current != null => 'Tiếp tục bài đang học',
                (_, PathLesson()) => 'Bắt đầu bài',
                _ => 'Chọn cấp và bài học',
              }),
            ),
          ],
        ),
        LessonWordPreview(words: words, soundEnabled: widget.soundEnabled),
      ],
    );

    if (primary == null || primary.words.isNotEmpty) {
      return content(primary?.words ?? const []);
    }
    return _HomeLessonDetail(
      key: ValueKey((widget.repository, primary.id, primary.revision)),
      repository: widget.repository,
      lessonId: primary.id,
      builder: content,
    );
  }
}

class _HomeLessonDetail extends StatefulWidget {
  const _HomeLessonDetail({
    required this.repository,
    required this.lessonId,
    required this.builder,
    super.key,
  });

  final PathRepository repository;
  final String lessonId;
  final Widget Function(List<PathWord>) builder;

  @override
  State<_HomeLessonDetail> createState() => _HomeLessonDetailState();
}

class _HomeLessonDetailState extends State<_HomeLessonDetail> {
  late final Future<PathLesson> _lesson = widget.repository.lesson(
    widget.lessonId,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<PathLesson>(
    future: _lesson,
    builder: (_, snapshot) => widget.builder(snapshot.data?.words ?? const []),
  );
}

class VocabularyPathCatalog extends StatefulWidget {
  const VocabularyPathCatalog({
    required this.repository,
    required this.targetLevel,
    required this.soundEnabled,
    this.guided,
    super.key,
  });
  final PathRepository repository;
  final int targetLevel;
  final bool soundEnabled;
  final GuidedGreetingConfig? guided;
  @override
  State<VocabularyPathCatalog> createState() => _VocabularyPathCatalogState();
}

class _VocabularyPathCatalogState extends State<VocabularyPathCatalog> {
  late Future<PathCatalog> catalog = widget.repository.catalog();
  late int level = widget.targetLevel.clamp(1, 6);

  void reload() {
    final updated = widget.repository.catalog();
    setState(() {
      catalog = updated;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PathCatalog>(
    future: catalog,
    builder: (_, snapshot) {
      final result = snapshot.data;
      final list = result?.lessons.where((item) => item.level == level) ?? [];
      final hasGuided =
          guidedCourses.containsKey(level) && widget.guided != null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Chọn cấp HSK'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 1; i <= 6; i++)
                ChoiceChip(
                  label: Text('HSK $i'),
                  selected: level == i,
                  onSelected: (_) => setState(() => level = i),
                ),
            ],
          ),
          if (widget.repository case final OnlinePathRepository online) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                await _open(
                  context,
                  'Khảo sát từ vựng',
                  Builder(
                    builder: (routeContext) => VocabularyPlacement(
                      api: online.api,
                      onLevel: (recommended) {
                        setState(() => level = recommended);
                        Navigator.of(routeContext).pop();
                      },
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.assignment_outlined),
              label: const Text('Khảo sát trình độ'),
            ),
            const SizedBox(height: 8),
            if (online.owner != null)
              OutlinedButton.icon(
                onPressed: () => _open(
                  context,
                  'Gói từ vựng offline',
                  VocabularyOfflineScreen(
                    store: VocabularyOfflineStore(
                      owner: online.owner!,
                      api: online.api,
                    ),
                    soundEnabled: widget.soundEnabled,
                    initialLevel: level,
                  ),
                ),
                icon: const Icon(Icons.download_for_offline_outlined),
                label: const Text('Bài từ vựng đã tải'),
              ),
          ],
          const SizedBox(height: 20),
          if (hasGuided) ...[
            GuidedGreetingEntry(
              config: widget.guided!,
              soundEnabled: widget.soundEnabled,
              level: level,
            ),
            const SizedBox(height: 12),
          ],
          if (result == null)
            (snapshot.hasError
                ? _LoadError(snapshot.error, reload)
                : const Center(child: CircularProgressIndicator()))
          else if (list.isEmpty && !hasGuided)
            const Text('Chưa có bài công bố cho cấp này.'),
          if (widget.repository
              case OnlinePathRepository(owner: final String owner)
              when !const bool.fromEnvironment('dart.vm.product') &&
                  result != null &&
                  list.isEmpty &&
                  owner.trim().isNotEmpty)
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: Text('Học thử HSK $level'),
              subtitle: const Text(
                'Bài mẫu chưa duyệt · Tiến độ chỉ lưu trên máy',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(
                context,
                'Lộ trình học thử',
                VocabularyPathCatalog(
                  repository: DevPathRepository(owner),
                  targetLevel: level,
                  soundEnabled: widget.soundEnabled,
                ),
              ),
            ),
          for (final lesson in list)
            LearnerTile(
              leading: lesson.progress.score == null
                  ? const ToneIcon(Icons.menu_book_rounded)
                  : const ToneIcon(Icons.check_rounded, tone: HanyuTone.green),
              title: lesson.title,
              subtitle: [
                '${lesson.wordCount} từ',
                if (lesson.sample) 'Bài mẫu trên thiết bị · chưa kiểm duyệt',
                if (result!.pendingLessonIds.contains(lesson.id))
                  'Chờ đồng bộ'
                else if (lesson.progress.draft != null ||
                    result.resume == lesson.id)
                  'Đang học'
                else
                  lesson.progress.score == null ? 'Chưa học' : 'Đã hoàn thành',
              ].join(' · '),
              onTap: () async {
                await _open(
                  context,
                  'Học từ vựng',
                  VocabularyPathLesson(
                    id: lesson.id,
                    repository: widget.repository,
                    soundEnabled: widget.soundEnabled,
                  ),
                );
                if (mounted) reload();
              },
            ),
          if (result != null && result.history.isNotEmpty) ...[
            const SizedBox(height: 24),
            const SectionTitle('Bài đã hoàn thành'),
            const SizedBox(height: 5),
            for (final item in result.history)
              LearnerTile(
                leading: const ToneIcon(
                  Icons.history_rounded,
                  tone: HanyuTone.indigo,
                ),
                title:
                    item['title'] as String? ??
                    result.lessons
                        .where((l) => l.id == item['id'])
                        .firstOrNull
                        ?.title ??
                    'Bài đã lưu trong lịch sử',
                subtitle:
                    '${item['score']}/${item['question_count'] ?? 5} câu đúng',
              ),
          ],
        ],
      );
    },
  );
}

class VocabularyPathLesson extends StatefulWidget {
  const VocabularyPathLesson({
    required this.id,
    required this.repository,
    required this.soundEnabled,
    super.key,
  });
  final String id;
  final PathRepository repository;
  final bool soundEnabled;

  @override
  State<VocabularyPathLesson> createState() => _VocabularyPathLessonState();
}

class _VocabularyPathLessonState extends State<VocabularyPathLesson> {
  PathLesson? lesson;
  PathProgress progress = const PathProgress();
  Object? error;
  bool busy = false;
  bool savingWord = false;
  final saved = <String>{};
  Future<PathProgress> Function()? pendingWrite;
  PathDraft? pendingDraft;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool discard = false}) async {
    setState(() {
      busy = true;
      error = null;
      pendingWrite = null;
      pendingDraft = null;
    });
    try {
      var staged = await widget.repository.pending(widget.id);
      if (discard && staged != null) {
        await widget.repository.discardPending(widget.id, staged.key);
        staged = null;
      }
      final value = await widget.repository.lesson(widget.id);
      if (!mounted) return;
      final pending = staged;
      setState(() {
        lesson = value;
        progress = value.progress;
        if (pending != null && pending.revision == value.revision) {
          pendingDraft = pending.draft;
          pendingWrite = () =>
              widget.repository.retryPending(widget.id, pending);
          error = const PathError('Có thay đổi chưa đồng bộ. Hãy thử lưu lại.');
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(PathDraft draft) async {
    final version = progress.version;
    final key = const Uuid().v4();
    final current = lesson!;
    setState(() {
      pendingDraft = draft;
      pendingWrite = () => widget.repository.save(current, version, draft, key);
    });
    await flush();
  }

  Future<void> submit(List<int> answers) async {
    final version = progress.version;
    final key = const Uuid().v4();
    final current = lesson!;
    setState(
      () =>
          pendingWrite = () =>
              widget.repository.submit(current, version, answers, key),
    );
    await flush();
  }

  Future<void> flush() async {
    final write = pendingWrite;
    if (write == null || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = await write();
      if (!mounted) return;
      setState(() {
        progress = value;
        pendingWrite = null;
        pendingDraft = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remember(PathWord word) async {
    setState(() => savingWord = true);
    try {
      await widget.repository.saveWord(lesson!, word);
      if (mounted) setState(() => saved.add(word.id));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_message(e))));
    } finally {
      if (mounted) setState(() => savingWord = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = lesson;
    if (item == null) {
      return error == null
          ? const Center(child: CircularProgressIndicator())
          : _LoadError(error, load);
    }
    final stage = pendingDraft ?? progress.draft;
    final unavailable = error is PathError && (error! as PathError).reload;
    final canAct = !busy && pendingWrite == null && !unavailable;
    final content = stage == null && progress.score != null
        ? _result(item, progress.score!, canAct)
        : stage?.inQuiz == true
        ? _quiz(item, stage!, canAct)
        : _word(item, stage?.index ?? 0, canAct);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(item.title, style: Theme.of(context).textTheme.headlineSmall),
        if (item.sample) const Text('Bài mẫu trên thiết bị · chưa kiểm duyệt'),
        const SizedBox(height: 16),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          _LoadError(
            error,
            unavailable
                ? () => load(discard: true)
                : pendingWrite == null
                ? load
                : flush,
            label: unavailable ? 'Tải tiến độ mới nhất' : 'Thử lưu lại',
          ),
        content,
      ],
    );
  }

  Widget _word(PathLesson lesson, int index, bool enabled) {
    final word = lesson.words[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Từ ${index + 1} / ${lesson.words.length}'),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: (index + 1) / lesson.words.length,
          ),
        ),
        const SizedBox(height: 10),
        LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: WordHeading(
                  hanzi: word.hanzi,
                  pinyin: word.pinyin,
                  meaning: word.meaning,
                  action: PronunciationButton(
                    key: ValueKey(word.id),
                    hanzi: word.hanzi,
                    soundEnabled: widget.soundEnabled,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (word.partOfSpeech case final part?) Text(part),
              if (word.studyDetails?['radical'] case final String radical)
                Text('Bộ thủ: $radical'),
              if (word.studyDetails?['structure'] case final String structure)
                Text('Cấu tạo: $structure'),
              if (word.studyDetails?['related'] case final List relations)
                for (final row in relations.cast<Json>())
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text("${row['hanzi']} · ${row['pinyin']}"),
                    subtitle: Text(
                      "${switch (row['kind']) {
                        'synonym' => 'Đồng nghĩa',
                        'antonym' => 'Trái nghĩa',
                        _ => 'Dễ nhầm',
                      }} · ${row['vietnamese']}",
                    ),
                    trailing: PronunciationButton(
                      hanzi: row['hanzi'] as String,
                      soundEnabled: widget.soundEnabled,
                    ),
                  ),
              if (widget.repository case final OnlinePathRepository online)
                if (word.illustration case final Json image) ...[
                  const SizedBox(height: 12),
                  LearningIllustration(api: online.api, image: image),
                  const SizedBox(height: 12),
                ],
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          word.example,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(word.translation),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  PronunciationButton(
                    hanzi: word.example,
                    soundEnabled: widget.soundEnabled,
                    label: 'Nghe câu ví dụ',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (widget.repository case final OnlinePathRepository online)
                OutlinedButton.icon(
                  onPressed: enabled
                      ? () => _open(
                          context,
                          'Trợ giảng AI',
                          VocabularyCoachScreen(
                            api: online.api,
                            words: [
                              word,
                              ...lesson.words.where(
                                (item) => item.id != word.id,
                              ),
                            ],
                            level: lesson.level,
                            soundEnabled: widget.soundEnabled,
                          ),
                        )
                      : null,
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const Text('Giải thích và luyện cùng AI'),
                ),
              if (widget.repository is! DevPathRepository)
                TextButton(
                  onPressed: savingWord || saved.contains(word.id)
                      ? null
                      : () => remember(word),
                  child: Text(
                    saved.contains(word.id)
                        ? 'Đã lưu vào bộ ôn'
                        : 'Lưu vào bộ ôn',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        LessonWordPracticeButton(
          words: lesson.words,
          lessonRevisionKey: '${lesson.id}:v${lesson.revision}',
          imageApi: switch (widget.repository) {
            OnlinePathRepository(:final api) => api,
            _ => null,
          },
          soundEnabled: widget.soundEnabled,
          enabled: enabled,
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: enabled
              ? () => save(
                  index + 1 == lesson.words.length
                      ? const PathDraft('quiz', 0)
                      : PathDraft('words', index + 1),
                )
              : null,
          child: Text(
            index + 1 == lesson.words.length
                ? 'Làm bài kiểm tra'
                : 'Từ tiếp theo',
          ),
        ),
        TextButton(
          onPressed: enabled
              ? () => save(
                  index + 1 == lesson.words.length
                      ? const PathDraft('quiz', 0)
                      : PathDraft('words', index + 1),
                )
              : null,
          child: const Text('Đã biết từ này, bỏ qua'),
        ),
        if (index > 0)
          TextButton(
            onPressed: enabled
                ? () => save(PathDraft('words', index - 1))
                : null,
            child: const Text('Từ trước'),
          ),
      ],
    );
  }

  Widget _quiz(PathLesson lesson, PathDraft stage, bool enabled) {
    final q = lesson.questions[stage.index];
    final selected = stage.answers.length > stage.index
        ? stage.answers[stage.index]
        : null;
    final last = stage.index == lesson.questions.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Câu ${stage.index + 1} / ${lesson.questions.length}'),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: (stage.index + 1) / lesson.questions.length,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          q.kind == 'fill'
              ? 'Điền từ: ${q.prompt}'
              : '${q.hanzi} có nghĩa là gì?',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        for (final (index, label) in q.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ChoiceChip(
              label: Text(label),
              selected: selected == index,
              onSelected: enabled
                  ? (_) => save(
                      PathDraft('quiz', stage.index, [
                        ...stage.answers.take(stage.index),
                        index,
                      ]),
                    )
                  : null,
            ),
          ),
        FilledButton(
          onPressed: !enabled || selected == null
              ? null
              : () => last
                    ? submit(stage.answers)
                    : save(PathDraft('quiz', stage.index + 1, stage.answers)),
          child: Text(last ? 'Nộp bài' : 'Câu tiếp theo'),
        ),
      ],
    );
  }

  Widget _result(PathLesson lesson, int score, bool enabled) {
    final wrong = progress.assessment.where((item) => !item.isCorrect).toList();
    final review = <LessonMistake>[
      for (final item in wrong)
        if (lesson.words.where((word) => word.id == item.entryId).firstOrNull
            case final word?)
          LessonMistake(
            revisionKey: '${lesson.id}:v${lesson.revision}',
            kind: item.kind == 'fill'
                ? LessonMistakeKind.fill
                : LessonMistakeKind.meaning,
            word: word,
            options: item.options,
            chosen: item.options[item.selected],
            correct: item.options[item.correct],
            at: DateTime.now().toUtc(),
          ),
    ];
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: FigmaIcon(FigmaGlyph.trophy),
          ),
          Text(
            'Đã hoàn thành bài',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            '$score/${lesson.questions.length} câu đúng',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          if (!lesson.sample)
            WordProgressPanel(
              revisionKey: '${lesson.id}:v${lesson.revision}',
              words: lesson.words,
            ),
          if (wrong.isNotEmpty) ...[
            Text(
              'Xem lại câu sai',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final item in wrong)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.prompt ?? item.hanzi,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('Bạn chọn: ${item.options[item.selected]}'),
                    Text('Đáp án: ${item.options[item.correct]}'),
                  ],
                ),
              ),
            if (review.isNotEmpty)
              OutlinedButton(
                onPressed: () => openSavedLessonMistakes(
                  context,
                  entries: review,
                  soundEnabled: widget.soundEnabled,
                ),
                child: const Text('Luyện lại câu sai'),
              ),
            const SizedBox(height: 12),
          ],
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Về danh sách bài'),
          ),
          OutlinedButton(
            onPressed: enabled ? () => save(const PathDraft('quiz', 0)) : null,
            child: const Text('Làm lại phần kiểm tra'),
          ),
        ],
      ),
    );
  }
}

String _message(Object? error) =>
    error is PathError ? error.message : 'Chưa hoàn tất thao tác. Hãy thử lại.';

class _LoadError extends StatelessWidget {
  const _LoadError(this.error, this.retry, {this.label = 'Thử lại'});
  final Object? error;
  final VoidCallback retry;
  final String label;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(liveRegion: true, child: Text(_message(error))),
      OutlinedButton(onPressed: retry, child: Text(label)),
      const SizedBox(height: 12),
    ],
  );
}
