import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/hanzi_focus.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../vocabulary/online/online_saved_words.dart';

/// One thing that changes every day: a word the learner keeps forgetting, a
/// quick question or a word at their level.
class TodayCard extends StatefulWidget {
  const TodayCard({
    required this.api,
    required this.card,
    required this.soundEnabled,
    required this.onReview,
    required this.onSaved,
    super.key,
  });

  final LearnerApi api;
  final Json card;
  final bool soundEnabled;
  final VoidCallback onReview, onSaved;

  /// Older servers have no card, and an unknown kind is not shown.
  static bool supports(Object? card) =>
      card is Json &&
      card['hanzi'] is String &&
      card['vietnamese'] is String &&
      switch (card['kind']) {
        'hard_word' || 'word' => true,
        'quiz' => card['options'] is List && card['correct'] is int,
        _ => false,
      };

  @override
  State<TodayCard> createState() => _TodayCardState();
}

class _TodayCardState extends State<TodayCard> {
  bool revealed = false;
  int? answer;
  late bool saved = widget.card['saved'] == true;

  String get hanzi => widget.card['hanzi'] as String;
  String get meaning => widget.card['vietnamese'] as String;
  String? get entry => widget.card['entry_id'] as String?;

  @override
  void didUpdateWidget(TodayCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The dictionary on the same page can save this word as well.
    if (widget.card['saved'] == true) saved = true;
  }

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final colors = context.hanyu;
    final (icon, label, body) = switch (widget.card['kind']) {
      'hard_word' => (
        Icons.replay_rounded,
        'Từ bạn hay quên',
        _hardWord(type, colors),
      ),
      'quiz' => (Icons.quiz_outlined, 'Câu đố nhanh', _quiz(type, colors)),
      _ => (Icons.wb_sunny_outlined, 'Từ của ngày', _word(type, colors)),
    };
    final pinyin = widget.card['pinyin'] as String?;
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ToneIcon(icon, tone: HanyuTone.amber),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionTitle('Hôm nay có gì'),
                    Text(
                      label,
                      style: type.bodyMedium?.copyWith(
                        color: colors.warm,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    HanziFocus(hanzi, size: 34),
                    if (pinyin != null)
                      Text(
                        pinyin,
                        style: type.titleMedium?.copyWith(
                          color: colors.interactive,
                        ),
                      ),
                  ],
                ),
              ),
              PronunciationButton(
                hanzi: hanzi,
                label: 'Nghe phát âm $hanzi',
                soundEnabled: widget.soundEnabled,
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...body,
        ],
      ),
    );
  }

  Widget _meaning(TextTheme type) => Text(
    meaning,
    style: type.titleMedium?.copyWith(fontWeight: FontWeight.w600),
  );

  List<Widget> _hardWord(TextTheme type, HanyuColors colors) {
    final misses = widget.card['misses'];
    return [
      if (revealed) ...[
        _meaning(type),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: widget.onReview,
          child: const Text('Vào Ôn tập'),
        ),
        ?_details(),
      ] else ...[
        Text(
          misses is int && misses > 0
              ? 'Bạn đã quên từ này $misses lần. Giờ còn nhớ nghĩa không?'
              : 'Bạn còn nhớ nghĩa của từ này không?',
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => setState(() => revealed = true),
          child: const Text('Xem nghĩa'),
        ),
      ],
    ];
  }

  List<Widget> _word(TextTheme type, HanyuColors colors) => [
    _meaning(type),
    if (widget.card['example'] case {
      'hanzi': final String example,
      'vietnamese': final String translation,
    }) ...[
      const SizedBox(height: 8),
      Text(example, style: type.bodyLarge),
      Text(translation, style: type.bodyMedium?.copyWith(color: colors.muted)),
    ],
    const SizedBox(height: 12),
    _save(colors),
    ?_details(),
  ];

  List<Widget> _quiz(TextTheme type, HanyuColors colors) {
    final options = (widget.card['options'] as List).cast<String>();
    final correct = widget.card['correct'] as int;
    final chosen = answer;
    return [
      const Text('Từ này nghĩa là gì?'),
      const SizedBox(height: 8),
      for (final (index, option) in options.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _QuizOption(
            label: option,
            state: chosen == null
                ? null
                : index == correct
                ? true
                : index == chosen
                ? false
                : null,
            onTap: chosen == null ? () => setState(() => answer = index) : null,
          ),
        ),
      if (chosen != null) ...[
        Semantics(
          liveRegion: true,
          child: Text(
            chosen == correct
                ? 'Đúng rồi!'
                : 'Chưa đúng. Đáp án là “${options[correct]}”.',
            style: type.titleSmall?.copyWith(
              color: chosen == correct ? colors.success : colors.danger,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _save(colors),
        ?_details(),
      ],
    ];
  }

  Widget _save(HanyuColors colors) => saved
      ? Row(
          children: [
            Icon(Icons.check_circle, size: 20, color: colors.success),
            const SizedBox(width: 8),
            const Expanded(child: Text('Đã có trong bộ ôn')),
          ],
        )
      : OnlineAction(
          label: 'Lưu vào bộ ôn',
          intent: 'today-word:$entry',
          secondary: true,
          submit: (key) async {
            await widget.api.write('/v1/learning-items', key, {
              'source': {'kind': 'canonical', 'entry_id': entry},
            });
            if (!mounted) return;
            setState(() => saved = true);
            widget.onSaved();
          },
        );

  Widget? _details() => switch (entry) {
    final id? => TextButton(
      onPressed: () => openOnlinePage(
        context,
        'Chi tiết từ',
        OnlineWordDetail(
          api: widget.api,
          id: id,
          soundEnabled: widget.soundEnabled,
          onSavedChanged: (value) {
            if (!mounted) return;
            setState(() => saved = value);
            widget.onSaved();
          },
        ),
      ),
      child: const Text('Xem chi tiết từ'),
    ),
    null => null,
  };
}

class _QuizOption extends StatelessWidget {
  const _QuizOption({
    required this.label,
    required this.state,
    required this.onTap,
  });

  final String label;

  /// Null before the answer and for options that need no mark.
  final bool? state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final (fill, line, mark) = switch (state) {
      true => (colors.successSurface, colors.success, Icons.check_circle),
      false => (colors.dangerSurface, colors.danger, Icons.cancel),
      null => (colors.page, colors.border, null),
    };
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(child: Text(label)),
                if (mark != null)
                  Icon(
                    mark,
                    size: 20,
                    color: line,
                    semanticLabel: state! ? 'Đáp án đúng' : 'Bạn chọn sai',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
