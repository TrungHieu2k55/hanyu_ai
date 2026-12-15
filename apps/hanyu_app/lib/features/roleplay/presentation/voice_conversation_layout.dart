import 'package:flutter/material.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';

TextStyle? conversationHanzi(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge
        ?.copyWith(color: context.hanyu.heading, fontSize: 22, height: 1.45);

class ConversationMark extends StatelessWidget {
  const ConversationMark(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.hanyu.soft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Icon(icon, size: 20, color: context.hanyu.interactive),
    ),
  );
}

class ConversationContext extends StatelessWidget {
  const ConversationContext({
    super.key,
    required this.title,
    required this.role,
    required this.completed,
    required this.maximum,
  });

  final String title;
  final String? role;
  final int completed, maximum;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.hanyu;
    return LearnerSurface(
      color: palette.soft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.record_voice_over_outlined,
                color: palette.interactive,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
            ],
          ),
          if (role != null) ...[
            const SizedBox(height: 8),
            Text('Vai của bạn: $role'),
          ],
          if (maximum > 0) ...[
            const SizedBox(height: 14),
            Text(
              'Đã hoàn thành $completed/$maximum lượt',
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: LinearProgressIndicator(
                value: (completed / maximum).clamp(0.0, 1.0).toDouble(),
                minHeight: 5,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: palette.surface,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ConversationBubble extends StatelessWidget {
  const ConversationBubble({
    super.key,
    this.learner = false,
    this.label,
    required this.children,
  });

  final bool learner;
  final String? label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.hanyu;
    const round = Radius.circular(18);
    const corner = Radius.circular(5);

    return Padding(
      padding: EdgeInsets.only(
        left: learner ? 24 : 0,
        right: learner ? 0 : 16,
        bottom: 14,
      ),
      child: Align(
        alignment: learner ? Alignment.centerRight : Alignment.centerLeft,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: learner ? palette.soft : palette.surface,
            border: Border.all(color: learner ? palette.soft : palette.border),
            borderRadius: BorderRadius.only(
              topLeft: learner ? round : corner,
              topRight: learner ? corner : round,
              bottomLeft: round,
              bottomRight: round,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label ?? (learner ? 'Bạn' : 'Bạn hội thoại AI'),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: palette.interactive,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ConversationLines extends StatelessWidget {
  const ConversationLines({
    super.key,
    required this.hanzi,
    required this.pinyin,
    required this.vietnamese,
  });

  final Widget hanzi;
  final String pinyin, vietnamese;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        hanzi,
        if (pinyin.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            pinyin,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: context.hanyu.interactive,
              height: 1.45,
            ),
          ),
        ],
        if (vietnamese.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(vietnamese, style: theme.textTheme.bodyLarge),
        ],
      ],
    );
  }
}

class ConversationComposer extends StatelessWidget {
  const ConversationComposer({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LearnerSurface(
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Lượt của bạn', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
}

class ConversationStatus extends StatelessWidget {
  const ConversationStatus({
    super.key,
    required this.icon,
    required this.message,
    this.trailing,
  });

  final IconData icon;
  final String message;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: LearnerSurface(
      color: context.hanyu.soft,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(icon, size: 20, color: context.hanyu.interactive),
          Semantics(liveRegion: true, child: Text(message)),
          if (trailing case final Widget action) action,
        ],
      ),
    ),
  );
}
