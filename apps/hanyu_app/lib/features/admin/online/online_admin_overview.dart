part of 'online_admin.dart';

class _Overview extends StatelessWidget {
  const _Overview({required this.api, required this.open});
  final LearnerApi api;
  final void Function(String section, [String status]) open;

  static const _kinds = [
    ('vocabulary', 'Từ vựng', Icons.translate_rounded),
    ('tests', 'Đề thi', Icons.assignment_outlined),
    ('scenarios', 'Kịch bản', Icons.forum_outlined),
    ('lessons', 'Bài học', Icons.menu_book_outlined),
  ];

  /// Null when an older server does not send the per-kind breakdown.
  static int? _count(Json data, String kind, String status) =>
      ((data['by_kind'] as Json?)?[kind] as Json?)?[status] as int?;

  /// The kind holding most of the work, so one tap lands on a useful list.
  static (String, String, IconData) _largest(Json data, String status) =>
      _kinds.reduce(
        (best, kind) =>
            (_count(data, kind.$1, status) ?? 0) >
                (_count(data, best.$1, status) ?? 0)
            ? kind
            : best,
      );

  @override
  Widget build(BuildContext context) => OnlineResource(
    () => api.get('/v1/admin/overview'),
    (data, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _nextTask(data),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final queue = _queue(context, data);
            final shortcuts = _shortcuts(context);
            if (constraints.maxWidth < 760) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [queue, const SizedBox(height: 28), shortcuts],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: queue),
                const SizedBox(width: 24),
                Expanded(flex: 3, child: shortcuts),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _nextTask(Json data) {
    final reviewing = data['in_review'] as int;
    final reports = data['open_reports'] as int;
    final drafts = data['draft'] as int;
    String mostly(String status) {
      final (kind, label, _) = _largest(data, status);
      final count = _count(data, kind, status) ?? 0;
      return count == 0 ? '' : 'Nhiều nhất là $label ($count). ';
    }

    if (reviewing > 0) {
      return _NextTask(
        character: '审',
        count: reviewing,
        title: 'mục đang chờ duyệt',
        details: '${mostly('in_review')}Duyệt xong thì công bố cho người học.',
        action: 'Duyệt học liệu',
        onTap: () => open(_largest(data, 'in_review').$1, 'in_review'),
      );
    }
    if (reports > 0) {
      return _NextTask(
        character: '改',
        count: reports,
        title: 'báo lỗi đang mở',
        details: 'Người học đã báo nội dung cần kiểm tra lại.',
        action: 'Xem báo lỗi',
        onTap: () => open('reports', 'open'),
      );
    }
    if (drafts > 0) {
      return _NextTask(
        character: '写',
        count: drafts,
        title: 'bản nháp chưa gửi duyệt',
        details: '${mostly('draft')}Có thể gửi duyệt nhiều mục một lần.',
        action: 'Mở bản nháp',
        onTap: () => open(_largest(data, 'draft').$1, 'draft'),
      );
    }
    return _NextTask(
      character: '好',
      title: 'Không còn việc chờ',
      details: 'Bạn có thể nhập thêm từ vựng hoặc đề thi.',
      action: 'Nhập từ vựng Excel',
      onTap: () => open('import'),
    );
  }

  Widget _title(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );

  Widget _queue(BuildContext context, Json data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget number(
      String kind,
      String label,
      String status,
      int? count,
    ) => Expanded(
      flex: 2,
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton(
          key: ValueKey('queue:$kind:$status'),
          style: TextButton.styleFrom(
            minimumSize: const Size(56, 48),
            alignment: AlignmentDirectional.centerEnd,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          onPressed: () =>
              open(kind == 'all' ? _largest(data, status).$1 : kind, status),
          child: Text(
            count?.toString() ?? 'Mở',
            semanticsLabel:
                '$label, ${adminStatus(status).toLowerCase()}: ${count ?? 'mở danh sách'}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: count == 0 ? colors.onSurfaceVariant : colors.primary,
              fontWeight: count == 0 ? FontWeight.w400 : FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
    Widget row(
      String kind,
      String label,
      IconData? icon,
      int? Function(String status) count,
    ) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 19, color: colors.onSurfaceVariant),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: icon == null
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final status in ['draft', 'in_review'])
            number(kind, label, status, count(status)),
        ],
      ),
    );
    // Same inset as the number buttons below, so the digits line up.
    Widget header(String text) => Expanded(
      flex: 2,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 12),
        child: Text(
          text,
          textAlign: TextAlign.end,
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
    );
    final reports = data['open_reports'] as int;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, 'Học liệu chưa công bố'),
        AdminSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 8, 4),
                child: Row(
                  children: [
                    const Spacer(flex: 3),
                    header('Bản nháp'),
                    header('Chờ duyệt'),
                  ],
                ),
              ),
              for (final (kind, label, icon) in _kinds)
                row(kind, label, icon, (status) => _count(data, kind, status)),
              const Divider(height: 1),
              row('all', 'Tất cả', null, (status) => data[status] as int?),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AdminSurface(
          child: _ShortcutRow(
            icon: Icons.outlined_flag_rounded,
            title: reports == 0
                ? 'Không có báo lỗi đang mở'
                : '$reports báo lỗi đang mở',
            onTap: () => open('reports', reports == 0 ? '' : 'open'),
          ),
        ),
      ],
    );
  }

  Widget _shortcuts(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _title(context, 'Thêm nội dung'),
      AdminSurface(
        child: Column(
          children: [
            for (final (section, title, details, icon) in [
              (
                'import',
                'Nhập từ vựng Excel',
                'Tối đa 1.000 từ mỗi lần',
                Icons.upload_file_outlined,
              ),
              (
                'exam-import',
                'Nhập đề thi Excel',
                '20 câu trong một file',
                Icons.post_add_rounded,
              ),
              (
                'lessons',
                'Soạn bài học HSK',
                'Chọn từ các từ đã công bố',
                Icons.menu_book_outlined,
              ),
            ])
              _ShortcutRow(
                icon: icon,
                title: title,
                details: details,
                onTap: () => open(section),
              ),
          ],
        ),
      ),
    ],
  );
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.details,
  });
  final IconData icon;
  final String title;
  final String? details;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 12),
      horizontalTitleGap: 12,
      minLeadingWidth: 20,
      leading: Icon(icon, size: 20, color: colors.primary),
      title: Text(
        title,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: details == null
          ? null
          : Text(
              details!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: colors.onSurfaceVariant,
      ),
      onTap: onTap,
    );
  }
}

