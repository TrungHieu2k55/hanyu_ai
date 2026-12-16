import '../../../shared/widgets/pronunciation_button.dart';
import 'next_review_notice.dart';
import 'review_landing_layout.dart';
import '../../vocabulary/domain/vocabulary_item.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:doanchuyennganh2/app/local/local_providers.dart';
import 'package:doanchuyennganh2/core/local/local_models.dart';
import 'package:doanchuyennganh2/features/review/domain/local_review.dart';
import 'package:doanchuyennganh2/features/review/domain/sm2.dart';
import 'package:doanchuyennganh2/shared/widgets/async_commit_button.dart';
import 'package:doanchuyennganh2/shared/widgets/presentation_helpers.dart';
import 'package:doanchuyennganh2/shared/ui_tokens.dart';
import 'package:doanchuyennganh2/shared/widgets/hanzi_focus.dart';
import 'package:doanchuyennganh2/shared/widgets/learner_surface.dart';

class LocalReviewLanding extends ConsumerWidget {
  const LocalReviewLanding({required this.data, super.key});
  final LocalSnapshot data;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = data.review.active;
    final savedWords = data.words.where((word) => word.saved);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReviewLandingLayout(
          title: active != null
              ? 'Phiên ôn đang dở'
              : data.review.dueCount > 0
              ? '${data.review.dueCount} từ đến hạn'
              : 'Chưa có từ đến hạn',
          message: active != null
              ? '${active.position}/${active.cards.length} thẻ đã ôn.'
              : data.review.dueCount > 0
              ? 'Lật thẻ, tự đánh giá mức nhớ và cập nhật lịch ôn.'
              : savedWords.isEmpty
              ? 'Tra từ để lưu, hoặc luyện lại câu sai trong sổ lỗi.'
              : 'Bạn có thể xem lại từ đã lưu trong lúc chờ tới lịch ôn.',
          primaryAction: active != null
              ? FilledButton(
                  onPressed: () => context.go('/review/session/${active.id}'),
                  child: const Text('Tiếp tục phiên ôn'),
                )
              : data.review.dueCount > 0
              ? AsyncCommitButton(
                  label: 'Bắt đầu ôn từ đến hạn',
                  intentKey: 'start:${data.revision}',
                  onCommit: (operationId) async {
                    await ref
                        .read(localControllerProvider.notifier)
                        .commit(
                          (repository) => repository.startReview(
                            revision: data.revision,
                            operationId: operationId,
                          ),
                        );
                    if (!context.mounted) return;
                    final session = ref
                        .read(localControllerProvider)
                        .requireValue
                        .review
                        .active;
                    if (session != null) {
                      context.go('/review/session/${session.id}');
                    }
                  },
                )
              : FilledButton(
                  onPressed: () => context.push(
                    savedWords.isEmpty ? '/learn/words' : '/saved',
                  ),
                  child: Text(
                    savedWords.isEmpty ? 'Mở từ điển' : 'Xem từ đã lưu',
                  ),
                ),
          onSaved: () => context.push('/saved'),
          onMistakes: () => context.push('/progress/mistakes'),
          onDictionary:
              active != null ||
                  data.review.dueCount > 0 ||
                  savedWords.isNotEmpty
              ? () => context.push('/learn/words')
              : null,
        ),
        if (savedWords.isNotEmpty) ...[
          const SizedBox(height: 8),
          AsyncCommitButton(
            label: 'Cập nhật hạn ôn',
            intentKey: 'refresh:${data.revision}',
            onCommit: (_) =>
                ref.read(localControllerProvider.notifier).reload(),
            compact: true,
          ),
        ],
        const SizedBox(height: 24),
        Text('${data.review.eventCount} lượt tự đánh giá đã lưu'),
        const SizedBox(height: 16),
        for (final session in data.review.sessions.where((s) => s.completed))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Phiên ôn · ${session.cards.length} thẻ'),
            subtitle: Text('Đã hoàn thành · ${session.createdAt.toLocal()}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go('/review/session/${session.id}'),
          ),
        if (savedWords.isNotEmpty) ...[
          const SizedBox(height: 24),
          buildSectionHeading('Từ trong bộ ôn'),
        ],
        for (final word in savedWords)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(word.entry.hanzi, style: const TextStyle(fontSize: 24)),
            subtitle: Text(word.entry.pinyin),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                context.push('/words/${Uri.encodeComponent(word.entry.id)}'),
          ),
      ],
    );
  }
}

class LocalReviewScreen extends ConsumerStatefulWidget {
  const LocalReviewScreen({
    required this.session,
    this.dueDates = const {},
    required this.revision,
    required this.soundEnabled,
    super.key,
  });
  final LocalReviewSession session;
  final Map<String, DateTime> dueDates;
  final int revision;
  final bool soundEnabled;
  @override
  ConsumerState<LocalReviewScreen> createState() => _LocalReviewScreenState();
}

