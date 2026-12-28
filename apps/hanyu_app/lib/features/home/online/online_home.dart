import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../content/online/online_library.dart';
import '../../guided_greeting/data/greeting_store.dart';
import '../../guided_greeting/online/online_guided_greeting.dart';
import '../../vocabulary_path/domain/path_models.dart';
import '../../vocabulary_path/presentation/path_screens.dart';
import '../../vocabulary_path/presentation/study_level_button.dart';
import '../presentation/today_checklist.dart';
import 'today_card.dart';

/// What the first page reads, so the app can ask before the page is built.
const onlineHomeReads = [
  '/v1/reviews/queue',
  '/v1/study/vocabulary-plan',
  '/v1/study/today',
  '/v1/dashboard',
  '/v1/study/vocabulary-path',
];

/// The learner's first page: what to do today, then today's lesson.
class OnlineHome extends StatefulWidget {
  const OnlineHome({
    required this.api,
    required this.level,
    required this.soundEnabled,
    required this.account,
    required this.reviewQueue,
    required this.pathRepository,
    required this.dictionary,
    required this.visible,
    required this.saveLevel,
    required this.onReview,
    required this.onLookup,
    required this.onSaved,
    super.key,
  });

  final LearnerApi api;
  final int level;
  final bool soundEnabled, visible;
  final String? account;
  final Future<Json> reviewQueue;
  final PathRepository pathRepository;

  /// Shown beside the lesson when the screen is wide enough.
  final Widget? dictionary;
  final SaveStudyLevel saveLevel;
  final VoidCallback onReview, onLookup, onSaved;

  @override
  State<OnlineHome> createState() => _OnlineHomeState();
}

class _OnlineHomeState extends State<OnlineHome> {
  final _lesson = GlobalKey();
  Json? plan, today;
  int streak = 0;
  bool guidedDone = false;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(OnlineHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible &&
        (!oldWidget.visible ||
            oldWidget.level != widget.level ||
            oldWidget.reviewQueue != widget.reviewQueue)) {
      _refresh();
    }
  }

  /// Each part is extra: if one cannot load, Home keeps its last value.
  void _refresh() {
    final load = ++_load;
    Future<void> read<T>(Future<T> request, void Function(T) apply) async {
      try {
        final value = await request;
        if (mounted && load == _load) setState(() => apply(value));
      } catch (_) {}
    }

    final api = widget.api;
    unawaited(
      read(api.get('/v1/study/vocabulary-plan'), (data) => plan = data),
    );
    unawaited(read(api.get('/v1/study/today'), (data) => today = data));
    unawaited(
      read(
        api.get('/v1/dashboard', reuseTab: true),
        (data) => streak = data['current_streak'] as int? ?? 0,
      ),
    );
    if (widget.account case final account?) {
      unawaited(
        read(
          GreetingStore(account: account).finishedLessonToday(),
          (done) => guidedDone = done,
        ),
      );
    }
  }

  void _showLesson() {
    final target = _lesson.currentContext;
    if (target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    );
  }

  List<TodayTask> _tasks(Json? queue) {
    final due = queue?['due_count'] as int?;
    final session = queue?['active_session'];
    final reviewed = plan?['reviewed'] as int? ?? 0;
    final toReview = session is Json || (due ?? 0) > 0;
    final TodayTask review = switch ((session, due)) {
      (final Json active, _) => (
        title: 'Tiếp tục ôn từ',
        detail: '${active['reviewed_count']}/${active['total']} thẻ đã ôn',
        done: false,
        onTap: widget.onReview,
      ),
      (_, final int due) when due > 0 => (
        title: 'Ôn $due từ đến hạn',
        detail: null,
        done: false,
        onTap: widget.onReview,
      ),
      (_, 0) when reviewed > 0 => (
        title: 'Đã ôn $reviewed từ',
        detail: null,
        done: true,
        onTap: widget.onReview,
      ),
      (_, 0) => (
        title: 'Ôn từ của bạn',
        detail: 'Hôm nay chưa có từ đến hạn.',
        done: null,
        onTap: widget.onReview,
      ),
      _ => (
        title: 'Ôn từ của bạn',
        detail: null,
        done: null,
        onTap: widget.onReview,
      ),
    };
    final learned = guidedDone || today?['lesson_done'] == true;
    final TodayTask lesson = (
      title: learned ? 'Đã học xong một bài' : 'Học một bài mới',
      detail: null,
      done: learned,
      onTap: _showLesson,
    );
    return [
      if (toReview) review,
      lesson,
      if (!toReview) review,
      if (plan case {'target': final int target, 'new_saved': final int saved}
          when target > 0)
        (
          title: 'Đã lưu $saved/$target từ mới',
          detail: null,
          done: saved >= target,
          onTap: widget.onLookup,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final dictionary = widget.dictionary;
    final card = today?['card'];

    final checklist = FutureBuilder<Json>(
      future: widget.reviewQueue,
      builder: (_, snapshot) => TodayChecklist(tasks: _tasks(snapshot.data)),
    );
    final path = KeyedSubtree(
      key: _lesson,
      child: VocabularyPathEntry(
        key: ValueKey(account),
        repository: widget.pathRepository,
        guided: account == null
            ? null
            : onlineGuidedGreeting(
                widget.api,
                account: account,
                soundEnabled: widget.soundEnabled,
                onWordSaved: widget.onSaved,
              ),
        targetLevel: widget.level,
        soundEnabled: widget.soundEnabled,
        onStudied: _refresh,
      ),
    );
    final surprise = TodayCard.supports(card)
        ? TodayCard(
            key: ValueKey((today!['day'], card['kind'], card['hanzi'])),
            api: widget.api,
            card: card as Json,
            soundEnabled: widget.soundEnabled,
            onReview: widget.onReview,
            onSaved: widget.onSaved,
          )
        : null;
    final library = OnlineLibraryEntry(
      account: account,
      onReview: widget.onReview,
      onSaved: widget.onSaved,
      api: widget.api,
      soundEnabled: widget.soundEnabled,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Học hôm nay',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (streak > 0) StudyStreak(streak),
                StudyLevelButton(level: widget.level, save: widget.saveLevel),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (dictionary == null) ...[
          _LookupBar(onTap: widget.onLookup),
          const SizedBox(height: 20),
          checklist,
          const SizedBox(height: 20),
          path,
          if (surprise != null) ...[const SizedBox(height: 20), surprise],
          const SizedBox(height: 20),
          library,
        ] else
          LearnerSplit(
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                checklist,
                const SizedBox(height: 20),
                path,
                const SizedBox(height: 20),
                library,
              ],
            ),
            aside: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (surprise != null) ...[surprise, const SizedBox(height: 24)],
                dictionary,
              ],
            ),
          ),
      ],
    );
  }
}

class _LookupBar extends StatelessWidget {
  const _LookupBar({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    return Semantics(
      button: true,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, color: colors.interactive),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Tra từ điển',
                      style: Theme.of(context).textTheme.bodyLarge
                          ?.copyWith(color: colors.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
