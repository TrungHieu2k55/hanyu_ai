import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';

/// Asks once, then deletes. The server removes an item nobody has seen for good
/// and only hides one that learners may already have used. True when it is gone
/// from the list.
Future<bool> showAdminDelete(
  BuildContext context, {
  required LearnerApi api,
  required String kind,
  required String id,
  required String title,
  bool alreadyHidden = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final colors = Theme.of(context).colorScheme;
  final result = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: Text('Xóa “$title”?'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              alreadyHidden
                  ? 'Mục chưa từng công bố sẽ bị xóa hẳn và không lấy lại được. Mục đã từng công bố vẫn nằm trong Đã xóa để giữ lịch sử học.'
                  : 'Nếu chưa từng công bố, mục này bị xóa hẳn và không lấy lại được. Nếu đã công bố, người học sẽ không còn thấy và bạn vẫn khôi phục được trong Đã xóa.',
            ),
            const SizedBox(height: 20),
            FilledButtonTheme(
              data: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                ),
              ),
              child: OnlineAction(
                label: 'Xóa',
                busyLabel: 'Đang xóa…',
                intent: 'delete:$kind:$id',
                submit: (key) async {
                  final reply = await api.change(
                    'DELETE',
                    '/v1/admin/catalog/$kind/${Uri.encodeComponent(id)}',
                    key,
                  );
                  if (dialog.mounted) {
                    Navigator.pop(dialog, reply['result'] as String);
                  }
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Hủy'),
        ),
      ],
    ),
  );
  if (result == null) return false;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        result == 'deleted'
            ? 'Đã xóa hẳn “$title”.'
            : alreadyHidden
            ? '“$title” từng được công bố nên vẫn giữ trong Đã xóa.'
            : 'Đã chuyển “$title” vào Đã xóa.',
      ),
    ),
  );
  return true;
}

/// Deletes the item open in an editor, then leaves the editor.
class AdminDeleteButton extends StatelessWidget {
  const AdminDeleteButton({
    required this.api,
    required this.kind,
    required this.id,
    required this.title,
    this.enabled = true,
    super.key,
  });
  final LearnerApi api;
  final String kind, id, title;
  final bool enabled;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.error,
    ),
    icon: const Icon(Icons.delete_outline_rounded),
    label: const Text('Xóa'),
    onPressed: !enabled
        ? null
        : () async {
            final gone = await showAdminDelete(
              context,
              api: api,
              kind: kind,
              id: id,
              title: title,
            );
            if (gone && context.mounted) Navigator.pop(context);
          },
  );
}
