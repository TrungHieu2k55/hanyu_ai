import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/widgets/async_commit_button.dart';
import '../../../shared/widgets/brand_mark.dart';
import '../../../shared/widgets/unsaved_changes_guard.dart';

import '../../../shared/online/learning_illustration.dart';

import 'admin_illustration_field.dart';
import 'admin_list.dart';
import 'admin_sheet.dart';
import 'admin_word_links.dart';
import 'exam_sheet_import.dart';
import 'learning_report.dart';
import 'online_admin_content_fields.dart';
import 'online_admin_exam_fields.dart';
import 'online_admin_path_lessons.dart';
import 'pinyin_key.dart';
import 'word_sheet.dart';
import '../../../core/files/local_file_transfer_platform.dart' show handoffFile;
import '../../../core/files/local_file_handoff.dart';

part 'online_admin_import.dart';

class OnlineAdminPage extends StatelessWidget {
  const OnlineAdminPage({super.key, required this.api, this.signOut});

  final LearnerApi api;
  final Future<void> Function()? signOut;

  @override
  Widget build(BuildContext context) =>
      AdminTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          BrandMark(),
          SizedBox(width: 10),
          Flexible(
            child: Text('Quản trị học liệu', overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(
          height: 1,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      actions: [
        if (signOut case final action?)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: TextButton.icon(
              onPressed: action,
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Đăng xuất'),
            ),
          ),
      ],
    ),
    body: SafeArea(child: OnlineAdmin(api: api)),
  );
}

class OnlineAdmin extends StatefulWidget {
  const OnlineAdmin({super.key, required this.api});
  final LearnerApi api;

  @override
  State<OnlineAdmin> createState() => _OnlineAdminState();
}

class _OnlineAdminState extends State<OnlineAdmin> {
  String selected = 'overview';
  String initialStatus = '';

  void select(String id, [String status = '']) => setState(() {
    selected = id;
    initialStatus = status;
  });

