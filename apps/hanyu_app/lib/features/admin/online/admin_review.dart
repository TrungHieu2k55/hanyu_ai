import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';

/// Moves the item from one status to another.
typedef MoveContent = Future<void> Function(String from, String to, String key);

/// The next publishing step for one list row: send a draft for review, or read
/// a waiting item and decide. Shows nothing for the other statuses.
class AdminNextStep extends StatefulWidget {
  const AdminNextStep({
    required this.status,
    required this.title,
    required this.load,
    required this.preview,
    required this.move,
    required this.onMoved,
    super.key,
  });

  static const width = 116.0;
  static bool has(Object? status) => status == 'draft' || status == 'in_review';

  final Object? status;
  final String title;

  /// Reads the version to review, which [preview] then shows.
  final Future<Json> Function() load;
  final Widget Function(Json) preview;
  final MoveContent move;
  final VoidCallback onMoved;

  @override
  State<AdminNextStep> createState() => _AdminNextStepState();
}

class _AdminNextStepState extends State<AdminNextStep> {
  static const _style = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 40)),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
  );

  /// Kept across retries, so a lost reply cannot send twice.
  final key = const Uuid().v4();
  bool sending = false;

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => sending = true);
    String message;
    try {
      await widget.move('draft', 'in_review', key);
      message = 'Đã gửi duyệt “${widget.title}”.';
      if (mounted) widget.onMoved();
    } catch (error) {
      message = onlineError(error);
    }
    if (mounted) setState(() => sending = false);
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _review() async {
    final messenger = ScaffoldMessenger.of(context);
    final target = await showDialog<String>(
      context: context,
      builder: (_) => _ReviewDialog(widget),
    );
    if (target == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          target == 'published'
              ? 'Đã công bố “${widget.title}”. Người học thấy được rồi.'
              : 'Đã trả “${widget.title}” về bản nháp.',
        ),
      ),
    );
    if (mounted) widget.onMoved();
  }

  @override
  Widget build(BuildContext context) => switch (widget.status) {
    'draft' => Tooltip(
      message: 'Gửi duyệt ${widget.title}',
      child: OutlinedButton(
        style: _style,
        onPressed: sending ? null : _send,
        child: const Text('Gửi duyệt'),
      ),
    ),
    'in_review' => Tooltip(
      message: 'Duyệt ${widget.title}',
      child: FilledButton(
        style: _style,
        onPressed: _review,
        child: const Text('Duyệt'),
      ),
    ),
    _ => const SizedBox.shrink(),
  };
}

class _ReviewDialog extends StatelessWidget {
  const _ReviewDialog(this.item);
  final AdminNextStep item;

  Widget _decide(
    BuildContext context,
    String target,
    String label, {
    bool secondary = false,
  }) => OnlineAction(
    label: label,
    intent: 'review:$target',
    secondary: secondary,
    submit: (key) async {
      await item.move('in_review', target, key);
      if (context.mounted) Navigator.pop(context, target);
    },
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('Duyệt “${item.title}”'),
    content: SizedBox(
      width: 540,
      child: OnlineResource(
        item.load,
        (data, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            item.preview(data),
            const SizedBox(height: 16),
            const Text('Người học sẽ thấy nội dung này ngay khi bạn công bố.'),
            const SizedBox(height: 12),
            _decide(context, 'published', 'Công bố'),
            const SizedBox(height: 8),
            _decide(context, 'draft', 'Trả về bản nháp', secondary: true),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Để sau'),
      ),
    ],
  );
}

/// One labelled line of read-only content.
class AdminValue extends StatelessWidget {
  const AdminValue({required this.label, required this.value, super.key});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        SelectableText(value),
      ],
    ),
  );
}

/// Explains the publishing steps above a content list.
class AdminReviewGuide extends StatelessWidget {
  const AdminReviewGuide({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Bản nháp → Chờ duyệt → Đã công bố. Người học chỉ thấy mục đã công bố.',
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
