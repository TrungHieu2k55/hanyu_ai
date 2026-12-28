part of 'online_admin.dart';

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

  Widget? _nextStep(Json row, VoidCallback reload) {
    final latest = row['latest'] as Json;
    if (row['archived'] == true || !AdminNextStep.has(latest['status'])) {
      return null;
    }
    final revision = latest['id'] as String;
    return AdminNextStep(
      key: ValueKey((revision, latest['status'])),
      status: latest['status'],
      title: _itemTitle(row),
      load: () => api.get(
        '/v1/admin/catalog/$kind/${row[idField]}/revisions/$revision',
      ),
      preview: (data) => _HistoryContent(
        api: api,
        kind: kind,
        content: data['content'] as Json,
      ),
      move: (from, to, key) => api.write(
        '/v1/admin/content/$kind/revisions/$revision/transitions',
        key,
        {'expected_status': from, 'target_status': to},
      ),
      onMoved: reload,
    );
  }

  @override
  Widget build(BuildContext context) => _AdminPages(
    load: (query) => api.get(path, query: query),
    filterStatus: true,
    filterHsk: true,
    initialStatus: initialStatus,
    heading: (reload, filters) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading([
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
        const SizedBox(height: 12),
        const AdminReviewGuide(),
      ],
    ),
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
                final desktop = constraints.maxWidth >= 820;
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
                          next: _nextStep(row, reload),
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
                                      : 'Đã thu hồi bản đang công bố.',
                                ),
                              ),
                            );
                          },
                          onDelete: () async {
                            final gone = await showAdminDelete(
                              context,
                              api: api,
                              kind: kind,
                              id: row[idField] as String,
                              title: _itemTitle(row),
                              alreadyHidden: row['archived'] == true,
                            );
                            if (gone && context.mounted) reload();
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
const _catalogActionWidth = 288.0;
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
    required this.onDelete,
    this.next,
  });

  /// Sends the row for review or approves it.
  final Widget? next;
  final Json row;
  final String collection;
  final bool desktop;
  final VoidCallback onOpen;
  final VoidCallback onHistory;
  final VoidCallback onManage;
  final VoidCallback onDelete;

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
      onDelete: onDelete,
      next: next,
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
    required this.onDelete,
    this.next,
  });

  final Widget? next;
  final Json row;
  final VoidCallback onOpen, onHistory, onManage, onDelete;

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
        ?next,
        TextButton(onPressed: onOpen, child: Text(archived ? 'Xem' : 'Sửa')),
        PopupMenuButton<_CatalogAction>(
          tooltip: 'Quản lý $title',
          position: PopupMenuPosition.under,
          icon: const Icon(Icons.more_vert_rounded, size: 20),
          onSelected: (action) => switch (action) {
            _CatalogAction.history => onHistory(),
            _CatalogAction.manage => onManage(),
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: _CatalogAction.history,
              child: Text('Lịch sử phiên bản'),
            ),
            if (archived || published)
              PopupMenuItem(
                value: _CatalogAction.manage,
                child: Text(
                  archived ? 'Khôi phục' : 'Thu hồi bản đang công bố',
                ),
              ),
          ],
        ),
        IconButton(
          tooltip: 'Xóa $title',
          icon: const Icon(Icons.delete_outline_rounded, size: 20),
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          onPressed: onDelete,
        ),
      ],
    );
  }
}

Future<Json> _restoreCatalogItem(
  LearnerApi api,
  String kind,
  String id,
  String key,
) => api.write('/v1/admin/catalog/$kind/$id/archive', key, {'archived': false});

Future<Json> _withdrawCatalogRevision(
  LearnerApi api,
  String kind,
  String revision,
  String key,
) => api.write('/v1/admin/content/$kind/revisions/$revision/transitions', key, {
  'expected_status': 'published',
  'target_status': 'withdrawn',
});

/// Restores a deleted item, or takes the published version back.
Future<bool> _showCatalogManagement(
  BuildContext context, {
  required LearnerApi api,
  required String kind,
  required String id,
  required Json row,
}) async {
  final archived = row['archived'] == true;
  final live = row['published_revision_id'] as String?;
  final label = archived ? 'Khôi phục' : 'Thu hồi';
  final item = _itemTitle(row);
  final version = row['published_revision'];
  final explanation = archived
      ? 'Mục này sẽ quay lại danh sách quản lý. Bạn có thể mở để sửa và gửi duyệt.'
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
                    if (archived) {
                      await _restoreCatalogItem(api, kind, id, key);
                    } else {
                      await _withdrawCatalogRevision(api, kind, live!, key);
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