  Future<void> _createExam(List<Json> questions, String title) async {
    final empty = _emptyDraft('tests');
    await _openEditorPage(
      context,
      'Thêm đề thi',
      _RevisionForm(
        api: widget.api,
        path: '/v1/admin/tests',
        kind: 'tests',
        create: true,
        standalone: true,
        data: empty,
        initialDraft: {
          ...empty,
          'title': title,
          'content': {...empty['content'] as Json, 'questions': questions},
        },
      ),
    );
    if (mounted) select('tests');
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    _AdminSection catalog(
      String kind,
      String idField,
      String title,
      String description,
      IconData icon,
    ) => _AdminSection(
      kind,
      'Biên tập',
      title,
      description,
      icon,
      _ContentList(
        api: api,
        collection: kind,
        kind: kind,
        idField: idField,
        initialStatus: initialStatus,
        openImport: switch (kind) {
          'vocabulary' => () => select('import'),
          'tests' => () => select('exam-import'),
          _ => null,
        },
        heading: (actions) => _WorkspaceHeading(
          title: title,
          description: description,
          actions: actions,
        ),
      ),
      ownsHeading: true,
    );
    final sections = <_AdminSection>[
      _AdminSection(
        'overview',
        'Theo dõi',
        'Tổng quan',
        'Theo dõi việc cần xử lý và mở danh sách làm việc.',
        Icons.dashboard_outlined,
        _Overview(api: api, open: select),
      ),
      _AdminSection(
        'learning-report',
        'Theo dõi',
        'Hiệu quả học tập',
        'Người học có quay lại, nhớ từ và thi tốt hơn không. '
            'Chỉ có số tổng, không có dữ liệu của từng người.',
        Icons.insights_outlined,
        AdminLearningReport(
          api: api,
          openWord: (id, hanzi) => _openEditorPage(
            context,
            hanzi,
            OnlineResource(
              statusPadding: const EdgeInsets.all(20),
              () => api.get('/v1/admin/vocabulary/$id'),
              (data, _) => _RevisionForm(
                api: api,
                path: '/v1/admin/vocabulary/$id',
                kind: 'vocabulary',
                data: data,
                standalone: true,
              ),
            ),
          ),
          openQuestion: (id, title) => openOnlinePage(
            context,
            title,
            _AdminQuestionPage(api: api, questionId: id),
          ),
        ),
      ),
      _AdminSection(
        'lessons',
        'Biên tập',
        'Bài học HSK',
        'Chọn từ đã công bố, sắp xếp bài học và quản lý phiên bản.',
        Icons.menu_book_outlined,
        OnlineAdminPathLessons(api: api),
      ),
      catalog(
        'vocabulary',
        'entry_id',
        'Từ vựng',
        'Thêm mục từ, chỉnh nghĩa và duyệt phiên bản.',
        Icons.translate_rounded,
      ),
      catalog(
        'tests',
        'test_id',
        'Đề thi',
        'Quản lý đề nghe và đọc theo cấp HSK.',
        Icons.assignment_outlined,
      ),
      _AdminSection(
        'questions',
        'Biên tập',
        'Danh sách câu hỏi',
        'Tra câu hỏi và mở đề để chỉnh sửa.',
        Icons.quiz_outlined,
        _AdminPages(
          load: (query) => api.get('/v1/admin/questions', query: query),
          questionApi: api,
          content: (data, _, _) => AdminList(
            columns: const [('Cấp HSK', 72), ('Phần thi', 96)],
            empty: 'Không tìm thấy câu hỏi phù hợp.',
            rows: [
              for (final row in jsonRows(data))
                AdminListRow(
                  icon: row['kind'] == 'listening'
                      ? Icons.headphones_outlined
                      : Icons.article_outlined,
                  title: row['prompt'] as String,
                  subtitle: [
                    if (row['test_title'] case final String title) title,
                    'Câu ${row['position']}',
                  ].join(' · '),
                  cells: [
                    Text(switch (row['hsk_level']) {
                      final int level => 'HSK $level',
                      _ => '—',
                    }),
                    Text(row['kind'] == 'listening' ? 'Nghe' : 'Đọc'),
                  ],
                  onTap: () => openOnlinePage(
                    context,
                    "${row['position']}. ${row['prompt']}",
                    _AdminQuestionPage(
                      api: api,
                      questionId: row['question_id'] as String,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      catalog(
        'scenarios',
        'scenario_id',
        'Kịch bản hội thoại',
        'Chỉnh ngữ cảnh, vai và lời thoại.',
        Icons.forum_outlined,
      ),
      _AdminSection(
        'import',
        'Nhập dữ liệu',
        'Nhập từ vựng Excel',
        'Nhập tối đa 1.000 từ mỗi lần từ Excel hoặc CSV.',
        Icons.upload_file_outlined,
        OnlineAdminImport(
          api: api,
          openDrafts: () => select('vocabulary', 'draft'),
        ),
      ),
      _AdminSection(
        'exam-import',
        'Nhập dữ liệu',
        'Nhập đề thi Excel',
        'Điền câu hỏi trong Excel, xem lại rồi lưu thành bản nháp.',
        Icons.post_add_rounded,
        AdminSurface(
          padding: const EdgeInsets.all(20),
          child: ExamSheetPanel(
            useLabel: (count) => 'Tạo đề từ $count câu này',
            onReady: (questions, title) => _createExam(questions, title),
          ),
        ),
      ),
      _AdminSection(
        'reports',
        'Hỗ trợ người học',
        'Báo lỗi và hỗ trợ',
        'Xem và xử lý báo lỗi từ người học.',
        Icons.flag_outlined,
        _ReportList(api: api, initialStatus: initialStatus),
      ),
    ];
    final current = sections.firstWhere((item) => item.id == selected);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        final workArea = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!current.ownsHeading) ...[
              _WorkspaceHeading(
                title: current.title,
                description: current.description,
              ),
              const SizedBox(height: 20),
            ],
            KeyedSubtree(
              key: ValueKey((selected, initialStatus)),
              child: current.destination,
            ),
          ],
        );
        if (!wide) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownMenu<String>(
                  key: ValueKey(selected),
                  expandedInsets: EdgeInsets.zero,
                  label: const Text('Mục quản trị'),
                  initialSelection: selected,
                  onSelected: (id) {
                    if (id != null) select(id);
                  },
                  dropdownMenuEntries: [
                    for (final item in sections)
                      DropdownMenuEntry(
                        value: item.id,
                        label: item.title,
                        leadingIcon: Icon(item.icon),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                workArea,
              ],
            ),
          );
        }
        return SizedBox.expand(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 240,
                child: Material(
                  type: MaterialType.transparency,
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (index, item) in sections.indexed) ...[
                            if (index == 0 ||
                                item.group != sections[index - 1].group)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  8,
                                  4,
                                ),
                                child: Text(
                                  item.group,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              minTileHeight: 46,
                              selected: selected == item.id,
                              selectedTileColor: colors.primaryContainer,
                              selectedColor: colors.onPrimaryContainer,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              leading: Icon(item.icon, size: 20),
                              title: Text(
                                item.title,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: selected == item.id
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              onTap: () => select(item.id),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              VerticalDivider(width: 1, color: colors.outlineVariant),
              Expanded(
                child: SingleChildScrollView(
                  key: ValueKey((selected, initialStatus)),
                  padding: EdgeInsets.symmetric(
                    horizontal: constraints.maxWidth >= 1500 ? 48 : 28,
                    vertical: 28,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1360),
                      child: workArea,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AdminSection {
  const _AdminSection(
    this.id,
    this.group,
    this.title,
    this.description,
    this.icon,
    this.destination, {
    this.ownsHeading = false,
  });

  /// The destination draws the heading itself, with its actions beside it.
  final bool ownsHeading;
  final String id, group;
  final String title;
  final String description;
  final IconData icon;
  final Widget destination;
}

class _WorkspaceHeading extends StatelessWidget {
  const _WorkspaceHeading({
    required this.title,
    required this.description,
    this.actions = const [],
  });
  final String title, description;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          description,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
    if (actions.isEmpty) return heading;
    Widget buttons(Iterable<Widget> items) => Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items.toList(),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= 860
          ? Row(
              children: [
                Expanded(child: heading),
                const SizedBox(width: 20),
                buttons(actions),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                const SizedBox(height: 16),
                // The main action comes last on the right, first when stacked.
                buttons(actions.reversed),
              ],
            ),
    );
  }
}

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

class _AdminPages extends StatefulWidget {
  const _AdminPages({
    required this.load,
    required this.content,
    this.filterStatus = false,
    this.questionApi,
    this.filterHsk = false,
    this.reportFilters = false,
    this.initialStatus = '',
    this.heading,
  });

  /// Drawn above the search field; may reload the list and read its filters.
  final Widget Function(VoidCallback, Map<String, String>)? heading;
  final Future<Json> Function(Map<String, String>) load;
  final Widget Function(Json, VoidCallback, Map<String, String>) content;
  final bool filterStatus;
  final LearnerApi? questionApi;
  final bool filterHsk;
  final bool reportFilters;
  final String initialStatus;

  @override
  State<_AdminPages> createState() => _AdminPagesState();
}

class _AdminPagesState extends State<_AdminPages> {
  int version = 0;
  final cursors = <String?>[null];
  late String status = widget.initialStatus;
  String term = '';
  String hsk = '';
  String questionKind = '';
  String testId = '';

  Future<Json> _testOptions() async {
    final all = <Json>[];
    String? after;
    do {
      final result = await widget.questionApi!.get(
        '/v1/admin/tests',
        query: {'cursor': ?after},
      );
      all.addAll(jsonRows(result));
      after = result['next_cursor'] as String?;
    } while (after != null);
    return {'items': all};
  }

  Timer? debounce;

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  Map<String, String> get filters => {
    if (status.isNotEmpty) 'status': status,
    if (term.isNotEmpty) 'q': term,
    if (hsk.isNotEmpty) 'hsk_level': hsk,
    if (questionKind.isNotEmpty) 'kind': questionKind,
    if (testId.isNotEmpty) 'test_id': testId,
  };

  void apply(VoidCallback update) => setState(() {
    update();
    cursors.removeRange(1, cursors.length);
  });

  void search(String value) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 350), () {
      if (term != value.trim()) apply(() => term = value.trim());
    });
  }

  List<Widget> _choices() => [
    if (widget.filterStatus || widget.reportFilters) ...[
      DropdownMenu<String>(
        label: const Text('Trạng thái'),
        initialSelection: status,
        onSelected: (value) {
          if (value == null || value == status) return;
          apply(() => status = value);
        },
        dropdownMenuEntries: [
          const DropdownMenuEntry(value: '', label: 'Tất cả'),
          for (final value
              in widget.reportFilters
                  ? ['open', 'new', 'reviewing', 'resolved', 'no_change']
                  : [
                      'draft',
                      'in_review',
                      'published',
                      'withdrawn',
                      'archived',
                    ])
            DropdownMenuEntry(value: value, label: adminStatus(value)),
        ],
      ),
    ],
    if (widget.filterHsk || widget.questionApi != null)
      DropdownMenu<String>(
        label: const Text('Cấp HSK'),
        initialSelection: hsk,
        onSelected: (value) => apply(() => hsk = value ?? ''),
        dropdownMenuEntries: [
          const DropdownMenuEntry(value: '', label: 'Tất cả'),
          for (var level = 1; level <= 6; level++)
            DropdownMenuEntry(value: level.toString(), label: 'HSK $level'),
        ],
      ),
    if (widget.questionApi != null)
      OnlineResource(
        _testOptions,
        (data, _) => DropdownMenu<String>(
          label: const Text('Đề thi'),
          width: 260,
          initialSelection: testId,
          enableFilter: true,
          onSelected: (value) => apply(() => testId = value ?? ''),
          dropdownMenuEntries: [
            const DropdownMenuEntry(value: '', label: 'Tất cả đề'),
            for (final test in jsonRows(data))
              DropdownMenuEntry(
                value: test['test_id'] as String,
                label: _itemTitle(test),
              ),
          ],
        ),
      ),
    if (widget.questionApi != null)
      DropdownMenu<String>(
        label: const Text('Phần thi'),
        initialSelection: questionKind,
        onSelected: (value) => apply(() => questionKind = value ?? ''),
        dropdownMenuEntries: const [
          DropdownMenuEntry(value: '', label: 'Tất cả'),
          DropdownMenuEntry(value: 'listening', label: 'Nghe'),
          DropdownMenuEntry(value: 'reading', label: 'Đọc'),
        ],
      ),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.heading case final heading?) ...[
        heading(() => setState(() => version++), filters),
        const SizedBox(height: 20),
      ],
      LayoutBuilder(
        builder: (context, constraints) {
          final choices = _choices();
          final options = Wrap(spacing: 12, runSpacing: 12, children: choices);
          final field = TextField(
            maxLength: 150,
            decoration: const InputDecoration(
              labelText: 'Tìm trong toàn bộ danh sách',
              prefixIcon: Icon(Icons.search),
              counterText: '',
            ),
            onChanged: search,
          );
          // Three or more filters do not fit beside a usable search field.
          if (constraints.maxWidth >= 720 && choices.length < 3) {
            return Row(
              children: [
                Expanded(child: field),
                const SizedBox(width: 12),
                options,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [field, const SizedBox(height: 12), options],
          );
        },
      ),
      const SizedBox(height: 16),
      OnlineResource(
        key: ValueKey((
          version,
          status,
          term,
          hsk,
          questionKind,
          testId,
          cursors.last,
        )),
        () => widget.load({...filters, 'cursor': ?cursors.last}),
        (data, reload) {
          final next = data['next_cursor'] as String?;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.content(data, reload, filters),
              if (cursors.length > 1 || next != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Trang ${cursors.length}'),
                      OutlinedButton(
                        onPressed: cursors.length <= 1
                            ? null
                            : () => setState(cursors.removeLast),
                        child: const Text('Trang trước'),
                      ),
                      OutlinedButton(
                        onPressed: next == null
                            ? null
                            : () => setState(() => cursors.add(next)),
                        child: const Text('Trang sau'),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

Json _emptyDraft(String kind) => switch (kind) {
  'tests' => {
    'title': '',
    'hsk_level': 1,
    'content': {
      'source': '',
      'license': '',
      'duration_seconds': 1200,
      'questions': [],
    },
  },
  'scenarios' => {
    'title': '',
    'scenario_id': '',
    'content': {
      'learner_role': '',
      'ai_role': '',
      'goal': '',
      'opening': emptyAdminSentence,
      'system_prompt': '',
      'source': '',
      'license': '',
      'vocabulary_entry_ids': [],
      'hsk_level': 1,
    },
  },
  _ => {
    'hanzi': '',
    'reading_key': '',
    'content': {
      'pinyin_display': '',
      'vietnamese': '',
      'hsk_level': 1,
      'examples': [],
      'source_name': '',
      'source_external_id': '',
      'source_version': '',
      'license': '',
    },
  },
};

class _ContentList extends StatelessWidget {
  const _ContentList({
    required this.api,
    required this.collection,
    required this.kind,
    required this.idField,
    required this.heading,
    this.openImport,
    this.initialStatus = '',
  });
  final Widget Function(List<Widget> actions) heading;
  final VoidCallback? openImport;
  final LearnerApi api;
  final String collection;
  final String kind;
  final String idField;
  final String initialStatus;
  String get path => '/v1/admin/$collection';

  String get _createLabel => switch (kind) {
    'tests' => 'Thêm đề thi',
    'scenarios' => 'Thêm kịch bản',
    _ => 'Thêm từ vựng',
  };

  Future<void> _openItem(
    BuildContext context,
    Json row,
    VoidCallback reload, {
    Json? initialDraft,
  }) async {
    final detailPath = '$path/${row[idField] as String}';
    await _openEditorPage(
      context,
      _itemTitle(row),
      OnlineResource(
        statusPadding: const EdgeInsets.all(20),
        () => api.get(detailPath),
        (data, _) => _RevisionForm(
          api: api,
          path: detailPath,
          kind: kind,
          data: data,
          initialDraft: initialDraft,
          standalone: true,
        ),
      ),
    );
    reload();
  }

  @override
  Widget build(BuildContext context) => _AdminPages(
    load: (query) => api.get(path, query: query),
    filterStatus: true,
    filterHsk: true,
    initialStatus: initialStatus,
    heading: (reload, filters) => heading([
      TextButton.icon(
        icon: const Icon(Icons.checklist_rounded),
        label: const Text('Xử lý nhiều mục'),
        onPressed: () async {
          await showDialog<void>(
            context: context,
            builder: (_) => _BatchDialog(
              api: api,
              kind: kind,
              path: path,
              filters: filters,
            ),
          );
          if (context.mounted) reload();
        },
      ),
      if (openImport != null)
        OutlinedButton.icon(
          icon: const Icon(Icons.upload_file_outlined),
          label: const Text('Nhập từ Excel'),
          onPressed: openImport,
        ),
      FilledButton.icon(
        icon: const Icon(Icons.add_rounded),
        label: Text(_createLabel),
        onPressed: () async {
          await _openEditorPage(
            context,
            _createLabel,
            _RevisionForm(
              api: api,
              path: path,
              kind: kind,
              create: true,
              standalone: true,
              data: _emptyDraft(kind),
            ),
          );
          if (context.mounted) reload();
        },
      ),
    ]),
    content: (data, reload, _) {
      final rows = jsonRows(data);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isEmpty)
            const AdminSurface(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('Không tìm thấy học liệu phù hợp.'),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final desktop = constraints.maxWidth >= 650;
                return AdminSurface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (desktop)
                        const AdminListHeader(columns: _catalogColumns),
                      for (final (index, row) in rows.indexed) ...[
                        if (desktop || index > 0) const Divider(height: 1),
                        _CatalogRow(
                          row: row,
                          collection: collection,
                          desktop: desktop,
                          onOpen: () => _openItem(context, row, reload),
                          onManage: () async {
                            final changed = await _showCatalogManagement(
                              context,
                              api: api,
                              kind: kind,
                              id: row[idField] as String,
                              row: row,
                            );
                            if (!context.mounted || !changed) return;
                            reload();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  row['archived'] == true
                                      ? 'Đã khôi phục học liệu.'
                                      : row['published_revision_id'] != null
                                      ? 'Đã thu hồi bản đang công bố.'
                                      : 'Đã lưu trữ học liệu.',
                                ),
                              ),
                            );
                          },
                          onHistory: () async {
                            final draft = await _showHistory(
                              context,
                              api: api,
                              kind: kind,
                              id: row[idField] as String,
                              data: row,
                              canReuse: row['archived'] != true,
                            );
                            if (context.mounted && draft != null) {
                              await _openItem(
                                context,
                                row,
                                reload,
                                initialDraft: draft,
                              );
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
        ],
      );
    },
  );
}

const _catalogLevelWidth = 72.0;
const _catalogStatusWidth = 208.0;
const _catalogActionWidth = 154.0;
const _catalogColumns = [
  ('Cấp HSK', _catalogLevelWidth),
  ('Trạng thái và phiên bản', _catalogStatusWidth),
  ('Thao tác', _catalogActionWidth),
];

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.row,
    required this.collection,
    required this.desktop,
    required this.onOpen,
    required this.onHistory,
    required this.onManage,
  });
  final Json row;
  final String collection;
  final bool desktop;
  final VoidCallback onOpen;
  final VoidCallback onHistory;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = row['content'] as Json? ?? const {};
    final level = (row['hsk_level'] ?? content['hsk_level']) as int?;
    final subtitle = <String>[
      if (collection == 'vocabulary') ...[
        if (content['pinyin_display'] case final String pinyin) pinyin,
        if (content['vietnamese'] case final String meaning) meaning,
      ],
      if (!desktop && level != null) 'HSK $level',
      if (collection == 'tests')
        if (content['questions'] case final List questions)
          '${questions.length} câu hỏi',
      if (collection == 'scenarios')
        if (content['goal'] case final String goal) goal,
    ].join(' · ');
    final actions = _CatalogRowActions(
      row: row,
      onOpen: onOpen,
      onHistory: onHistory,
      onManage: onManage,
    );
    return Padding(
      padding: adminListPadding,
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: onOpen,
                    canRequestFocus: false,
                    excludeFromSemantics: true,
                    child: Text(
                      _itemTitle(row),
                      style: collection == 'vocabulary'
                          ? theme.textTheme.titleLarge?.copyWith(
                              fontFamily: 'Noto Sans SC',
                              fontWeight: FontWeight.w500,
                              height: 1.3,
                            )
                          : theme.textTheme.titleSmall,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (!desktop) ...[
                    const SizedBox(height: 7),
                    _VersionLabels(data: row),
                    const SizedBox(height: 6),
                    actions,
                  ],
                ],
              ),
            ),
          ),
          if (desktop) ...[
            SizedBox(
              width: _catalogLevelWidth,
              child: Text(
                level == null ? '—' : 'HSK $level',
                style: theme.textTheme.bodySmall,
              ),
            ),
            SizedBox(
              width: _catalogStatusWidth,
              child: _VersionLabels(data: row),
            ),
            SizedBox(width: _catalogActionWidth, child: actions),
          ],
        ],
      ),
    );
  }
}

enum _CatalogAction { history, manage }

class _CatalogRowActions extends StatelessWidget {
  const _CatalogRowActions({
    required this.row,
    required this.onOpen,
    required this.onHistory,
    required this.onManage,
  });

  final Json row;
  final VoidCallback onOpen, onHistory, onManage;

  @override
  Widget build(BuildContext context) {
    final archived = row['archived'] == true;
    final published = row['published_revision_id'] != null;
    final title = _itemTitle(row);
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(onPressed: onOpen, child: Text(archived ? 'Xem' : 'Sửa')),
        PopupMenuButton<_CatalogAction>(
          tooltip: 'Quản lý $title',
          position: PopupMenuPosition.under,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Quản lý',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const Icon(Icons.expand_more_rounded, size: 18),
                ],
              ),
            ),
          ),
          onSelected: (action) => switch (action) {
            _CatalogAction.history => onHistory(),
            _CatalogAction.manage => onManage(),
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: _CatalogAction.history,
              child: Text('Lịch sử phiên bản'),
            ),
            PopupMenuItem(
              value: _CatalogAction.manage,
              child: Text(
                archived
                    ? 'Khôi phục'
                    : published
                    ? 'Thu hồi bản đang công bố'
                    : 'Lưu trữ',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

Future<Json> _setCatalogArchived(
  LearnerApi api,
  String kind,
  String id,
  bool archived,
  String key,
) => api.write('/v1/admin/catalog/$kind/$id/archive', key, {
  'archived': archived,
});

Future<Json> _withdrawCatalogRevision(
  LearnerApi api,
  String kind,
  String revision,
  String key,
) => api.write('/v1/admin/content/$kind/revisions/$revision/transitions', key, {
  'expected_status': 'published',
  'target_status': 'withdrawn',
});

Future<bool> _showCatalogManagement(
  BuildContext context, {
  required LearnerApi api,
  required String kind,
  required String id,
  required Json row,
}) async {
  final archived = row['archived'] == true;
  final live = row['published_revision_id'] as String?;
  final label = archived
      ? 'Khôi phục'
      : live == null
      ? 'Lưu trữ'
      : 'Thu hồi';
  final item = _itemTitle(row);
  final version = row['published_revision'];
  final explanation = archived
      ? 'Mục này sẽ quay lại danh sách quản lý. Bạn có thể mở để sửa và gửi duyệt.'
      : live == null
      ? 'Mục này sẽ được chuyển vào bộ lọc Đã lưu trữ. Bạn có thể khôi phục khi cần. Lịch sử vẫn được giữ.'
      : 'Người học sẽ không còn thấy ${version == null ? 'bản đang công bố' : 'bản v$version'}. Các bản nháp vẫn được giữ.';
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text('$label học liệu?'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(item, style: Theme.of(dialog).textTheme.titleSmall),
                const SizedBox(height: 8),
                Text(explanation),
                const SizedBox(height: 20),
                OnlineAction(
                  label: label,
                  intent: '$kind:$id:$label:$live',
                  submit: (key) async {
                    if (archived || live == null) {
                      await _setCatalogArchived(api, kind, id, !archived, key);
                    } else {
                      await _withdrawCatalogRevision(api, kind, live, key);
                    }
                    if (dialog.mounted) Navigator.pop(dialog, true);
                  },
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
      ) ??
      false;
}

class _VersionLabels extends StatelessWidget {
  const _VersionLabels({required this.data, this.editor = false});
  final Json data;
  final bool editor;

  @override
  Widget build(BuildContext context) {
    final latest = data['latest'] as Json;
    final liveId = data['published_revision_id'] as String?;
    final liveRevision = data['published_revision'];
    final latestNumber = latest['revision'];
    final twoVersions = liveId != null && liveId != latest['id'];
    final latestStatus = data['archived'] == true
        ? 'archived'
        : latest['status'];
    String withVersion(String label, Object? number) =>
        number == null ? label : '$label · v$number';
    return Wrap(
      spacing: 6,
      runSpacing: 5,
      children: [
        if (twoVersions)
          AdminStatusChip(
            status: 'published',
            label: withVersion('Đang công bố', liveRevision),
          ),
        AdminStatusChip(
          status: latestStatus,
          label: withVersion(
            editor && twoVersions
                ? 'Đang biên tập: ${adminStatus(latestStatus)}'
                : twoVersions && latestStatus == 'draft'
                ? 'Bản nháp mới'
                : adminStatus(latestStatus),
            latestNumber,
          ),
        ),
      ],
    );
  }
}

String _itemTitle(Json row) =>
    (row['hanzi'] ??
            row['title'] ??
            row['scenario_id'] ??
            'HSK ${row['hsk_level']}')
        as String;

(String, int?)? _batchRevision(Json row, String target) {
  if (row['archived'] == true) return null;
  final latest = row['latest'] as Json;
  if (target == 'withdrawn') {
    final id = row['published_revision_id'] as String?;
    return id == null ? null : (id, row['published_revision'] as int?);
  }
  final expected = target == 'published' ? 'in_review' : 'draft';
  return latest['status'] == expected
      ? (latest['id'] as String, latest['revision'] as int?)
      : null;
}

/// A page without its own scroll view, so the editor can pin its actions.
Future<void> _openEditorPage(
  BuildContext context,
  String title,
  Widget child,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => AdminTheme(
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(child: child),
      ),
    ),
  ),
);

class _BatchDialog extends StatefulWidget {
  const _BatchDialog({
    required this.api,
    required this.kind,
    required this.path,
    required this.filters,
  });
  final LearnerApi api;
  final String kind;
  final String path;
  final Map<String, String> filters;

  @override
  State<_BatchDialog> createState() => _BatchDialogState();
}

class _BatchDialogState extends State<_BatchDialog> {
  static const _labels = {
    'in_review': 'Gửi duyệt',
    'published': 'Công bố',
    'withdrawn': 'Thu hồi',
  };
  static const _expected = {
    'in_review': 'draft',
    'published': 'in_review',
    'withdrawn': 'published',
  };
  // Small enough for one transaction to finish within the client timeout.
  static const _chunk = 10;

  final rows = <Json>[];
  final selected = <String>{};
  final results = <String, String>{};
  final keys = <String, String>{};
  late String target = widget.filters['status'] == 'in_review'
      ? 'published'
      : 'in_review';
  String? next, problem;
  bool loading = false;
  bool busy = false;
  int ticket = 0;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load({bool more = false}) async {
    final current = ++ticket;
    setState(() {
      loading = true;
      problem = null;
      if (!more) {
        rows.clear();
        next = null;
      }
    });
    try {
      final data = await widget.api.get(
        widget.path,
        query: {
          'limit': '100',
          'q': ?widget.filters['q'],
          'hsk_level': ?widget.filters['hsk_level'],
          // A live version may have a newer draft, so withdrawals are not
          // narrowed by the latest status.
          if (target != 'withdrawn') 'status': _expected[target]!,
          'cursor': ?(more ? next : null),
        },
      );
      if (!mounted || current != ticket) return;
      setState(() {
        rows.addAll(jsonRows(data));
        next = data['next_cursor'] as String?;
      });
    } catch (error) {
      if (mounted && current == ticket) {
        setState(() => problem = onlineError(error));
      }
    } finally {
      if (mounted && current == ticket) setState(() => loading = false);
    }
  }

  Map<String, (Json, int?)> get eligible => {
    for (final row in rows)
      if (_batchRevision(row, target) case (final id, final version))
        id: (row, version),
  };

  Future<void> _one(String id) async {
    try {
      await widget.api.write(
        '/v1/admin/content/${widget.kind}/revisions/$id/transitions',
        keys.putIfAbsent(id, () => const Uuid().v4()),
        {'target_status': target, 'expected_status': _expected[target]},
      );
      results[id] = 'Thành công';
    } on LearnerApiError catch (error) {
      results[id] = error.message;
    } catch (_) {
      results[id] = 'Chưa xác nhận được kết quả. Hãy tải lại danh sách.';
    }
  }

  Future<void> _many(List<String> ids) async {
    if (ids.length == 1) return _one(ids.single);
    try {
      await widget.api.write(
        '/v1/admin/content/bulk-transitions',
        const Uuid().v4(),
        {
          'items': [
            for (final id in ids) {'kind': widget.kind, 'revision_id': id},
          ],
          'expected_status': _expected[target],
          'target_status': target,
        },
      );
      for (final id in ids) {
        results[id] = 'Thành công';
      }
    } on LearnerApiError catch (error) {
      if (error.retryable) {
        for (final id in ids) {
          results[id] = error.message;
        }
        return;
      }
      // The server rejected and rolled back the group. Find the invalid items
      // without holding back the others.
      for (final id in ids) {
        await _one(id);
        if (mounted) setState(() {});
      }
    } catch (_) {
      for (final id in ids) {
        results[id] = 'Chưa xác nhận được kết quả. Hãy tải lại danh sách.';
      }
    }
  }

  Future<void> apply() async {
    final label = _labels[target]!;
    final chosen = {
      for (final entry in eligible.entries)
        if (selected.contains(entry.key)) entry.key: entry.value,
    };
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('$label ${chosen.length} mục?'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (target != 'in_review')
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  target == 'published'
                      ? 'Người học sẽ thấy các phiên bản này ngay sau khi công bố.'
                      : 'Người học sẽ không còn thấy các phiên bản này.',
                ),
              ),
            for (final (row, version) in chosen.values.take(10))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  _itemTitle(row) + (version == null ? '' : ' · v$version'),
                ),
              ),
            if (chosen.length > 10) Text('và ${chosen.length - 10} mục khác'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => busy = true);
    final ids = chosen.keys.toList();
    for (var start = 0; start < ids.length; start += _chunk) {
      await _many(ids.skip(start).take(_chunk).toList());
      if (!mounted) return;
      setState(() {});
    }
    setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final items = eligible;
    final locked = busy || loading || results.isNotEmpty;
    final succeeded = results.values.where((v) => v == 'Thành công').length;
    final all = items.isNotEmpty && items.keys.every(selected.contains);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: const Text('Xử lý nhiều mục'),
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownMenu<String>(
                label: const Text('Thao tác'),
                initialSelection: target,
                enabled: !locked,
                onSelected: (value) {
                  if (value == null || value == target) return;
                  target = value;
                  selected.clear();
                  keys.clear();
                  unawaited(load());
                },
                dropdownMenuEntries: [
                  for (final entry in _labels.entries)
                    DropdownMenuEntry(value: entry.key, label: entry.value),
                ],
              ),
              const SizedBox(height: 12),
              if (results.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    busy
                        ? 'Đã xử lý ${results.length}/${selected.length} mục.'
                        : 'Thành công $succeeded/${results.length} mục.',
                  ),
                )
              else if (items.isNotEmpty)
                CheckboxListTile(
                  title: Text('Chọn tất cả ${items.length} mục đã tải'),
                  value: all
                      ? true
                      : selected.isEmpty
                      ? false
                      : null,
                  tristate: true,
                  onChanged: locked
                      ? null
                      : (_) => setState(
                          () => all
                              ? selected.clear()
                              : selected.addAll(items.keys),
                        ),
                )
              else if (!loading && problem == null)
                const Text('Không có mục phù hợp với thao tác và bộ lọc này.'),
              if (items.isNotEmpty) const Divider(height: 1),
              for (final entry in items.entries)
                CheckboxListTile(
                  title: Text(_itemTitle(entry.value.$1)),
                  subtitle: Text(
                    [
                      if (entry.value.$2 case final int version) 'v$version',
                      ?results[entry.key],
                    ].join(' · '),
                  ),
                  value: selected.contains(entry.key),
                  onChanged: locked
                      ? null
                      : (enabled) => setState(
                          () => enabled == true
                              ? selected.add(entry.key)
                              : selected.remove(entry.key),
                        ),
                ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: 'Đang tải',
                    ),
                  ),
                ),
              if (problem case final String message) ...[
                Semantics(liveRegion: true, child: Text(message)),
                TextButton(
                  onPressed: () => load(more: rows.isNotEmpty),
                  child: const Text('Thử lại'),
                ),
              ] else if (next != null && !locked)
                TextButton(
                  onPressed: () => load(more: true),
                  child: const Text('Tải thêm mục'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: locked || selected.isEmpty ? null : apply,
            child: Text(busy ? 'Đang xử lý' : 'Áp dụng'),
          ),
        ],
      ),
    );
  }
}

