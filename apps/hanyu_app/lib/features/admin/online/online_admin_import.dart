part of 'online_admin.dart';

class OnlineAdminImport extends StatefulWidget {
  const OnlineAdminImport({required this.api, this.openDrafts, super.key});
  final LearnerApi api;
  final VoidCallback? openDrafts;
  @override
  State<OnlineAdminImport> createState() => _ImportState();
}

class _ImportState extends State<OnlineAdminImport> {
  static const _pageSize = 10;
  static const _ownSource = ('Hanyu AI biên soạn', 'Nội dung tự biên soạn');

  final source = TextEditingController();
  final license = TextEditingController();
  bool ownContent = true;
  bool onlyProblems = false;
  bool picking = false;
  bool working = false;

  /// Changes with every edit, so a late answer never lands on newer rows.
  int selection = 0;
  int page = 0;
  String? filename, problem;
  WordSheet? sheet;
  List<WordRow> words = [];
  PreparedWords prepared = (records: [], problems: {});
  Map<WordRow, String> serverProblems = {};
  String? mediaId;
  Json? batch;

  @override
  void dispose() {
    source.dispose();
    license.dispose();
    super.dispose();
  }

  bool get needsSource => words.any(
    (word) => word['source_name'].isEmpty || word['license'].isEmpty,
  );

  String? issue(WordRow word) =>
      prepared.problems[word] ?? serverProblems[word];

  /// Forgets what the server checked: the rows are different now.
  void _changed() {
    selection++;
    mediaId = null;
    batch = null;
    problem = null;
    serverProblems = {};
    _prepare();
  }

  void _prepare() => prepared = prepareWords(
    words,
    source: ownContent ? _ownSource.$1 : source.text,
    license: ownContent ? _ownSource.$2 : license.text,
  );

  void _useSheet(WordSheet value) {
    sheet = value;
    words = value.missing.isEmpty ? value.words : [];
    page = 0;
    _changed();
    onlyProblems = prepared.problems.isNotEmpty;
  }

  Future<void> _template() async {
    FileHandoff? saved;
    try {
      saved = await handoffFile(
        buildWordTemplate(),
        'hanyu-mau-tu-vung.xlsx',
        adminSheetMime,
      );
    } catch (_) {
      saved = FileHandoff.unavailable;
    }
    if (mounted && saved == FileHandoff.unavailable) {
      setState(() => problem = 'Chưa tải được file mẫu. Thử lại.');
    }
  }

