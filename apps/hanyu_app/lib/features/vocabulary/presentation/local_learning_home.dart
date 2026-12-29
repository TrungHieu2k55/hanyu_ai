import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/local/local_providers.dart';
import '../../guided_greeting/data/greeting_store.dart';
import '../../guided_greeting/presentation/guided_greeting_config.dart';
import '../../home/presentation/learn_review_card.dart';
import '../../vocabulary_path/data/local_path_content.dart';
import '../../vocabulary_path/data/path_repositories.dart';
import '../../vocabulary_path/presentation/path_screens.dart';
import '../../vocabulary_path/presentation/study_level_button.dart';

import 'package:doanchuyennganh2/shared/widgets/figma_icon.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/local/local_models.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/hanzi_focus.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../content/application/learning_catalog.dart';
import '../../progress/domain/local_learning_stats.dart';
import 'local_vocabulary_screen.dart';

class LocalLearningHome extends ConsumerWidget {
  const LocalLearningHome({required this.data, required this.now, super.key});
  final LocalSnapshot data;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = {
      for (final w in data.words)
        if (w.saved) w.entry.id,
    };
    final stats = localLearningStats(data.review.events, saved, now);
    final words = catalogWords(data).toList(growable: false);
    final featured = words.length < 2
        ? null
        : words.where((w) => w.entry.hanzi == '朋友').firstOrNull ?? words.first;
    final featuredCard = featured == null
        ? null
        : _FeaturedWord(featured, soundEnabled: data.preferences.sound);
    final wide = MediaQuery.sizeOf(context).width >= 1024;
    final pathRepository = LocalPathRepository(
      ref.watch(localRepositoryProvider),
      onWordSaved: ref.read(localControllerProvider.notifier).reload,
    );
    final path = VocabularyPathEntry(
      repository: pathRepository,
      guided: GuidedGreetingConfig(
        store: GreetingStore(),
        saveWord: (word) async {
          final lesson = await pathRepository.lesson(firstLocalPathLessonId);
          await pathRepository.saveWord(lesson, word);
        },
      ),
      targetLevel: data.preferences.level,
      soundEnabled: data.preferences.sound,
    );
    final active = data.review.active;
    final review = LearnReviewCard(
      dueCount: data.review.dueCount,
      sessionProgress: active == null
          ? null
          : '${active.position}/${active.cards.length} thẻ đã ôn',
      onPressed: () => context.go(
        active == null ? '/review' : '/review/session/${active.id}',
      ),
    );
    final plan = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active != null) review else path,
        const SizedBox(height: 12),
        if (active != null) path else review,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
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
                if (stats.currentStreak > 0) StudyStreak(stats.currentStreak),
                StudyLevelButton(
                  level: data.preferences.level,
                  save: (level, id) => ref
                      .read(localControllerProvider.notifier)
                      .commit(
                        (repository) => repository.savePreferences(
                          LocalPreferences(
                            name: data.preferences.name,
                            level: level,
                            minutes: data.preferences.minutes,
                            sound: data.preferences.sound,
                          ),
                          revision: data.revision,
                          operationId: id,
                        ),
                      ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (wide && featuredCard != null)
          LearnerSplit(main: plan, aside: featuredCard)
        else
          plan,
        if (wide) ...[const SizedBox(height: 16), const _PracticeShortcuts()],
        SizedBox(height: wide ? 24 : 16),
        LocalVocabularyScreen(
          data: data,
          embedded: true,
          afterSearch: wide
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _PracticeShortcuts(),
                    if (featuredCard != null) ...[
                      const SizedBox(height: 16),
                      featuredCard,
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _PracticeShortcuts extends StatelessWidget {
  const _PracticeShortcuts();
  static const shortcuts = [
    (FigmaGlyph.practice, 'Viết chữ', '/practice/strokes'),
    (FigmaGlyph.camera, 'Chụp chữ', '/photos/new'),
    (FigmaGlyph.conversation, 'Hội thoại', '/conversations'),
    (FigmaGlyph.exam, 'Thi thử', '/exams'),
  ];
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Luyện tập', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      if (MediaQuery.textScalerOf(context).scale(14) > 21)
        for (final (index, shortcut) in shortcuts.indexed) ...[
          if (index > 0) const SizedBox(height: 8),
          _Shortcut(shortcut),
        ]
      else
        for (var i = 0; i < shortcuts.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _Shortcut(shortcuts[i])),
                const SizedBox(width: 12),
                Expanded(child: _Shortcut(shortcuts[i + 1])),
              ],
            ),
          ),
        ],
    ],
  );
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.data);
  final (FigmaGlyph, String, String) data;
  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () => context.push(data.$3),
    style: OutlinedButton.styleFrom(
      backgroundColor: context.hanyu.surface,
      side: BorderSide(color: context.hanyu.control),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    child: Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: SizedBox.square(dimension: 24, child: FigmaIcon(data.$1)),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(data.$2, style: TextStyle(color: context.hanyu.heading)),
        ),
      ],
    ),
  );
}

class _FeaturedWord extends StatelessWidget {
  const _FeaturedWord(this.word, {required this.soundEnabled});
  final LocalWord word;
  final bool soundEnabled;
  @override
  Widget build(BuildContext context) => LearnerSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'TỪ HÔM NAY',
          style: TextStyle(
            fontSize: 12,
            letterSpacing: .8,
            color: context.hanyu.interactive,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 14,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  HanziFocus(word.entry.hanzi, size: 34),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        word.entry.pinyin,
                        style: TextStyle(color: context.hanyu.interactive),
                      ),
                      Text(
                        word.entry.vietnamese,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            PronunciationButton(
              hanzi: word.entry.hanzi,
              soundEnabled: soundEnabled,
            ),
          ],
        ),
        if (word.entry.exampleHanzi.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(word.entry.exampleHanzi),
          Text(word.entry.exampleVietnamese),
        ],
        TextButton(
          onPressed: () =>
              context.push('/words/${Uri.encodeComponent(word.entry.id)}'),
          child: const Text('Xem mục từ'),
        ),
      ],
    ),
  );
}