class _RevisionForm extends StatefulWidget {
  const _RevisionForm({
    required this.api,
    required this.path,
    required this.kind,
    required this.data,
    this.create = false,
    this.initialDraft,
    this.focusQuestion,
    this.standalone = false,
  });

  /// Fills the page: fields scroll while the actions stay at the bottom.
  final bool standalone;
  final LearnerApi api;
  final String path;
  final String kind;
  final Json data;
  final bool create;
  final Json? initialDraft;
  final Json? focusQuestion;
  @override
  State<_RevisionForm> createState() => _RevisionFormState();
}

class _RevisionFormState extends State<_RevisionForm> {
  late Json data = widget.data;
  late bool create = widget.create;
  static const encoder = JsonEncoder.withIndent('  ');
  late final editor = TextEditingController(
    text: encoder.convert(
      widget.initialDraft ?? (create ? data : data['content']),
    ),
  );
  final reason = TextEditingController();
  final formKey = GlobalKey<FormState>();
  String? notice;
  bool savingRevision = false;
  bool revisionConflict = false;

  @override
  void initState() {
    super.initState();
    if (widget.focusQuestion case final Json question) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || data['archived'] == true) return;
        final content = jsonDecode(editor.text) as Json;
        final questions = jsonRows(content, 'questions');
        final adjusted = await showAdminQuestionEditor(
          context,
          api: widget.api,
          questions: questions,
          question: question,
        );
        if (!mounted || adjusted == null) return;
        final updated =
            [
              ...questions.where(
                (row) => row['position'] != question['position'],
              ),
              adjusted,
            ]..sort(
              (a, b) => (a['position'] as int).compareTo(b['position'] as int),
            );
        _edit({...content, 'questions': updated});
      });
    }
  }

  @override
  void dispose() {
    editor.dispose();
    reason.dispose();
    super.dispose();
  }

  String get _idField => switch (widget.kind) {
    'tests' => 'test_id',
    'scenarios' => 'scenario_id',
    _ => 'entry_id',
  };

  String get path => widget.create && !create
      ? "${widget.path}/${data[_idField]}"
      : widget.path;

  void _edit(Json value) => setState(() {
    editor.text = encoder.convert(value);
    notice = null;
  });

  /// Fills in the codes the server needs and nobody should have to invent.
  Json _complete(Json edited) {
    if (widget.kind == 'scenarios') {
      return create
          ? {...edited, 'scenario_id': _scenarioCode(edited['title'] as String)}
          : edited;
    }
    if (widget.kind != 'vocabulary') return edited;
    final content = create ? edited['content'] as Json : edited;
    final hanzi = ((create ? edited : data)['hanzi'] as String).trim();
    final typed = create ? edited['reading_key'] as String : '';
    final pinyin = content['pinyin_display'] as String;
    final reading = create
        ? typed.trim().isEmpty
              ? readPinyin(pinyin, hanzi).key
              : normalReading(typed)
        : data['reading_key'] as String?;
    String filled(String key, String fallback) =>
        switch ((content[key] as String? ?? '').trim()) {
          '' => fallback,
          final String value => value,
        };
    final completed = {
      ...content,
      'pinyin_display': accentPinyin(pinyin),
      'source_external_id': filled(
        'source_external_id',
        automaticWordId(hanzi, reading ?? ''),
      ),
      'source_version': filled('source_version', '1'),
    };
    return create
        ? {...edited, 'reading_key': reading, 'content': completed}
        : completed;
  }

  final _codeSuffix = const Uuid().v4().substring(0, 6);

  /// A readable code from the title; the suffix keeps two alike titles apart.
  String _scenarioCode(String title) {
    final words = plainLatin(title.toLowerCase())
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^[^a-z]+|-+$'), '');
    final base = words.isEmpty ? 'kich-ban' : words;
    final short = base.length > 50 ? base.substring(0, 50) : base;
    return '$short-$_codeSuffix';
  }

  Future<void> _reviewLatest() async {
    final latest = await widget.api.get(path);
    if (!mounted) return;
    final version = (latest['latest'] as Json)['revision'];
    final useLatest = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text('Máy chủ đang ở phiên bản $version'),
        content: SizedBox(
          width: 480,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Đối chiếu trước khi lưu. Lần lưu sau sẽ tạo phiên bản mới từ bản soạn của bạn.',
              ),
              ExpansionTile(
                title: const Text('Nội dung trên máy chủ'),
                children: [
                  _HistoryContent(
                    api: widget.api,
                    kind: widget.kind,
                    content: latest['content'] as Json,
                  ),
                ],
              ),
              ExpansionTile(
                title: const Text('Bản soạn của bạn'),
                children: [
                  _HistoryContent(
                    api: widget.api,
                    kind: widget.kind,
                    content: jsonDecode(editor.text) as Json,
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Để sau'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Dùng phiên bản này làm mốc'),
          ),
        ],
      ),
    );
    if (!mounted || useLatest != true) return;
    setState(() {
      data = latest;
      revisionConflict = false;
      notice = 'Bản soạn vẫn được giữ. Hãy kiểm tra rồi bấm lưu phiên bản mới.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final latest = data['latest'] as Json?;
    final status = latest?['status'];
    final original = encoder.convert(create ? data : data['content']);
    final payload = jsonDecode(editor.text) as Json;
    final content = create ? payload['content'] as Json : payload;
    final exam = widget.kind == 'tests';
    final titleKey = widget.kind == 'vocabulary' ? 'hanzi' : 'title';
    void updateContent(Json value) =>
        _edit(create ? {...payload, 'content': value} : value);
    final archived = data['archived'] == true;
    final publishedId = data['published_revision_id'] as String?;
    final targets = switch (status) {
      'draft' => [('in_review', 'Gửi duyệt')],
      'in_review' => [('draft', 'Trả về bản nháp'), ('published', 'Công bố')],
      'published' => [('withdrawn', 'Thu hồi')],
      _ => <(String, String)>[],
    };
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (create)
          Text('Bản nháp mới', style: Theme.of(context).textTheme.titleMedium)
        else
          _VersionLabels(data: data, editor: true),
        if (!create)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.history_rounded),
              label: const Text('Lịch sử phiên bản'),
              onPressed: savingRevision
                  ? null
                  : () async {
                      final historical = await _showHistory(
                        context,
                        api: widget.api,
                        kind: widget.kind,
                        id: data[_idField] as String,
                        data: data,
                        canReuse: !archived,
                      );
                      if (!context.mounted || historical == null) return;
                      if (editor.text != original &&
                          !await confirmOnline(
                            context,
                            'Thay bản soạn chưa lưu?',
                            'Nội dung phiên bản đã chọn sẽ thay phần đang nhập.',
                          )) {
                        return;
                      }
                      if (!mounted) return;
                      _edit(historical);
                    },
            ),
          ),
        const SizedBox(height: 12),
        IgnorePointer(
          ignoring: (savingRevision && create) || archived,
          child: ExcludeFocus(
            excluding: (savingRevision && create) || archived,
            child: Form(
              key: formKey,
              child: AdminSurface(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (create) ...[
                      AdminFieldPairs(
                        children: [
                          AdminTextField(
                            key: ValueKey(titleKey),
                            label: switch (widget.kind) {
                              'tests' => 'Tên đề thi',
                              'scenarios' => 'Tên kịch bản',
                              _ => 'Hán tự',
                            },
                            value: payload[titleKey] as String,
                            limit: titleKey == 'hanzi' ? 100 : 200,
                            onChanged: (value) =>
                                _edit({...payload, titleKey: value}),
                          ),
                          if (exam)
                            AdminHskField(
                              level: payload['hsk_level'] as int,
                              onChanged: (value) =>
                                  _edit({...payload, 'hsk_level': value}),
                            ),
                        ],
                      ),
                    ],
                    if (exam)
                      AdminExamFields(
                        key: ValueKey((
                          create,
                          latest?['id'],
                          jsonRows(content, 'questions').isEmpty,
                        )),
                        api: widget.api,
                        level:
                            (create ? payload['hsk_level'] : data['hsk_level'])
                                as int,
                        content: content,
                        onChanged: updateContent,
                      )
                    else ...[
                      AdminContentFields(
                        key: ValueKey((create, latest?['id'])),
                        kind: widget.kind,
                        api: widget.api,
                        entryId: data['entry_id'] as String?,
                        content: content,
                        onChanged: updateContent,
                        newWord:
                            create &&
                                widget.kind == 'vocabulary' &&
                                (payload['reading_key'] as String)
                                    .trim()
                                    .isEmpty
                            ? payload['hanzi'] as String
                            : null,
                        advanced: [
                          if (create && widget.kind == 'vocabulary')
                            AdminTextField(
                              key: const ValueKey('reading_key'),
                              label: 'Cách đọc dạng số',
                              helperText: 'Chỉ cần khi app không đọc được Pinyin, ví dụ ni3hao3.',
                              limit: 300,
                              requiredValue: false,
                              value: payload['reading_key'] as String,
                              validate: (value) =>
                                  value.isEmpty || normalReading(value) != null
                                  ? null
                                  : 'Nhập Pinyin kèm số thanh điệu 1–5.',
                              onChanged: (value) =>
                                  _edit({...payload, 'reading_key': value}),
                            ),
                        ],
                      ),
                      AdminIllustrationField(
                        key: ValueKey(('illustration', create, latest?['id'])),
                        api: widget.api,
                        label: widget.kind == 'scenarios'
                            ? 'Ảnh bìa kịch bản'
                            : 'Ảnh minh họa mục từ',
                        value: content['illustration'] as Json?,
                        onChanged: (image) =>
                            updateContent({...content, 'illustration': image}),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!archived &&
            !create &&
            widget.kind == 'vocabulary' &&
            data['published_revision_id'] != null &&
            data['entry_id'] is String) ...[
          const SizedBox(height: 12),
          OnlineAction(
            label: 'AI gợi ý câu ví dụ',
            intent: 'admin-coach:${data['entry_id']}:${latest?['id']}',
            secondary: true,
            submit: (key) async {
              final content = jsonDecode(editor.text) as Json;
              final response = await widget.api.write(
                '/v1/admin/vocabulary-coach',
                key,
                {
                  'mode': 'example',
                  'entry_ids': [data['entry_id']],
                  'hsk_level': content['hsk_level'] ?? 1,
                },
              );
              if (!context.mounted) return;
              final suggestions = jsonRows(
                response['output'] as Json,
                'examples',
              );
              final accepted = await showDialog<bool>(
                context: context,
                builder: (dialog) => AlertDialog(
                  scrollable: true,
                  title: const Text('Ví dụ AI tạo · cần kiểm duyệt'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final item in suggestions)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            "${item['hanzi']}\n${item['pinyin']}\n${item['vietnamese']}",
                          ),
                        ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Bỏ qua'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Thêm vào bản nháp'),
                    ),
                  ],
                ),
              );
              if (!mounted || accepted != true) return;
              final current = jsonDecode(editor.text) as Json;
              _edit({
                ...current,
                'examples': [
                  ...jsonRows(current, 'examples'),
                  ...suggestions.map(
                    (example) => {
                      ...example,
                      'provenance': {
                        'kind': 'ai',
                        'provider': response['provider'],
                        'model': response['model'],
                        'request_key': key,
                      },
                    },
                  ),
                ].take(5).toList(),
              });
            },
          ),
        ],
        if (!archived &&
            publishedId != null &&
            publishedId != latest?['id']) ...[
          const SizedBox(height: 12),
          OnlineAction(
            label: 'Thu hồi bản đang công bố',
            secondary: true,
            intent: 'withdraw:$publishedId',
            enabled: !savingRevision && editor.text == original,
            submit: (key) async {
              if (!await confirmOnline(
                context,
                'Thu hồi bản đang công bố?',
                'Người học sẽ không thấy học liệu này trong danh mục. Bản nháp vẫn được giữ.',
              )) {
                return;
              }
              if (!mounted) return;
              await _withdrawCatalogRevision(
                widget.api,
                widget.kind,
                publishedId,
                key,
              );
              if (mounted) {
                setState(() {
                  data = {
                    ...data,
                    'published_revision_id': null,
                    'published_revision': null,
                  };
                  notice = 'Đã thu hồi bản đang công bố.';
                });
              }
            },
          ),
        ],
        if (!create &&
            (archived || (publishedId == null && status != 'published'))) ...[
          const SizedBox(height: 12),
          OnlineAction(
            label: archived ? 'Khôi phục học liệu' : 'Lưu trữ học liệu',
            secondary: true,
            intent: path + archived.toString(),
            enabled: !savingRevision && editor.text == original,
            submit: (key) async {
              if (!await confirmOnline(
                context,
                archived ? 'Khôi phục học liệu?' : 'Lưu trữ học liệu?',
                'Lịch sử học và các phiên bản vẫn được giữ.',
              )) {
                return;
              }
              if (!mounted) return;
              final result = await _setCatalogArchived(
                widget.api,
                widget.kind,
                data[_idField] as String,
                !archived,
                key,
              );
              if (mounted) {
                setState(() {
                  data = {...data, 'archived': result['archived']};
                  notice = archived
                      ? 'Đã khôi phục học liệu.'
                      : 'Đã lưu trữ học liệu.';
                });
              }
            },
          ),
        ],
        if (!archived && targets.isNotEmpty) ...[
          const SizedBox(height: 16),
          TextField(
            controller: reason,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Lý do chuyển trạng thái',
              helperText: 'Không bắt buộc. Lưu cùng lịch sử khi gửi, duyệt hoặc thu hồi.',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ],
    );
    final dirty = editor.text.trim() != original;
    // A clean version under review only needs a decision; edits need saving first.
    final reviewing = status == 'in_review';
    final buttons = <Widget>[
      if (!archived && (!reviewing || dirty))
        OnlineAction(
          key: const ValueKey('save'),
          label: create ? 'Tạo bản nháp' : 'Lưu phiên bản mới',
          intent: 'edit:${latest?['id']}:${editor.text}',
          enabled:
              !savingRevision &&
              !archived &&
              !revisionConflict &&
              editor.text.trim().isNotEmpty &&
              editor.text.trim() != original,
          submit: (key) async {
            if (formKey.currentState?.validate() != true) {
              throw const LearnerApiError(
                'INVALID_CONTENT',
                'Kiểm tra các trường được đánh dấu rồi lưu lại.',
              );
            }
            final submitted = editor.text;
            final edited = _complete(jsonDecode(submitted) as Json);
            setState(() => savingRevision = true);
            try {
              final value = await widget.api.write(
                create ? path : '$path/revisions',
                key,
                create
                    ? edited
                    : {
                        'expected_latest_revision': latest!['revision'],
                        'content': edited,
                      },
              );
              if (!mounted) return;
              setState(() {
                final hasNewEdits = editor.text != submitted;
                if (!hasNewEdits || create) {
                  editor.text = encoder.convert(value['content']);
                }
                data = value;
                create = false;
                notice = hasNewEdits
                    ? 'Còn chỉnh sửa chưa lưu.'
                    : 'Đã lưu bản nháp.';
              });
            } on LearnerApiError catch (error) {
              if (error.code != 'STALE_VERSION' || create) rethrow;
              if (mounted) setState(() => revisionConflict = true);
            } finally {
              if (mounted) setState(() => savingRevision = false);
            }
          },
        ),
      if (!archived && (!reviewing || !dirty))
        for (final (target, label) in targets)
          OnlineAction(
            key: ValueKey(target),
            secondary: target != 'in_review' && target != 'published',
            label: label,
            intent: '${latest?['id']}:$target:${reason.text}',
            enabled:
                !savingRevision &&
                !revisionConflict &&
                editor.text.trim() == original,
            submit: (key) async {
              if (!await confirmOnline(
                context,
                '$label phiên bản này?',
                'Thao tác áp dụng cho nội dung đã lưu trên máy chủ.',
              )) {
                return;
              }
              final revision = await widget.api.write(
                '/v1/admin/content/${widget.kind}/revisions/${latest!['id']}/transitions',
                key,
                {
                  'expected_status': status,
                  'target_status': target,
                  if (reason.text.trim().isNotEmpty)
                    'reason': reason.text.trim(),
                },
              );
              if (mounted) {
                setState(() {
                  data = {
                    ...data,
                    'latest': revision,
                    if (target == 'published')
                      'published_revision_id': revision['id'],
                    if (target == 'published')
                      'published_revision': revision['revision'],
                    if (target == 'withdrawn' && publishedId == revision['id'])
                      'published_revision_id': null,
                    if (target == 'withdrawn' && publishedId == revision['id'])
                      'published_revision': null,
                  };
                  notice = 'Đã cập nhật trạng thái.';
                });
              }
            },
          ),
    ];
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (revisionConflict) ...[
          Semantics(
            liveRegion: true,
            child: const Text(
              'Có phiên bản mới trên máy chủ. Bản soạn của bạn vẫn được giữ.',
            ),
          ),
          OnlineAction(
            label: 'Xem phiên bản mới',
            intent: 'latest:$path',
            submit: (_) => _reviewLatest(),
          ),
        ],
        if (notice != null) ...[
          Semantics(liveRegion: true, child: Text(notice!)),
          const SizedBox(height: 8),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, button) in buttons.indexed) ...[
              if (index > 0) const SizedBox(width: 12),
              Expanded(key: button.key, child: button),
            ],
          ],
        ),
      ],
    );
    final showActions = buttons.isNotEmpty || notice != null;
    Widget centered(Widget child) => Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
    return UnsavedChangesGuard(
      dirty: dirty,
      busy: savingRevision,
      child: widget.standalone
          ? Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: centered(form),
                  ),
                ),
                if (showActions)
                  Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: Column(
                      children: [
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          child: centered(actions),
                        ),
                      ],
                    ),
                  ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                form,
                if (showActions) ...[const SizedBox(height: 16), actions],
              ],
            ),
    );
  }
}

