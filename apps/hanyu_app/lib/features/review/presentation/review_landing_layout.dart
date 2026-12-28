import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';

class ReviewLandingLayout extends StatelessWidget {
  const ReviewLandingLayout({
    required this.title,
    required this.message,
    required this.primaryAction,
    required this.onSaved,
    required this.onMistakes,
    this.onDictionary,
    super.key,
  });

  final String title;
  final String message;
  final Widget primaryAction;
  final VoidCallback onSaved;
  final VoidCallback onMistakes;
  final VoidCallback? onDictionary;

  static const _steps = [
    ('Lưu từ', 'Thêm từ muốn nhớ vào bộ ôn.'),
    ('Ôn khi đến hạn', 'Nhớ nghĩa trước khi lật thẻ.'),
    ('Tự chấm mức nhớ', 'App dùng kết quả để đặt lịch lần sau.'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final type = Theme.of(context).textTheme;
    final hasSpaceForArt =
        MediaQuery.sizeOf(context).width >= 350 &&
        MediaQuery.textScalerOf(context).scale(24) <= 29;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerHero(
          glyph: '习',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ôn theo lịch',
                style: type.labelLarge?.copyWith(color: onBrand),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: type.headlineSmall?.copyWith(
                          color: onBrand,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (hasSpaceForArt) ...[
                    const SizedBox(width: 12),
                    const _ReviewArtwork(),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(message, style: type.bodyMedium?.copyWith(color: onBrand)),
              const SizedBox(height: 16),
              FilledButtonTheme(
                data: FilledButtonThemeData(
                  style: FilledButton.styleFrom(
                    backgroundColor: onBrand,
                    foregroundColor: brandTeal,
                    minimumSize: const Size(48, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                child: primaryAction,
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SectionTitle('Luyện theo nhu cầu'),
        const SizedBox(height: 10),
        LearnerSurface(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _ReviewLink(
                title: 'Từ đã lưu',
                icon: const ToneIcon(
                  Icons.bookmark_rounded,
                  tone: HanyuTone.teal,
                ),
                detail: 'Xem lại và quản lý bộ từ.',
                onTap: onSaved,
              ),
              Divider(
                height: 1,
                indent: 14,
                endIndent: 14,
                color: colors.border,
              ),
              _ReviewLink(
                title: 'Sổ lỗi cá nhân',
                icon: const ToneIcon(
                  Icons.auto_stories_rounded,
                  tone: HanyuTone.rose,
                ),
                detail: 'Luyện lại những câu trả lời sai.',
                onTap: onMistakes,
              ),
              if (onDictionary case final open?) ...[
                Divider(
                  height: 1,
                  indent: 14,
                  endIndent: 14,
                  color: colors.border,
                ),
                _ReviewLink(
                  title: 'Tra từ điển',
                  icon: const ToneIcon(
                    Icons.search_rounded,
                    tone: HanyuTone.indigo,
                  ),
                  detail: 'Tìm Hán tự, Pinyin hoặc nghĩa Việt',
                  onTap: open,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        Material(
          color: colors.soft,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            title: Text('Cách ôn từ', style: type.titleSmall),
            minTileHeight: 50,
            shape: const Border(),
            collapsedShape: const Border(),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, (heading, detail)) in _steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.soft,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          (index + 1).toString(),
                          style: type.labelMedium?.copyWith(
                            color: colors.interactive,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(heading, style: type.titleSmall),
                            Text(
                              detail,
                              style: type.bodyMedium?.copyWith(
                                color: colors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReviewLink extends StatelessWidget {
  const _ReviewLink({
    required this.title,
    required this.detail,
    required this.icon,
    required this.onTap,
  });
  final Widget icon;

  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      leading: icon,
      minTileHeight: 68,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(detail),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}

class _ReviewArtwork extends StatelessWidget {
  const _ReviewArtwork();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: 80,
      height: 82,
      child: Stack(
        children: [
          Positioned(
            left: 9,
            top: 18,
            child: _card(context, .13, onBrand, .15),
          ),
          Positioned(
            left: 23,
            top: 6,
            child: _card(
              context,
              -.12,
              const Color(0xFF0D5C63),
              .84,
              showGrid: true,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _card(
    BuildContext context,
    double angle,
    Color color,
    double opacity, {
    bool showGrid = false,
  }) => Transform.rotate(
    angle: angle,
    child: Container(
      width: 48,
      height: 64,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color.withValues(alpha: opacity),
        borderRadius: BorderRadius.circular(7.5),
        border: Border.all(color: context.hanyu.grid),
      ),
      child: showGrid
          ? SvgPicture.asset(
              'assets/figma/review-card-grid.svg',
              fit: BoxFit.fill,
            )
          : null,
    ),
  );
}
