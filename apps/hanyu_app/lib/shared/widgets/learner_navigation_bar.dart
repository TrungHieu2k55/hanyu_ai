import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui_tokens.dart';
import 'figma_icon.dart';

/// Keeps destination icons aligned while labels follow system text scaling.
class LearnerNavigationBar extends StatelessWidget {
  const LearnerNavigationBar({
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    this.bottom = true,
    this.newsIndex,
    super.key,
  });

  /// The destination that has something new to see, marked with a dot.
  final int? newsIndex;

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool bottom;

  @override
  Widget build(BuildContext context) => Material(
    color: context.hanyu.surface,
    shape: Border(top: BorderSide(color: context.hanyu.border)),
    child: SafeArea(
      top: false,
      bottom: bottom,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelStyle = Theme.of(context).textTheme.labelMedium!
              .copyWith(height: 1.2, fontWeight: FontWeight.w600);
          const horizontalInset = 2.0;
          final labelWidth =
              constraints.maxWidth / labels.length - 2 * horizontalInset;
          final scaler = MediaQuery.textScalerOf(context);
          final compact = constraints.maxWidth < 360 && scaler.scale(14) > 21;
          final displayLabels = [
            for (final label in labels)
              if (compact)
                switch (label) {
                  'Ôn tập' => 'Ôn',
                  'Luyện tập' => 'Tập',
                  _ => label,
                }
              else
                label,
          ];
          final painter = TextPainter(
            textDirection: Directionality.of(context),
            textScaler: scaler,
          );
          final inheritedStyle = DefaultTextStyle.of(context).style;
          var labelHeight = 0.0;
          for (final label in displayLabels) {
            painter.text = TextSpan(
              text: label,
              style: inheritedStyle.merge(labelStyle),
            );
            painter.layout(maxWidth: labelWidth);
            labelHeight = math.max(labelHeight, painter.height);
          }
          painter.dispose();
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, label) in labels.indexed)
                    Expanded(
                      child: _Destination(
                        glyph: learnerNavigationGlyphs[index],
                        label: label,
                        displayLabel: displayLabels[index],
                        labelStyle: labelStyle,
                        labelHeight: labelHeight,
                        horizontalInset: horizontalInset,
                        selected: selectedIndex == index,
                        news: newsIndex == index,
                        onTap: () => onSelected(index),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _Destination extends StatelessWidget {
  const _Destination({
    required this.glyph,
    required this.label,
    required this.displayLabel,
    required this.selected,
    required this.onTap,
    required this.labelStyle,
    required this.labelHeight,
    required this.horizontalInset,
    required this.news,
  });

  final FigmaGlyph glyph;
  final String label, displayLabel;
  final TextStyle labelStyle;
  final double labelHeight;
  final double horizontalInset;
  final bool selected, news;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? context.hanyu.interactive : context.hanyu.muted;
    return Semantics(
      container: true,
      label: news ? '$label, có tin mới' : label,
      button: true,
      selected: selected,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        child: ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalInset,
              vertical: 5,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Ink(
                  width: 64,
                  height: 28,
                  decoration: BoxDecoration(
                    color: selected ? context.hanyu.soft : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: SizedBox.square(
                      dimension: 24,
                      child: Badge(
                        isLabelVisible: news,
                        child: FigmaIcon(glyph, color: color),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: labelHeight,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Text(
                      displayLabel,
                      textAlign: TextAlign.center,
                      style: labelStyle.copyWith(color: color),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