class _ReportList extends StatelessWidget {
  const _ReportList({required this.api, this.initialStatus = ''});
  final LearnerApi api;
  final String initialStatus;
  @override
  Widget build(BuildContext context) => _AdminPages(
    load: (query) => api.get('/v1/admin/reports', query: query),
    reportFilters: true,
    initialStatus: initialStatus,
    content: (data, reload, _) => AdminList(
      columns: const [('Gửi lúc', 136), ('Trạng thái', 176)],
      empty: 'Không có báo lỗi phù hợp.',
      rows: [
        for (final report in jsonRows(data))
          AdminListRow(
            icon: Icons.flag_outlined,
            title: report['message'] as String,
            subtitle: switch ((report['context'] as Json?)?['target_kind']) {
              'vocabulary' => 'Từ vựng',
              'question' => 'Câu hỏi',
              'scenario' => 'Kịch bản hội thoại',
              'roleplay_turn' => 'Lượt hội thoại',
              _ =>
                report['kind'] == 'content'
                    ? 'Nội dung học liệu'
                    : 'Hỗ trợ chung',
            },
            cells: [
              Text(adminListDate(report['created_at'])),
              AdminStatusChip(status: report['status']),
            ],
            onTap: () async {
              await openOnlinePage(
                context,
                'Xử lý báo lỗi',
                _Report(api: api, reportId: report['id'] as String),
              );
              reload();
            },
          ),
      ],
    ),
  );
}

