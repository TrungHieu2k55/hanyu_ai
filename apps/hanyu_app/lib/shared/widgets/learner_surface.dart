import 'package:flutter/material.dart';

import '../ui_tokens.dart';
import 'figma_icon.dart';

class LearnerSurface extends StatelessWidget {
  const LearnerSurface({
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(16),
    super.key,
  });
  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color ?? context.hanyu.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: color == null || color == context.hanyu.surface
            ? context.hanyu.border
            : color!,
      ),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// A titled card holding related rows, with a thin line between them.
class LearnerGroup extends StatelessWidget {
  const LearnerGroup({required this.title, required this.children, super.key});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: context.hanyu.interactive,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(height: 8),
      LearnerSurface(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0) Divider(height: 1, color: context.hanyu.border),
                child,
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

class LearnerSplit extends StatelessWidget {
  const LearnerSplit({
    required this.main,
    required this.aside,
    this.sidebarFirstOnNarrow = false,
    super.key,
  });
  final Widget main, aside;
  final bool sidebarFirstOnNarrow;

  @override
  Widget build(BuildContext context) {
    // On desktop the shell reserves a rail and horizontal content insets.
    if (MediaQuery.sizeOf(context).width < 1024) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sidebarFirstOnNarrow) aside else main,
          const SizedBox(height: 16),
          if (sidebarFirstOnNarrow) main else aside,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 3, child: main),
        const SizedBox(width: 24),
        Expanded(flex: 2, child: aside),
      ],
    );
  }
}

class StudyStreak extends StatelessWidget {
  const StudyStreak(this.days, {super.key});
  final int days;
  @override
  Widget build(BuildContext context) => Chip(
    backgroundColor: context.hanyu.warmSurface,
    side: BorderSide.none,
    avatar: const FigmaIcon(FigmaGlyph.streakFire),
    label: Text(
      '$days ngày liên tiếp',
      style: TextStyle(color: context.hanyu.warm),
    ),
  );
}
