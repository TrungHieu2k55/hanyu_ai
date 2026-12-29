import 'package:flutter/material.dart';

import '../../../core/utils/vietnam_time.dart';

const adminListPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 11);

/// Denser fields and buttons than the learner screens, with one corner radius.
class AdminTheme extends StatelessWidget {
  const AdminTheme({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = theme.colorScheme;
    // Quiet edges and neutral chips; the generated greys lean brown in dark.
    final colors = base.copyWith(
      outline: dark ? base.outline.withValues(alpha: 0.55) : null,
      outlineVariant: dark ? base.outlineVariant.withValues(alpha: 0.55) : null,
      surfaceContainerHighest: Color.alphaBlend(
        base.onSurface.withValues(alpha: 0.09),
        base.surface,
      ),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: color, width: width),
        );
    final input = InputDecorationThemeData(
      filled: true,
      fillColor: colors.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(colors.outline),
      enabledBorder: border(colors.outline),
      focusedBorder: border(colors.primary, 2),
    );
    return Theme(
      data: theme.copyWith(
        colorScheme: colors,
        inputDecorationTheme: input,
        dropdownMenuTheme: DropdownMenuThemeData(inputDecorationTheme: input),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            shape: shape,
          ).merge(theme.filledButtonTheme.style),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            shape: shape,
            side: BorderSide(color: colors.outlineVariant),
          ),
        ),
      ),
      child: child,
    );
  }
}

/// Puts short fields side by side when there is room for two.
class AdminFieldPairs extends StatelessWidget {
  const AdminFieldPairs({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < 560
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          )
        : Column(
            children: [
              for (var index = 0; index < children.length; index += 2)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: children[index]),
                    const SizedBox(width: 16),
                    Expanded(
                      child: index + 1 < children.length
                          ? children[index + 1]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
            ],
          ),
  );
}

class AdminSurface extends StatelessWidget {
  const AdminSurface({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

String adminStatus(Object? value) => switch (value) {
  'draft' => 'Bản nháp',
  'in_review' => 'Chờ duyệt',
  'published' => 'Đã công bố',
  'withdrawn' => 'Đã thu hồi',
  'archived' => 'Đã xóa',
  'open' => 'Đang mở',
  'new' => 'Mới',
  'reviewing' => 'Đang xem xét',
  'resolved' => 'Đã xử lý',
  'no_change' => 'Đã đóng, giữ nội dung',
  _ => 'Chưa rõ trạng thái',
};

class AdminStatusChip extends StatelessWidget {
  const AdminStatusChip({super.key, required this.status, this.label});
  final Object? status;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (background, foreground, icon) = switch (status) {
      'published' => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
        Icons.check_rounded,
      ),
      'in_review' => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
        Icons.schedule_rounded,
      ),
      'resolved' => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
        Icons.check_rounded,
      ),
      'new' => (
        colors.errorContainer,
        colors.onErrorContainer,
        Icons.flag_outlined,
      ),
      'reviewing' => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
        Icons.schedule_rounded,
      ),
      'no_change' => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
        Icons.remove_done_rounded,
      ),
      'archived' => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
        Icons.delete_outline_rounded,
      ),
      'withdrawn' => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
        Icons.visibility_off_outlined,
      ),
      _ => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
        Icons.edit_outlined,
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label ?? adminStatus(status),
                style: theme.textTheme.labelSmall?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String adminListDate(Object? value) {
  final date = value is String ? DateTime.tryParse(value) : null;
  return date == null ? '—' : formatVietnamTime(date);
}

/// Labels and widths of the columns after the main content column.
typedef AdminListColumns = List<(String, double)>;

class AdminListHeader extends StatelessWidget {
  const AdminListHeader({required this.columns, super.key});
  final AdminListColumns columns;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.onSurface.withValues(alpha: 0.04),
      child: Padding(
        padding: adminListPadding,
        child: DefaultTextStyle(
          style: theme.textTheme.labelMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          child: Row(
            children: [
              const Expanded(child: Text('Nội dung')),
              for (final (label, width) in columns)
                SizedBox(width: width, child: Text(label)),
            ],
          ),
        ),
      ),
    );
  }
}

class AdminListRow {
  const AdminListRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.cells,
    required this.onTap,
    this.onDelete,
    this.action,
  });
  final IconData icon;
  final String title, subtitle;

  /// One widget per column. Narrow screens show them under the title.
  final List<Widget> cells;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  /// The next step for this row, such as sending it for review.
  final Widget? action;
}

/// A table on wide screens and a stacked list on narrow ones.
class AdminList extends StatelessWidget {
  const AdminList({
    required this.columns,
    required this.rows,
    required this.empty,
    super.key,
  });
  final AdminListColumns columns;
  final List<AdminListRow> rows;
  final String empty;

  static const _chevronWidth = 28.0, _deleteWidth = 48.0;
  static const _actionWidth = 116.0;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return AdminSurface(
        padding: const EdgeInsets.all(20),
        child: Text(empty),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final actions = rows.any((row) => row.action != null);
        final desktop = constraints.maxWidth >= (actions ? 820 : 650);
        return AdminSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (desktop)
                AdminListHeader(
                  columns: [
                    ...columns,
                    if (actions) ('', _actionWidth),
                    if (rows.any((row) => row.onDelete != null))
                      ('', _deleteWidth),
                    ('', _chevronWidth),
                  ],
                ),
              for (final (index, row) in rows.indexed) ...[
                if (desktop || index > 0) const Divider(height: 1),
                _row(context, row, desktop, actions),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _row(
    BuildContext context,
    AdminListRow row,
    bool desktop,
    bool actions,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: row.onTap,
      child: Padding(
        padding: adminListPadding,
        child: DefaultTextStyle.merge(
          style: theme.textTheme.bodySmall,
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  row.icon,
                  color: colors.onPrimaryContainer,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        row.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (!desktop) ...[
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 12,
                          runSpacing: 5,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: row.cells,
                        ),
                        if (row.action case final action?) ...[
                          const SizedBox(height: 8),
                          action,
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              if (desktop)
                for (final (index, cell) in row.cells.indexed)
                  SizedBox(
                    width: columns[index].$2,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: cell,
                    ),
                  ),
              if (desktop && actions)
                SizedBox(
                  width: _actionWidth,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: row.action,
                  ),
                ),
              if (row.onDelete case final onDelete?)
                SizedBox(
                  width: _deleteWidth,
                  child: IconButton(
                    tooltip: 'Xóa ${row.title}',
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    color: colors.onSurfaceVariant,
                    onPressed: onDelete,
                  ),
                ),
              SizedBox(
                width: _chevronWidth,
                child: Icon(
                  Icons.chevron_right,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