Future<Json?> _showHistory(
  BuildContext context, {
  required LearnerApi api,
  required String kind,
  required String id,
  required Json data,
  required bool canReuse,
}) => showDialog<Json>(
  context: context,
  builder: (_) => _RevisionHistory(
    api: api,
    kind: kind,
    id: id,
    latestId: (data['latest'] as Json)['id'] as String,
    liveId: data['published_revision_id'] as String?,
    canReuse: canReuse,
  ),
);

class _RevisionHistory extends StatefulWidget {
  const _RevisionHistory({
    required this.api,
    required this.kind,
    required this.id,
    required this.latestId,
    required this.liveId,
    required this.canReuse,
  });
  final LearnerApi api;
  final String kind;
  final String id;
  final String latestId;
  final String? liveId;
  final bool canReuse;

  @override
  State<_RevisionHistory> createState() => _RevisionHistoryState();
}

class _RevisionHistoryState extends State<_RevisionHistory> {
  final before = <int?>[null];
  String? current;
  String get path => '/v1/admin/catalog/${widget.kind}/${widget.id}/revisions';

  @override
  Widget build(BuildContext context) {
    final selected = current;
    return AlertDialog(
      title: Text(
        selected == null ? 'Lịch sử phiên bản' : 'Nội dung phiên bản',
      ),
      scrollable: true,
      content: SizedBox(
        width: 570,
        child: selected == null
            ? OnlineResource(
                key: ValueKey(before.last),
                () => widget.api.get(
                  path,
                  query: {
                    if (before.last case final int version)
                      'before': version.toString(),
                  },
                ),
                (data, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (jsonRows(data).isEmpty)
                      const Text('Không có phiên bản trong trang này.'),
                    for (final row in jsonRows(data))
                      ListTile(
                        title: Text('Phiên bản ${row['revision']}'),
                        subtitle: Text(
                          [
                            if (row['id'] == widget.liveId) 'Đang công bố',
                            if (row['id'] == widget.latestId) 'Mới nhất',
                            adminStatus(row['status']),
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () =>
                            setState(() => current = row['id'] as String),
                      ),
                    if (before.length > 1 || data['next_before'] != null)
                      Wrap(
                        spacing: 12,
                        children: [
                          OutlinedButton(
                            onPressed: before.length > 1
                                ? () => setState(before.removeLast)
                                : null,
                            child: const Text('Trang trước'),
                          ),
                          OutlinedButton(
                            onPressed: data['next_before'] == null
                                ? null
                                : () => setState(
                                    () =>
                                        before.add(data['next_before'] as int),
                                  ),
                            child: const Text('Trang sau'),
                          ),
                        ],
                      ),
                  ],
                ),
              )
            : OnlineResource(
                key: ValueKey(selected),
                () => widget.api.get('$path/$selected'),
                (data, _) {
                  final content = data['content'] as Json;
                  final version = data['revision'] as Json;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Phiên bản ${version['revision']} · ${adminStatus(version['status'])}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 14),
                      _HistoryContent(
                        api: widget.api,
                        kind: widget.kind,
                        content: content,
                      ),
                      if (widget.canReuse) ...[
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, content),
                          child: const Text(
                            'Dùng nội dung này làm bản nháp mới',
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
      ),
      actions: [
        if (selected != null)
          TextButton(
            onPressed: () => setState(() => current = null),
            child: const Text('Quay lại lịch sử'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
      ],
    );
  }
}

class _HistoryContent extends StatelessWidget {
  const _HistoryContent({
    required this.api,
    required this.kind,
    required this.content,
  });
  final LearnerApi api;
  final String kind;
  final Json content;

  @override
  Widget build(BuildContext context) {
    final keys = switch (kind) {
      'vocabulary' => [
        ('pinyin_display', 'Pinyin'),
        ('vietnamese', 'Nghĩa Việt'),
        ('hsk_level', 'Cấp HSK'),
        ('part_of_speech', 'Từ loại'),
        ('source_name', 'Nguồn'),
        ('source_version', 'Phiên bản nguồn'),
        ('source_external_id', 'Mã tại nguồn'),
        ('license', 'Quyền sử dụng'),
      ],
      'scenarios' => [
        ('learner_role', 'Vai người học'),
        ('ai_role', 'Vai trợ giảng'),
        ('goal', 'Mục tiêu'),
        ('hsk_level', 'Cấp HSK'),
        ('system_prompt', 'Hướng dẫn nhập vai'),
        ('source', 'Nguồn'),
        ('license', 'Quyền sử dụng'),
      ],
      _ => [('source', 'Nguồn đề'), ('license', 'Quyền sử dụng')],
    };
    final opening = content['opening'] as Json?;
    final examples = content['examples'] == null
        ? const <Json>[]
        : jsonRows(content, 'examples');
    final questions = content['questions'] == null
        ? const <Json>[]
        : jsonRows(content, 'questions');
    final refs = content['reference_turns'] as Json?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (key, label) in keys)
          if (content[key] case final Object value)
            _HistoryValue(label: label, value: value.toString()),
        if (content['duration_seconds'] case final int seconds)
          _HistoryValue(label: 'Thời lượng', value: '${seconds ~/ 60} phút'),
        if (content['illustration'] case final Json image) ...[
          LearningIllustration(api: api, image: image, admin: true),
          if (image['source'] case final String source)
            _HistoryValue(label: 'Nguồn ảnh', value: source),
          const SizedBox(height: 12),
        ],
        if (opening != null)
          _HistoryValue(label: 'Câu mở đầu', value: _readSentence(opening)),
        for (final (index, example) in examples.indexed)
          _HistoryValue(
            label: 'Ví dụ ${index + 1}',
            value: _readSentence(example),
          ),
        if (content['vocabulary_entry_ids'] case final List items) ...[
          Text(
            'Từ vựng trong hội thoại',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          if (items.isEmpty) const Text('Chưa chọn từ nào'),
          for (final id in items.cast<String>())
            AdminWordName(key: ValueKey(id), api: api, entryId: id),
          const SizedBox(height: 9),
        ],
        if (refs != null)
          for (final entry in refs.entries)
            _HistoryValue(
              label: 'Gợi ý lượt ${entry.key}',
              value: [
                (entry.value as Json)['prompt_vi'],
                ...((entry.value as Json)['accepted'] as List),
              ].join(String.fromCharCode(10)),
            ),
        for (final question in questions)
          ExpansionTile(
            title: Text(
              'Câu ${question['position']}. ${question['prompt'] as String}',
            ),
            children: [
              for (final (index, option)
                  in (question['options'] as List).indexed)
                ListTile(
                  title: Text('${'ABCD'[index]}. ${option as String}'),
                  trailing: index == question['correct_index']
                      ? const Icon(
                          Icons.check_rounded,
                          semanticLabel: 'Đáp án đúng',
                        )
                      : null,
                ),
              _HistoryValue(
                label: 'Giải thích',
                value: question['explanation'] as String,
              ),
              if (question['illustration'] case final Json image) ...[
                LearningIllustration(api: api, image: image, admin: true),
                if (image['source'] case final String source)
                  _HistoryValue(label: 'Nguồn ảnh', value: source),
                const SizedBox(height: 12),
              ],
              if (question['audio_media_id'] case final String audio)
                AdminAudioPreview(api: api, mediaId: audio),
            ],
          ),
      ],
    );
  }

  static String _readSentence(Json item) => [
    item['hanzi'],
    item['pinyin'],
    item['vietnamese'],
  ].whereType<String>().join(String.fromCharCode(10));
}

class _HistoryValue extends StatelessWidget {
  const _HistoryValue({required this.label, required this.value});
  final String label;
  final String value;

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

bool _sameQuestion(Json candidate, Json original) {
  if (!mapEquals(
        candidate['illustration'] as Json?,
        original['illustration'] as Json?,
      ) ||
      (candidate['illustration_required'] == true) !=
          (original['illustration_required'] == true)) {
    return false;
  }
  const fields = [
    'position',
    'kind',
    'prompt',
    'audio_media_id',
    'correct_index',
    'explanation',
  ];
  return fields.every((field) => candidate[field] == original[field]) &&
      listEquals(candidate['options'] as List?, original['options'] as List?);
}

class _AdminQuestionPage extends StatelessWidget {
  const _AdminQuestionPage({required this.api, required this.questionId});
  final LearnerApi api;
  final String questionId;

  @override
  Widget build(
    BuildContext context,
  ) => OnlineResource(() => api.get('/v1/admin/questions/$questionId'), (
    detail,
    _,
  ) {
    final question = detail['content'] as Json;
    final testPath = '/v1/admin/tests/${detail['test_id'] as String}';
    final audio = question['audio_media_id'] as String?;
    final answers = question['options'] as List;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Câu ${question['position']}${question['kind'] == 'listening' ? ' · Nghe' : ' · Đọc'}',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Text(
          question['prompt'] as String,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (question['kind'] == 'listening' && audio != null) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AdminAudioPreview(api: api, mediaId: audio),
          ),
        ],
        const SizedBox(height: 12),
        for (final (index, answer) in answers.indexed)
          ListTile(
            leading: Text('ABCD'[index]),
            title: Text(answer as String),
            trailing: index == question['correct_index']
                ? const Icon(Icons.check_rounded, semanticLabel: 'Đáp án đúng')
                : null,
          ),
        Text(question['explanation'] as String),
        const Divider(height: 28),
        OnlineLink(
          'Mở câu tương ứng trong bản mới nhất',
          OnlineResource(() => api.get(testPath), (data, _) {
            final matches = jsonRows(
              data['content'] as Json,
              'questions',
            ).where((candidate) => _sameQuestion(candidate, question)).toList();
            if (matches.length == 1 && data['archived'] != true) {
              return _RevisionForm(
                api: api,
                path: testPath,
                kind: 'tests',
                data: data,
                focusQuestion: matches.single,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  data['archived'] == true
                      ? 'Đề đang lưu trữ. Khôi phục đề trước khi biên tập.'
                      : 'Câu đã thay đổi hoặc không còn ở vị trí cũ. Hãy đối chiếu và chọn câu trong bản mới nhất.',
                ),
                const SizedBox(height: 12),
                Text(
                  'Câu gốc · ${question['position']}. ${question['prompt'] as String}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final (index, answer) in answers.indexed)
                  Text('${'ABCD'[index]}. ${answer as String}'),
                if (question['kind'] == 'listening' && audio != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AdminAudioPreview(api: api, mediaId: audio),
                  ),
                const Divider(height: 28),
                _RevisionForm(
                  api: api,
                  path: testPath,
                  kind: 'tests',
                  data: data,
                ),
              ],
            );
          }),
        ),
      ],
    );
  });
}

