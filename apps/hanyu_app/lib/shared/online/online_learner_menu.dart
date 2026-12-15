import 'package:flutter/material.dart';

import '../ui_tokens.dart';
import '../widgets/learner_surface.dart';

import 'online_navigation.dart';

class OnlineLearnerMenu extends StatelessWidget {
  const OnlineLearnerMenu({
    super.key,
    required this.title,
    required this.items,
  });

  final String title;
  final List<(Widget, String, String, Widget)> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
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
            children: [
              for (final (index, (icon, label, detail, screen))
                  in items.indexed) ...[
                if (index > 0) Divider(height: 1, color: context.hanyu.border),
                ListTile(
                  minTileHeight: 64,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  leading: ExcludeSemantics(
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: context.hanyu.soft,
                      foregroundColor: context.hanyu.interactive,
                      child: icon,
                    ),
                  ),
                  title: Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(detail),
                  trailing: const Icon(Icons.chevron_right, size: 20),
                  onTap: () => openOnlinePage(context, label, screen),
                ),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}