  Future<void> _pick() async {
    setState(() => picking = true);
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Excel / CSV',
            extensions: ['xlsx', 'csv'],
            mimeTypes: [adminSheetMime, 'text/csv'],
          ),
        ],
      );
      if (file == null) return;
      if (await file.length() > adminSheetMaxBytes) {
        throw const AdminSheetException('Tệp lớn hơn 5 MB.');
      }
      final parsed = parseWordSheet(await file.readAsBytes(), file.name);
      if (!mounted) return;
      setState(() {
        filename = file.name;
        _useSheet(parsed);
      });
    } catch (error) {
      if (!mounted) return;
      setState(
        () => problem = error is AdminSheetException
            ? error.message
            : 'Chưa mở được tệp. Thử lại.',
      );
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> _history() async {
    Future<Json>? history;
    final id = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Đợt nhập gần đây'),
        content: SizedBox(
          width: 480,
          child: StatefulBuilder(
            builder: (context, refresh) => OnlineData(
              future: history ??= widget.api.get('/v1/admin/imports'),
              retry: () {
                final updated = widget.api.get('/v1/admin/imports');
                refresh(() {
                  history = updated;
                });
              },
              content: (page) {
                final rows = jsonRows(page);
                if (rows.isEmpty) {
                  return const Text('Chưa có đợt nhập nào.');
                }
                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final total = row['total_rows'] as int;
                    return ListTile(
                      title: Text(_batchStatus(row)),
                      subtitle: Text(
                        [
                          total == 0 ? 'Chưa kiểm tra' : '$total từ',
                          if (row['invalid_rows'] case final int count
                              when count > 0)
                            '$count dòng lỗi',
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(dialog, row['id'] as String),
                    );
                  },
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
    if (!mounted || id == null) return;
    final ticket = ++selection;
    try {
      final data = await widget.api.get('/v1/admin/imports/$id/source');
      if (mounted && ticket == selection) setState(() => _resume(data));
    } catch (e) {
      if (mounted && ticket == selection) {
        setState(() => problem = onlineError(e));
      }
    }
  }

  static String _batchStatus(Json current) => switch (current['status']) {
    'uploaded' || 'mapped' => 'Đang làm dở',
    'validated' => 'Đã kiểm tra, chờ lưu bản nháp',
    'invalid' => 'Có dòng cần sửa',
    'completed' => 'Đã lưu bản nháp',
    _ => 'Chưa rõ trạng thái',
  };

  void _resume(Json data) {
    final saved = data['batch'] as Json;
    filename = 'Đợt nhập trước';
    _useSheet(
      wordSheet(List<String>.from(data['columns'] as List), [
        for (final (index, row) in (data['rows'] as List).indexed)
          (line: index + 2, cells: List<String>.from(row as List)),
      ], Map<String, String>.from(data['mapping'] as Json)),
    );
    batch = saved;
    _markRows(data, byLine: true);
    onlyProblems = words.any((word) => issue(word) != null);
  }

  /// The server counts lines in the file it was sent, which has no gaps; rows
  /// of a resumed file already carry those numbers.
  void _markRows(Json data, {bool byLine = false}) {
    final messages = {
      for (final item in jsonRows(data, 'errors'))
        item['line_number'] as int: (item['messages'] as List).join(' · '),
    };
    final lines = {for (final word in words) word.line: word};
    serverProblems = {
      for (final entry in messages.entries)
        if (byLine ? lines[entry.key] : words.elementAtOrNull(entry.key - 2)
            case final WordRow word)
          word: entry.value,
    };
  }

  Future<void> _check(String key) async {
    final ticket = selection;
    bool current() => mounted && ticket == selection;
    // Every step keeps its own key, so trying again resumes where it stopped.
    String step(String name) => const Uuid().v5(key, name);
    final upload = wordUpload(prepared.records);
    if (mediaId == null) {
      final media = await widget.api.upload(
        '/v1/admin/media',
        step('upload'),
        field: 'file',
        bytes: upload.bytes,
        mime: 'text/csv',
        filename: 'tu-vung.csv',
        fields: {'kind': 'import_file'},
      );
      if (!current()) return;
      mediaId = media['media_id'] as String;
      // A resumed file is checked again as a new one.
      batch = null;
    }
    if (batch == null) {
      final created = await widget.api.write(
        '/v1/admin/imports',
        step('create'),
        {'file_media_id': mediaId},
      );
      if (!current()) return;
      batch = created;
    }
    final path = '/v1/admin/imports/${batch!['id']}';
    if (batch!['status'] == 'uploaded') {
      final mapped = await widget.api.write('$path/mapping', step('mapping'), {
        'expected_mapping_version': batch!['mapping_version'],
        'columns': upload.mapping,
      }, method: 'PATCH');
      if (!current()) return;
      batch = mapped;
    }
    final report = await widget.api.change(
      'POST',
      '$path/validate',
      step('validate'),
    );
    if (!current()) return;
    if (report['status'] == 'invalid') {
      final details = await widget.api.get('$path/source');
      if (!current()) return;
      _markRows(details);
    }
    setState(() {
      batch = report;
      page = 0;
      onlyProblems = serverProblems.isNotEmpty;
    });
  }

  Future<void> _confirm(String key) async {
    final ticket = selection;
    final current = batch!;
    if (!await confirmOnline(
      context,
      'Lưu ${words.length} từ thành bản nháp?',
      'Người học chưa thấy các từ này cho đến khi bạn duyệt và công bố. '
          'Từ đã có trong kho sẽ được thêm một bản nháp mới theo file, '
          'ảnh cũ cần gắn lại.',
    )) {
      return;
    }
    if (!mounted || ticket != selection) return;
    final completed = await widget.api.write(
      '/v1/admin/imports/${current['id']}/confirm',
      key,
      {
        'expected_mapping_version': current['mapping_version'],
        'validated_hash': current['validated_hash'],
      },
    );
    if (mounted && ticket == selection) setState(() => batch = completed);
  }

  Future<void> _edit(WordRow word) async {
    final keys = [for (final field in wordFields) field.key, 'reading_key'];
    final controls = {
      for (final key in keys) key: TextEditingController(text: word[key]),
    };
    final route = DialogRoute<WordRow?>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Sửa dòng ${word.line}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (issue(word) case final String message)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(dialog).colorScheme.error,
                      ),
                    ),
                  ),
                for (final key in keys)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 12),
                    child: TextField(
                      controller: controls[key],
                      decoration: key == 'reading_key'
                          ? const InputDecoration(
                              labelText: 'Cách đọc dạng số',
                              helperText: 'Để trống, app tự tạo từ Pinyin.',
                            )
                          : InputDecoration(labelText: wordFieldTitle(key)),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            // An empty row stands for "take it out".
            onPressed: () =>
                Navigator.pop(dialog, WordRow(word.line, const {})),
            child: const Text('Bỏ dòng này'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              final edited = {
                ...word.values,
                for (final key in keys) key: controls[key]!.text.trim(),
              };
              final reading = edited['reading_key'] != word['reading_key'];
              if (!reading &&
                  (edited['pinyin_display'] != word['pinyin_display'] ||
                      edited['hanzi'] != word['hanzi'])) {
                edited['reading_key'] = '';
              }
              Navigator.pop(dialog, WordRow(word.line, edited));
            },
            child: const Text('Lưu dòng'),
          ),
        ],
      ),
    );
    try {
      final result = await Navigator.of(context).push(route);
      if (result == null || !mounted) return;
      setState(() {
        // Problems found on other rows still stand until the next check.
        final others = {...serverProblems}..remove(word);
        words = [
          for (final row in words)
            if (!identical(row, word))
              row
            else if (result.values.isNotEmpty)
              result,
        ];
        _changed();
        serverProblems = others;
        if (!words.any((row) => issue(row) != null)) onlyProblems = false;
      });
    } finally {
      await route.completed;
      for (final control in controls.values) {
        control.dispose();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final completed = batch?['status'] == 'completed';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Mỗi dòng trong file là một từ. Chỉ cần Hán tự, Pinyin và nghĩa; '
                'các cột khác có thể để trống.',
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _template,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Tải file mẫu'),
                  ),
                  FilledButton.icon(
                    onPressed: picking || working ? null : _pick,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(
                      filename == null ? 'Chọn file Excel' : 'Chọn file khác',
                    ),
                  ),
                  TextButton.icon(
                    onPressed: working ? null : _history,
                    icon: const Icon(Icons.history),
                    label: const Text('Tiếp tục đợt nhập'),
                  ),
                ],
              ),
              if (problem case final String message) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(message, style: TextStyle(color: colors.error)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (completed)
          _done(theme)
        else if (sheet case final WordSheet table)
          AdminSurface(
            padding: const EdgeInsets.all(20),
            child: IgnorePointer(
              ignoring: working,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: table.missing.isNotEmpty
                    ? _chooseColumns(theme, table)
                    : _review(theme, table),
              ),
            ),
          ),
      ],
    );
  }

  Widget _done(ThemeData theme) {
    final added = batch!['inserted_rows'] as int;
    final updated = batch!['updated_rows'] as int;
    return AdminSurface(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              added + updated == 0
                  ? 'Không có gì mới. Các từ trong file đã có sẵn trong kho.'
                  : 'Đã lưu bản nháp: $added từ mới, $updated từ cập nhật.',
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 4),
          const Text('Việc tiếp theo là xem lại, gửi duyệt rồi công bố.'),
          if (widget.openDrafts case final open?) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: open,
              child: const Text('Xem từ vựng bản nháp'),
            ),
          ],
        ],
      ),
    );
  }

  /// Only for files with their own headers; the template never gets here.
  List<Widget> _chooseColumns(ThemeData theme, WordSheet table) => [
    Text(filename!, style: theme.textTheme.titleMedium),
    const SizedBox(height: 4),
    const Text('Chưa nhận ra vài cột. Chọn cột tương ứng trong file của bạn.'),
    const SizedBox(height: 16),
    for (final key in table.missing)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<int>(
          key: ValueKey('$selection:$key'),
          isExpanded: true,
          decoration: InputDecoration(labelText: 'Cột ${wordFieldTitle(key)}'),
          items: [
            for (final index in table.unused)
              DropdownMenuItem(value: index, child: Text(table.header[index])),
          ],
          onChanged: (index) => setState(() {
            if (index != null) _useSheet(table.assign(key, index));
          }),
        ),
      ),
  ];

  List<Widget> _review(ThemeData theme, WordSheet table) {
    final colors = theme.colorScheme;
    final broken = [
      for (final word in words)
        if (issue(word) != null) word,
    ];
    final shown = onlyProblems ? broken : words;
    final pages = (shown.length + _pageSize - 1) ~/ _pageSize;
    final current = pages == 0 ? 0 : page.clamp(0, pages - 1);
    final ready = batch?['status'] == 'validated' && broken.isEmpty;
    final sourceReady =
        !needsSource ||
        ownContent ||
        source.text.trim().isNotEmpty && license.text.trim().isNotEmpty;
    return [
      Text(filename!, style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      Semantics(
        liveRegion: true,
        child: Text(
          broken.isEmpty
              ? ready
                    ? '${words.length} từ đã kiểm tra, không có lỗi.'
                    : '${words.length} từ.'
              : '${words.length} từ, ${broken.length} dòng cần sửa.',
          style: broken.isEmpty ? null : TextStyle(color: colors.error),
        ),
      ),
      if (table.unused.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(
          'Không dùng cột: ${table.unused.map((index) => table.header[index]).join(', ')}.',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
      ],
      if (needsSource) ...[
        const SizedBox(height: 20),
        Text('Nội dung này từ đâu?', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (own, label) in const [
              (true, 'Tự biên soạn'),
              (false, 'Lấy từ nguồn khác'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: ownContent == own,
                onSelected: (_) => setState(() {
                  ownContent = own;
                  _changed();
                }),
              ),
          ],
        ),
        if (!ownContent) ...[
          const SizedBox(height: 16),
          AdminFieldPairs(
            children: [
              for (final (control, label, hint) in [
                (source, 'Tên nguồn', 'Ví dụ: Giáo trình HSK 2'),
                (license, 'Quyền sử dụng', 'Ví dụ: Đã được tác giả cho phép'),
              ])
                TextField(
                  controller: control,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: label,
                    helperText: hint,
                    counterText: '',
                  ),
                  onChanged: (_) => setState(_changed),
                ),
            ],
          ),
        ],
      ],
      const Divider(height: 40),
      if (broken.isNotEmpty && broken.length < words.length) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilterChip(
            label: Text('Chỉ xem dòng cần sửa (${broken.length})'),
            selected: onlyProblems,
            onSelected: (value) => setState(() {
              onlyProblems = value;
              page = 0;
            }),
          ),
        ),
        const SizedBox(height: 8),
      ],
      for (final word in shown.skip(current * _pageSize).take(_pageSize))
        _wordRow(theme, word),
      if (pages > 1) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton(
              onPressed: current == 0
                  ? null
                  : () => setState(() => page = current - 1),
              child: const Text('Trước'),
            ),
            Text('Trang ${current + 1} / $pages'),
            OutlinedButton(
              onPressed: current + 1 >= pages
                  ? null
                  : () => setState(() => page = current + 1),
              child: const Text('Sau'),
            ),
          ],
        ),
      ],
      const SizedBox(height: 20),
      if (words.isEmpty)
        const Text('Không còn từ nào. Chọn lại file.')
      else if (ready)
        OnlineAction(
          key: const ValueKey('confirm'),
          label: 'Lưu ${words.length} từ thành bản nháp',
          intent: 'confirm:${batch!['validated_hash']}',
          submit: _confirm,
        )
      else ...[
        if (prepared.problems.isNotEmpty) ...[
          const Text('Sửa các dòng được đánh dấu rồi mới kiểm tra được.'),
          const SizedBox(height: 8),
        ],
        if (!sourceReady) ...[
          const Text('Điền tên nguồn và quyền sử dụng để tiếp tục.'),
          const SizedBox(height: 8),
        ],
        AsyncCommitButton(
          key: const ValueKey('check'),
          label: 'Kiểm tra ${words.length} từ',
          busyLabel: 'Đang kiểm tra…',
          intentKey: 'check:$selection',
          describeError: onlineError,
          enabled: sourceReady && prepared.problems.isEmpty,
          onBusyChanged: (busy) => setState(() => working = busy),
          onCommit: _check,
        ),
      ],
    ];
  }

  Widget _wordRow(ThemeData theme, WordRow word) {
    final colors = theme.colorScheme;
    final message = issue(word);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              'Dòng ${word.line}',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    word['hanzi'],
                    accentPinyin(word['pinyin_display']),
                  ].where((text) => text.isNotEmpty).join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                if (word['vietnamese'].isNotEmpty)
                  Text(
                    word['vietnamese'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (message != null)
                  Text(message, style: TextStyle(color: colors.error)),
              ],
            ),
          ),
          TextButton(onPressed: () => _edit(word), child: const Text('Sửa')),
        ],
      ),
    );
  }
}