class _LocalReviewScreenState extends ConsumerState<LocalReviewScreen> {
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final lastRated =
        session.position > 0 && session.position <= session.cards.length
        ? session.cards[session.position - 1]
        : null;
    final due = widget.dueDates[lastRated?.id];
    final nextReview = lastRated != null && due != null
        ? NextReviewNotice(hanzi: lastRated.hanzi, dueAt: due)
        : null;
    if (session.completed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildPageTitle(
            'Đã hoàn thành phiên ôn',
            '${session.cards.length} / ${session.cards.length} thẻ đã ôn. Đã lưu mức nhớ và cập nhật lịch ôn.',
          ),
          if (nextReview != null) ...[const SizedBox(height: 12), nextReview],
          const SizedBox(height: 24),
          for (final rating in MemoryRating.values)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(rating.label),
              trailing: Text(
                '${session.qualities.where((q) => q == rating.quality).length}',
              ),
            ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => context.go('/review'),
            child: const Text('Về lịch ôn'),
          ),
        ],
      );
    }
    final word = session.cards[session.position];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildPageTitle(
          session.revealed ? 'Ôn tập · Mặt đáp án' : 'Ôn tập',
          session.revealed
              ? 'Hãy chọn mức nhớ phù hợp với lần ôn này.'
              : 'Thẻ ${session.position + 1} / ${session.cards.length}',
        ),
        if (nextReview != null) ...[const SizedBox(height: 12), nextReview],
        const SizedBox(height: 16),
        LinearProgressIndicator(
          value: (session.position + 1) / session.cards.length,
          minHeight: 5,
          borderRadius: BorderRadius.circular(3),
          backgroundColor: context.hanyu.border,
          semanticsLabel: 'Tiến độ ôn tập',
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              'TỪ ĐÃ LƯU',
              style: TextStyle(
                color: context.hanyu.interactive,
                fontWeight: FontWeight.w600,
                letterSpacing: .7,
              ),
            ),
            Text(session.revealed ? 'Đối chiếu đáp án' : 'Gợi nhớ chủ động'),
          ],
        ),
        const SizedBox(height: 16),
        _ReviewFace(
          word: word,
          revealed: session.revealed,
          soundEnabled: widget.soundEnabled,
        ),
        const SizedBox(height: 16),
        if (!session.revealed)
          AsyncCommitButton(
            label: 'Lật thẻ xem nghĩa',
            intentKey: 'reveal:${session.id}:${session.position}',
            enabled: !busy,
            onBusyChanged: (v) {
              if (mounted) setState(() => busy = v);
            },
            onCommit: (id) => ref
                .read(localControllerProvider.notifier)
                .commit(
                  (r) => r.revealReview(
                    session.id,
                    session.position,
                    revision: widget.revision,
                    operationId: id,
                  ),
                ),
          )
        else ...[
          const Text(
            'Bạn nhớ từ này đến đâu?',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns =
                  constraints.maxWidth >= 285 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 21
                  ? 4
                  : 2;
              return Wrap(
                spacing: 8,
                runSpacing: 12,
                children: [
                  for (final rating in MemoryRating.values)
                    SizedBox(
                      width:
                          (constraints.maxWidth - 8 * (columns - 1)) / columns,
                      child: AsyncCommitButton(
                        key: ValueKey(
                          '${session.id}:${session.position}:${rating.quality}',
                        ),
                        label: rating.label,
                        compact: true,
                        enabled: !busy,
                        intentKey:
                            'rate:${session.id}:${session.position}:${rating.quality}',
                        onBusyChanged: (v) {
                          if (mounted) setState(() => busy = v);
                        },
                        onCommit: (id) => ref
                            .read(localControllerProvider.notifier)
                            .commit(
                              (r) => r.rateReview(
                                session.id,
                                session.position,
                                rating,
                                revision: widget.revision,
                                operationId: id,
                              ),
                            ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          const Text(
            'Quên: học lại · Khó: sớm hơn · Nhớ: đúng hạn · Dễ: lâu hơn',
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 24),
        OutlinedButton(
          onPressed: busy ? null : () => context.go('/review'),
          child: const Text('Tạm dừng phiên ôn'),
        ),
      ],
    );
  }
}

class _ReviewFace extends StatelessWidget {
  const _ReviewFace({
    required this.word,
    required this.revealed,
    required this.soundEnabled,
  });
  final VocabularyItem word;
  final bool revealed;
  final bool soundEnabled;

  @override
  Widget build(BuildContext context) => LearnerSurface(
    color: revealed ? context.hanyu.surface : context.hanyu.brandPanel,
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          revealed ? 'MẶT ĐÁP ÁN' : 'MẶT TRƯỚC',
          style: TextStyle(
            fontSize: 12,
            letterSpacing: 1,
            fontWeight: FontWeight.w600,
            color: revealed ? context.hanyu.interactive : onBrandMuted,
          ),
        ),
        SizedBox(height: revealed ? 10 : 32),
        Center(
          child: HanziFocus(
            word.hanzi,
            dark: !revealed,
            size: revealed ? 56 : 72,
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: PronunciationButton(
            hanzi: word.hanzi,
            soundEnabled: soundEnabled,
          ),
        ),
        const SizedBox(height: 8),
        if (!revealed) ...[
          Text(
            'Thử nhớ nghĩa tiếng Việt.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: onBrandMuted),
          ),
          const SizedBox(height: 24),
        ] else ...[
          Text(
            word.pinyin,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              color: context.hanyu.interactive,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            word.vietnamese,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
          ),
          if (word.exampleHanzi.isNotEmpty ||
              word.exampleVietnamese.isNotEmpty) ...[
            const SizedBox(height: 16),
            LearnerSurface(
              color: context.hanyu.soft,
              child: Column(
                children: [
                  if (word.exampleHanzi.isNotEmpty)
                    Text(
                      word.exampleHanzi,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        color: context.hanyu.heading,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (word.exampleVietnamese.isNotEmpty)
                    Text(word.exampleVietnamese, textAlign: TextAlign.center),
                ],
              ),
            ),
          ],
        ],
      ],
    ),
  );
}
