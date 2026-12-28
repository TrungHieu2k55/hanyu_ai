import 'package:flutter/material.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/hanzi_focus.dart';
import '../../../shared/widgets/learner_surface.dart';

class TodayLessonCard extends StatelessWidget {
  const TodayLessonCard({
    required this.label,
    required this.title,
    required this.actions,
    this.description,
    this.word,
    this.reply,
    this.browseAction,
    this.progress,
    super.key,
  });

  final String label, title;
  final String? description, word, reply;
  final Widget? progress, browseAction;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final glyph = word;
    return LearnerHero(
      glyph: glyph?.characters.firstOrNull ?? '学',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        label,
                        style: theme.labelLarge?.copyWith(color: onBrand),
                      ),
                    ),
                  ),
                ),
              ),
              if (browseAction case final action?)
                TextButtonTheme(
                  data: TextButtonThemeData(
                    style: TextButton.styleFrom(
                      foregroundColor: onBrand,
                      disabledForegroundColor: onBrandMuted,
                      minimumSize: const Size(48, 48),
                    ),
                  ),
                  child: action,
                ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final showGrid =
                  glyph != null &&
                  glyph.runes.length <= 2 &&
                  constraints.maxWidth >= 260 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 17;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: theme.headlineSmall?.copyWith(
                          color: onBrand,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (showGrid) ...[
                    const SizedBox(width: 12),
                    _LessonArtwork(word: glyph, reply: reply),
                  ],
                ],
              );
            },
          ),
          if (description case final text?) ...[
            const SizedBox(height: 8),
            Text(text, style: theme.bodyMedium?.copyWith(color: onBrandMuted)),
          ],
          if (progress case final indicator?) ...[
            const SizedBox(height: 12),
            indicator,
          ],
          const SizedBox(height: 16),
          FilledButtonTheme(
            data: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: onBrand,
                foregroundColor: brandTeal,
                disabledBackgroundColor: Colors.white24,
                disabledForegroundColor: onBrand,
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            child: TextButtonTheme(
              data: TextButtonThemeData(
                style: TextButton.styleFrom(
                  foregroundColor: onBrand,
                  disabledForegroundColor: onBrandMuted,
                  minimumSize: const Size(48, 48),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: actions,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LessonArtwork extends StatelessWidget {
  const _LessonArtwork({required this.word, this.reply});

  final String word;
  final String? reply;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: 90,
      height: reply == null ? 54 : 82,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            width: 82,
            height: 54,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .13),
                border: Border.all(color: Colors.white.withValues(alpha: .34)),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Center(child: HanziFocus(word, dark: true, size: 28)),
            ),
          ),
          if (reply case final value?)
            Positioned(
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: onBrand,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    value,
                    style: const TextStyle(
                      fontFamily: 'Noto Sans SC',
                      fontSize: 18,
                      color: brandTeal,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