class _Report extends StatelessWidget {
  const _Report({required this.api, required this.reportId});
  final LearnerApi api;
  final String reportId;
  @override
  Widget build(BuildContext context) => OnlineResource(
    () => api.get('/v1/admin/reports/$reportId'),
    (data, reload) => _Resolution(api: api, data: data, reload: reload),
  );
}

class _Resolution extends StatefulWidget {
  const _Resolution({
    required this.api,
    required this.data,
    required this.reload,
  });
  final LearnerApi api;
  final Json data;
  final VoidCallback reload;
  @override
  State<_Resolution> createState() => _ResolutionState();
}

class _ResolutionState extends State<_Resolution> {
  final note = TextEditingController();
  String? target;
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.data;
    final reported = report['context'] as Json?;
    final questionId = reported?['target_kind'] == 'question'
        ? (reported?['target_id'] as String?)
        : null;
    final targets = switch (report['status']) {
      'new' => [('reviewing', 'Bắt đầu xem xét')],
      'reviewing' => [
        ('resolved', 'Đã xử lý'),
        ('no_change', 'Đóng, giữ nội dung'),
      ],
      _ => <(String, String)>[],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(report['message'] as String),
        Text(adminStatus(report['status'])),
        if (report['resolution_note'] case final String value) Text(value),
        if (questionId != null)
          OnlineLink(
            'Mở đúng câu hỏi được báo',
            _AdminQuestionPage(api: widget.api, questionId: questionId),
          )
        else if (report['admin_target'] case final Json target)
          OnlineLink(
            'Mở học liệu được báo',
            OnlineResource(
              () =>
                  widget.api.get('/v1/admin/${target['kind']}/${target['id']}'),
              (data, _) => _RevisionForm(
                api: widget.api,
                path: '/v1/admin/${target['kind']}/${target['id']}',
                kind: target['kind'] as String,
                data: data,
              ),
            ),
          ),
        if (targets.isNotEmpty) ...[
          TextField(
            controller: note,
            maxLength: 4000,
            decoration: const InputDecoration(labelText: 'Ghi chú xử lý'),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final (value, label) in targets)
                ChoiceChip(
                  label: Text(label),
                  selected: target == value,
                  onSelected: (_) => setState(() => target = value),
                ),
            ],
          ),
          OnlineAction(
            label: 'Lưu xử lý',
            intent: '${report['state_token']}:$target:${note.text}',
            enabled: target != null && note.text.trim().isNotEmpty,
            submit: (key) async {
              await widget.api.write('/v1/admin/reports/${report['id']}', key, {
                'expected_state_token': report['state_token'],
                'status': target,
                'resolution_note': note.text.trim(),
              }, method: 'PATCH');
              widget.reload();
            },
          ),
        ],
      ],
    );
  }
}
