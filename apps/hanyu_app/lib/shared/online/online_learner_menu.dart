import 'package:flutter/material.dart';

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
  Widget build(BuildContext context) => LearnerGroup(
    title: title,
    children: [
      for (final (icon, label, detail, screen) in items)
        ListTile(
          minTileHeight: 68,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 4,
          ),
          leading: icon,
          title: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(detail),
          trailing: const Icon(Icons.chevron_right, size: 20),
          onTap: () => openOnlinePage(context, label, screen),
        ),
    ],
  );
}
