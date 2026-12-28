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
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final plain = color == null || color == colors.surface;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: plain ? colors.border : color!),
        boxShadow: plain && identical(colors, HanyuColors.light)
            ? learnerShadow
            : null,
      ),
      // Rows inside paint their ripple on this Material, above the fill.
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A faint lift for white cards. Dark cards already stand out by colour.
const learnerShadow = [
  BoxShadow(color: Color(0x0D123E46), blurRadius: 14, offset: Offset(0, 4)),
];

/// The coloured panel at the top of a page, with a large faint character.
class LearnerHero extends StatelessWidget {
  const LearnerHero({required this.child, this.glyph = '学', super.key});
  final Widget child;
  final String glyph;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF005660), Color(0xFF007A80)],
      ),
      boxShadow: identical(context.hanyu, HanyuColors.light)
          ? const [
              BoxShadow(
                color: Color(0x33006F79),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ]
          : null,
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: CustomPaint(
        painter: _GlyphPainter(glyph),
        child: Padding(padding: const EdgeInsets.all(18), child: child),
      ),
    ),
  );
}

class _GlyphPainter extends CustomPainter {
  // On the web the Chinese font arrives late, so paint again when it does.
  _GlyphPainter(this.glyph)
    : super(repaint: PaintingBinding.instance.systemFonts);
  final String glyph;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: glyph,
        style: const TextStyle(
          fontFamily: 'Noto Sans SC',
          fontSize: 190,
          height: 1,
          fontWeight: FontWeight.w700,
          color: Color(0x12FFFFFF),
        ),
      ),
    )..layout();
    painter.paint(
      canvas,
      Offset(size.width - painter.width * .8, size.height - 165),
    );
    painter.dispose();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph;
}

/// The one style for headings above a card.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontSize: 17,
        color: context.hanyu.heading,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// An icon on a soft coloured square, used at the start of a row.
class ToneIcon extends StatelessWidget {
  const ToneIcon(this.icon, {this.tone = HanyuTone.teal, super.key});
  final IconData icon;
  final HanyuTone tone;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = tone.of(context);
    return ExcludeSemantics(
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, size: 22, color: ink),
      ),
    );
  }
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
      SectionTitle(title),
      const SizedBox(height: 10),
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

/// One tappable row in its own card, for lists that load from the server.
class LearnerTile extends StatelessWidget {
  const LearnerTile({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    super.key,
  });
  final String title;
  final String? subtitle;
  final Widget? leading, trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: LearnerSurface(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          minTileHeight: 60,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 4,
          ),
          leading: leading,
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: switch (subtitle) {
            final text? => Text(text),
            null => null,
          },
          trailing:
              trailing ??
              (onTap == null
                  ? null
                  : const Icon(Icons.chevron_right, size: 20)),
          onTap: onTap,
        ),
      ),
    ),
  );
}

/// The word a page is about: large character, reading, then meaning.
class WordHeading extends StatelessWidget {
  const WordHeading({
    required this.hanzi,
    required this.pinyin,
    required this.meaning,
    this.action,
    super.key,
  });
  final String hanzi, pinyin, meaning;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return LearnerHero(
      glyph: hanzi.characters.firstOrNull ?? '学',
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    hanzi,
                    style: type.displaySmall?.copyWith(
                      color: onBrand,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (pinyin.isNotEmpty)
                  Text(
                    pinyin,
                    style: type.titleMedium?.copyWith(color: onBrandMuted),
                  ),
                const SizedBox(height: 4),
                Text(
                  meaning,
                  style: type.titleMedium?.copyWith(color: onBrand),
                ),
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }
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
