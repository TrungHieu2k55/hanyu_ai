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

import 'admin_delete.dart';
import 'admin_illustration_field.dart';
import 'admin_list.dart';
import 'admin_review.dart';
import 'admin_sheet.dart';
import 'admin_word_links.dart';
import 'example_suggestions.dart';
import 'exam_sheet_import.dart';
import 'hsk_manager.dart';
import 'learning_report.dart';
import 'online_admin_content_fields.dart';
import 'online_admin_exam_fields.dart';
import 'online_admin_path_lessons.dart';
import 'online_admin_study_lessons.dart';
import 'pinyin_key.dart';
import 'word_sheet.dart';
import '../../../core/files/local_file_transfer_platform.dart' show handoffFile;
import '../../../core/files/local_file_handoff.dart';

part 'online_admin_batch.dart';
part 'online_admin_catalog.dart';
part 'online_admin_history.dart';
part 'online_admin_import.dart';
part 'online_admin_overview.dart';
part 'online_admin_reports.dart';
part 'online_admin_revision_form.dart';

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
          actions: [
            if (kind == 'tests')
              FilledButton.tonalIcon(
                icon: const Icon(Icons.school_outlined),
                label: const Text('Quản lý HSK 3.0'),
                onPressed: () => select('hsk3'),
              ),
            ...actions,
          ],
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
      _AdminSection(
        'study-lessons',
        'Biên tập',
        'Ngữ pháp, nghe, đọc',
        'Thêm bài luyện theo kỹ năng: ngữ pháp, đọc hiểu, nghe hiểu, '
            'chính tả, luyện nói và ghép câu.',
        Icons.school_outlined,
        OnlineAdminStudyLessons(api: api),
      ),
      catalog(
        'vocabulary',
        'entry_id',
        'Từ vựng',
        'Thêm mục từ, chỉnh nghĩa và duyệt phiên bản.',
        Icons.translate_rounded,
      ),
      _AdminSection(
        'hsk3',
        'Biên tập',
        'Đề thi HSK 3.0',
        'Nhập đề theo cấp, xem trước, lưu nháp và công bố cho học viên.',
        Icons.school_outlined,
        HskManager(api: api),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.school_outlined),
                label: const Text('Nhập đề HSK 3.0 · Cấp 1–6'),
                onPressed: () => select('hsk3'),
              ),
              const Divider(height: 32),
              const Text('Đề nghe và đọc cũ · 20 câu'),
              ExamSheetPanel(
                useLabel: (count) => 'Tạo đề từ $count câu này',
                onReady: (questions, title) => _createExam(questions, title),
              ),
            ],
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
                      constraints: BoxConstraints(
                        // Figures and charts can use a wide monitor. Forms
                        // and lists are easier to read when narrower.
                        maxWidth: current.id == 'learning-report' ? 1800 : 1360,
                      ),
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