/// The one thing to do next, on the brand colour in both themes.
class _NextTask extends StatelessWidget {
  const _NextTask({
    required this.character,
    required this.title,
    required this.details,
    required this.action,
    required this.onTap,
    this.count,
  });

  /// What the task is, in one character: 审 review, 改 correct, 写 write.
  final String character;
  final int? count;
  final String title, details, action;
  final VoidCallback onTap;

  static const _panel = Color(0xFF12454B);
  static const _muted = Color(0xFFC6E4E4);
  static const _bright = Color(0xFFCEF1EB);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: _panel,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          if (count != null)
                            TextSpan(
                              text: '$count ',
                              style: const TextStyle(
                                fontSize: 44,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1,
                              ),
                            ),
                          TextSpan(text: title),
                        ],
                      ),
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      details,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _muted,
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _bright,
                        foregroundColor: _panel,
                      ),
                      onPressed: onTap,
                      child: Text(action),
                    ),
                  ],
                ),
              ),
              if (constraints.maxWidth >= 480) ...[
                const SizedBox(width: 24),
                ExcludeSemantics(child: _WritingCell(character)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A character in the 田 grid that learners write in.
class _WritingCell extends StatelessWidget {
  const _WritingCell(this.character);
  final String character;

  @override
  Widget build(BuildContext context) {
    const line = Color(0xFF3F7379);
    return Container(
      width: 132,
      height: 132,
      decoration: BoxDecoration(
        border: Border.all(color: line, width: 1.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Divider(color: line, height: 1),
          const VerticalDivider(color: line, width: 1),
          Text(
            character,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
              fontFamily: 'Noto Sans SC',
              fontSize: 84,
              height: 1.1,
              color: _NextTask._bright,
            ),
          ),
        ],
      ),
    );
  }
}
