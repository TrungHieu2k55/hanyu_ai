part of 'online_admin.dart';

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

  /// Text fields keep what they first showed. A new number rebuilds them after
  /// the content was replaced from outside.
  int contentRound = 0;
  int examplesRound = 0;
  final exampleSuggestions = <Json>[];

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

  Future<void> _suggestExamples() async {
    List<Json> written() => jsonRows(
      jsonDecode(editor.text) as Json,
      'examples',
    ).where((row) => !isBlankExample(row)).toList();
    final chosen = await showDialog<List<Json>>(
      context: context,
      builder: (_) => ExampleSuggestionsDialog(
        api: widget.api,
        entryId: data['entry_id'] as String,
        word: data['hanzi'] as String,
        level: (jsonDecode(editor.text) as Json)['hsk_level'] as int? ?? 1,
        existing: written(),
        suggestions: exampleSuggestions,
      ),
    );
    if (!mounted || chosen == null || chosen.isEmpty) return;
    examplesRound++;
    _edit({
      ...jsonDecode(editor.text) as Json,
      'examples': [...written(), ...chosen],
    });
    setState(
      () => notice =
          'Đã thêm ${chosen.length} câu. Bấm “Lưu phiên bản mới” để giữ thành bản nháp.',
    );
  }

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
                      contentRound++;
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
                          contentRound,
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
                        key: ValueKey((create, latest?['id'], contentRound)),
                        kind: widget.kind,
                        examplesRound: examplesRound,
                        onSuggestExamples:
                            publishedId == null || data['entry_id'] is! String
                            ? null
                            : _suggestExamples,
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
        if (!create && archived) ...[
          const SizedBox(height: 12),
          OnlineAction(
            label: 'Khôi phục học liệu',
            secondary: true,
            intent: '$path:restore',
            submit: (key) async {
              if (!await confirmOnline(
                context,
                'Khôi phục học liệu?',
                'Mục này quay lại danh sách quản lý. Người học chỉ thấy lại sau khi bạn công bố.',
              )) {
                return;
              }
              if (!mounted) return;
              final result = await _restoreCatalogItem(
                widget.api,
                widget.kind,
                data[_idField] as String,
                key,
              );
              if (mounted) {
                setState(() {
                  data = {...data, 'archived': result['archived']};
                  notice = 'Đã khôi phục học liệu.';
                });
              }
            },
          ),
        ],
        if (!create && !archived && widget.standalone) ...[
          const SizedBox(height: 12),
          AdminDeleteButton(
            api: widget.api,
            kind: widget.kind,
            id: data[_idField] as String,
            title: _itemTitle(data),
            enabled: !savingRevision && editor.text == original,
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
