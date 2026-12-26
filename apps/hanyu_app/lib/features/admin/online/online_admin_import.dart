part of 'online_admin.dart';

const importFields = [
  'hanzi',
  'reading_key',
  'sense_id',
  'pinyin_display',
  'vietnamese',
  'hsk_level',
  'source_name',
  'source_external_id',
  'source_version',
  'license',
  'part_of_speech',
  'example_hanzi',
  'example_pinyin',
  'example_vietnamese',
  'topic',
  'radical',
  'structure',
  'image_media_id',
  'image_alt',
  'image_source',
];

class OnlineAdminImport extends StatefulWidget {
  const OnlineAdminImport({required this.api, super.key});
  final LearnerApi api;
  @override
  State<OnlineAdminImport> createState() => _ImportState();
}

class _ImportState extends State<OnlineAdminImport> {
  XFile? file;
  final issues = <int, String>{};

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
                  return const Text('Chưa có tệp còn hiệu lực.');
                }
                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final key = row['id'] as String;
                    return ListTile(
                      title: Text(
                        'Đợt ${key.substring(0, 8)} · ${row['total_rows']} dòng',
                      ),
                      subtitle: Text(
                        '${_status(row)} · ${row['invalid_rows']} dòng lỗi',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(dialog, key),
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
      if (ticket != selection || !mounted) return;
      _loadSource(data);
    } catch (e) {
      if (mounted && ticket == selection) {
        setState(() => problem = onlineError(e));
      }
    }
  }

  void _loadSource(Json data) {
    final info = data['batch'] as Json;
    final columns = List<String>.from(data['columns'] as List);
    final records = [
      for (final row in data['rows'] as List) List<String>.from(row as List),
    ];
    final saved = Map<String, String>.from(data['mapping'] as Json);
    final errors = {
      for (final item in jsonRows(data, 'errors'))
        (item['line_number'] as int) - 2: (item['messages'] as List).join(
          ' · ',
        ),
    };
    setState(() {
      resetUpload();
      batch = info;
      file = XFile.fromData(
        Uint8List(0),
        name: "tu-vung-${info['id']}.csv",
        mimeType: 'text/csv',
      );
      csvRows = records;
      suggestMapping(columns);
      if (saved.isNotEmpty) {
        savedMapping = saved;
        mapping
          ..clear()
          ..addEntries(saved.entries.where((e) => columns.contains(e.key)));
      }
      issues.addAll(errors);
      previewPage = (issues.keys.firstOrNull ?? 0) ~/ 10;
    });
  }

  String _status(Json current) => switch (current['status']) {
    'uploaded' => 'Ánh xạ cột',
    'mapped' => 'Sẵn sàng kiểm tra',
    'validated' => 'Sẵn sàng tạo bản nháp',
    'invalid' => 'Cần sửa các dòng lỗi',
    'completed' => 'Đã nhập học liệu nháp',
    _ => 'Chưa xác định trạng thái',
  };

  int selection = 0;
  String? mediaId;
  Json? batch;
  String? problem;
  final mapping = <String, String>{};

  Map<String, String>? savedMapping;
  bool get mappingMatches =>
      savedMapping != null &&
      savedMapping!.length == mapping.length &&
      savedMapping!.entries.every((entry) => mapping[entry.key] == entry.value);
  List<String> header = [];
  List<List<String>> csvRows = [];
  int previewPage = 0;
  bool get isExcel => file?.name.toLowerCase().endsWith('.xlsx') == true;

  void resetUpload() {
    selection++;
    issues.clear();
    mediaId = null;
    batch = null;
    savedMapping = null;
    problem = null;
  }

  void suggestMapping(List<String> columns) {
    header = columns;
    mapping
      ..clear()
      ..addEntries(
        columns
            .where(importFields.contains)
            .map((value) => MapEntry(value, value)),
      );
  }

  Future<void> copyTemplate({bool download = false}) async {
    final sample = [
      importFields,
      [
        '安排',
        'an1pai2',
        '',
        'ānpái',
        'sắp xếp',
        '4',
        'Hanyu AI demo',
        'demo-arrange',
        '1',
        'Nội dung tự biên soạn',
        'động từ',
        '我安排了会议。',
        'Wǒ ānpái le huìyì.',
        'Tôi đã sắp xếp cuộc họp.',
        'Công việc',
        '扌',
        'Trái – phải',
        '',
        '',
        '',
      ],
    ];
    if (download) {
      final csv = const ListToCsvConverter().convert(sample);
      try {
        final result = await handoffFile(
          Uint8List.fromList(utf8.encode('\uFEFF$csv')),
          'hanyu-tu-vung-hsk.csv',
          'text/csv',
        );
        if (result == FileHandoff.unavailable) throw const FormatException();
      } catch (_) {
        if (mounted) {
          setState(
            () => problem = 'Không tải được mẫu. Bạn có thể sao chép mẫu CSV.',
          );
        }
      }
      return;
    }
    await Clipboard.setData(
      ClipboardData(text: const ListToCsvConverter().convert(sample)),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Đã sao chép mẫu CSV. Dán vào Excel hoặc trình soạn thảo.',
          ),
        ),
      );
    }
  }

  Future<void> editRow(int index) async {
    final row = csvRows[index];
    if (row.length > header.length &&
        !await confirmOnline(
          context,
          'Dòng có cột thừa',
          'Lưu chỉnh sửa sẽ bỏ ${row.length - header.length} ô không có tiêu đề. Tiếp tục?',
        )) {
      return;
    }
    if (!mounted) return;
    final controls = [
      for (var i = 0; i < header.length; i++)
        TextEditingController(text: i < row.length ? row[i] : ''),
    ];
    final route = DialogRoute<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Sửa dòng ${index + 2}'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < header.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      controller: controls[i],
                      decoration: InputDecoration(labelText: header[i]),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              controls.map((c) => c.text).toList(),
            ),
            child: const Text('Lưu dòng'),
          ),
        ],
      ),
    );
    try {
      final result = await Navigator.of(context).push(route);
      if (result != null && mounted) {
        setState(() {
          csvRows[index] = result;
          final previousIssues = Map<int, String>.of(issues)..remove(index);
          resetUpload();
          issues.addAll(previousIssues);
        });
      }
    } finally {
      await route.completed;
      for (final control in controls) {
        control.dispose();
      }
    }
  }

  String get path => '/v1/admin/imports/${batch!['id']}';

  Future<void> pick() async {
    try {
      final selected = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'CSV / Excel',
            extensions: ['csv', 'xlsx'],
            mimeTypes: [
              'text/csv',
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ],
          ),
        ],
      );
      if (selected == null || !mounted) return;
      if (await selected.length() > 5 * 1024 * 1024) {
        throw const FormatException();
      }
      final excel = selected.name.toLowerCase().endsWith('.xlsx');
      final rows = excel
          ? <List<dynamic>>[]
          : const CsvToListConverter(
              eol: '\n',
              shouldParseNumbers: false,
              allowInvalid: false,
            ).convert(
              utf8
                  .decode(await selected.readAsBytes())
                  .replaceFirst('\uFEFF', '')
                  .replaceAll('\r\n', '\n')
                  .replaceAll('\r', '\n'),
            );
      final columns = excel
          ? <String>[]
          : rows.first.map((item) => item.toString().trim()).toList();
      if ((!excel && (rows.length < 2 || rows.length > 1001)) ||
          columns.length > 32 ||
          columns.any((value) => value.isEmpty || value.length > 1000) ||
          columns.toSet().length != columns.length) {
        throw const FormatException();
      }
      if (mounted) {
        setState(() {
          resetUpload();
          file = selected;
          csvRows = excel
              ? []
              : rows
                    .skip(1)
                    .map((row) => row.map((value) => value.toString()).toList())
                    .toList();
          previewPage = 0;
          suggestMapping(columns);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => problem = 'Chọn CSV UTF-8 hoặc Excel .xlsx dưới 5 MiB, có hàng tiêu đề duy nhất.',
        );
      }
    }
  }

  void show(Json data) {
    if (!mounted) return;
    setState(() {
      batch = data;
      issues.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final picked = file;
    final current = batch;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AdminSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nhập hàng loạt từ vựng',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'Dùng mẫu CSV hoặc Excel (một trang tính), tối đa 1.000 dòng. Thêm chủ đề, bộ thủ, cấu tạo và ví dụ. Để gắn ảnh, điền đủ mã ảnh đã tải, mô tả và nguồn vào 3 cột cuối.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _history,
                    icon: const Icon(Icons.history),
                    label: const Text('Tiếp tục đợt nhập'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => copyTemplate(download: true),
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Tải mẫu CSV'),
                  ),
                  FilledButton.icon(
                    onPressed: pick,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Chọn CSV / Excel'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => copyTemplate(),
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Sao chép mẫu CSV'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (problem != null) Text(problem!),
        if (current?['status'] == 'invalid' && issues.isEmpty)
          TextButton.icon(
            onPressed: () async {
              final version = selection;
              try {
                final source = await widget.api.get('$path/source');
                if (mounted && selection == version) _loadSource(source);
              } catch (e) {
                if (mounted && selection == version) {
                  setState(() => problem = onlineError(e));
                }
              }
            },
            icon: const Icon(Icons.error_outline),
            label: const Text('Xem và sửa các dòng lỗi'),
          ),
        if (picked != null) Text(picked.name),
        if (csvRows.isNotEmpty && current?['status'] != 'completed') ...[
          _AdminSurface(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Xem trước ${csvRows.length} dòng',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Text(
                  'Bấm Sửa để chỉnh dữ liệu trước khi xác nhận. Sửa dòng sẽ tạo đợt tải mới.',
                ),
                const SizedBox(height: 8),
                for (
                  var index = previewPage * 10;
                  index < csvRows.length && index < (previewPage + 1) * 10;
                  index++
                )
                  ListTile(
                    title: Text('Dòng ${index + 2}'),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          csvRows[index].take(4).join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (issues[index] case final String message)
                          Text(
                            message,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                    trailing: TextButton(
                      onPressed: () => editRow(index),
                      child: const Text('Sửa'),
                    ),
                  ),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Trang ${previewPage + 1} / ${(csvRows.length + 9) ~/ 10}',
                    ),
                    OutlinedButton(
                      onPressed: previewPage == 0
                          ? null
                          : () => setState(() => previewPage--),
                      child: const Text('Trước'),
                    ),
                    OutlinedButton(
                      onPressed: (previewPage + 1) * 10 >= csvRows.length
                          ? null
                          : () => setState(() => previewPage++),
                      child: const Text('Sau'),
                    ),
                    OutlinedButton(
                      onPressed: (previewPage + 1) * 10 >= csvRows.length
                          ? null
                          : () => setState(
                              () => previewPage = (csvRows.length - 1) ~/ 10,
                            ),
                      child: const Text('Cuối'),
                    ),
                    OutlinedButton(
                      onPressed: previewPage == 0
                          ? null
                          : () => setState(() => previewPage = 0),
                      child: const Text('Đầu'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (picked != null && mediaId == null)
          OnlineAction(
            label: 'Tải tệp học liệu',
            intent: 'csv:$selection',
            submit: (key) async {
              final currentSelection = selection;
              final excel = isExcel;
              final bytes = excel
                  ? await picked.readAsBytes()
                  : utf8.encode(
                      const ListToCsvConverter().convert([header, ...csvRows]),
                    );
              final result = await widget.api.upload(
                '/v1/admin/media',
                key,
                field: 'file',
                bytes: bytes,
                mime: excel
                    ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
                    : 'text/csv',
                filename: picked.name,
                fields: {'kind': 'import_file'},
              );
              if (mounted && currentSelection == selection) {
                setState(() {
                  mediaId = result['media_id'] as String;
                  if (excel) {
                    suggestMapping(
                      List<String>.from(result['columns'] as List),
                    );
                  }
                });
              }
            },
          ),
        if (mediaId != null && current == null)
          OnlineAction(
            label: 'Tạo đợt import',
            intent: 'batch:$mediaId',
            submit: (key) async {
              final version = selection;
              final result = await widget.api.write('/v1/admin/imports', key, {
                'file_media_id': mediaId,
              });
              if (!mounted || selection != version) return;
              show(result);
              if (isExcel) {
                final source = await widget.api.get('$path/source');
                if (mounted && selection == version) _loadSource(source);
              }
            },
          ),
        if (current != null) ...[
          _AdminSurface(
            padding: const EdgeInsets.all(20),
            child: ListTile(
              title: Text(_status(current)),
              subtitle: Text(
                current['status'] == 'completed'
                    ? "${current['inserted_rows']} mục tạo mới, ${current['updated_rows']} mục cập nhật."
                    : "${current['valid_rows']} dòng hợp lệ, ${current['invalid_rows']} dòng lỗi.",
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!['confirmed', 'completed'].contains(current['status'])) ...[
            for (final column in header)
              DropdownButtonFormField<String>(
                key: ValueKey('$selection:$column'),
                initialValue: mapping[column] ?? '',
                isExpanded: true,
                decoration: InputDecoration(labelText: column),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Bỏ qua')),
                  for (final target in importFields)
                    DropdownMenuItem(value: target, child: Text(target)),
                ],
                onChanged: (value) => setState(() {
                  if (value == null || value.isEmpty) {
                    mapping.remove(column);
                  } else {
                    mapping[column] = value;
                  }
                }),
              ),
            OnlineAction(
              label: 'Lưu ánh xạ cột',
              intent:
                  'map:${current['id']}:${current['mapping_version']}:$mapping',
              enabled:
                  mapping.isNotEmpty &&
                  mapping.values.toSet().length == mapping.length,
              submit: (key) async {
                final version = selection;
                final submitted = Map<String, String>.of(mapping);
                final data = await widget.api.write('$path/mapping', key, {
                  'expected_mapping_version': current['mapping_version'],
                  'columns': submitted,
                }, method: 'PATCH');
                if (mounted && version == selection) {
                  setState(() {
                    savedMapping = submitted;
                    batch = data;
                    issues.clear();
                  });
                }
              },
            ),
            if (mappingMatches &&
                ['mapped', 'invalid', 'validated'].contains(current['status']))
              OnlineAction(
                label: 'Kiểm tra dữ liệu',
                intent:
                    'validate:${current['id']}:${current['mapping_version']}',
                submit: (key) async {
                  final version = selection;
                  final uri = path;
                  final report = await widget.api.change(
                    'POST',
                    '$uri/validate',
                    key,
                  );
                  if (!mounted || selection != version) return;
                  show(report);
                  if (report['status'] == 'invalid' || isExcel) {
                    final details = await widget.api.get('$uri/source');
                    if (mounted && selection == version) _loadSource(details);
                  }
                },
              ),
            if (mappingMatches && current['status'] == 'validated')
              OnlineAction(
                label: 'Xác nhận tạo bản nháp',
                intent: 'confirm:${current['validated_hash']}',
                submit: (key) async {
                  final version = selection;
                  final uri = path;
                  if (!await confirmOnline(
                    context,
                    'Xác nhận import?',
                    'Các dòng đã kiểm tra sẽ được lưu dưới dạng bản nháp.',
                  )) {
                    return;
                  }
                  if (!mounted || selection != version) return;
                  final completed = await widget.api.write(
                    '$uri/confirm',
                    key,
                    {
                      'expected_mapping_version': current['mapping_version'],
                      'validated_hash': current['validated_hash'],
                    },
                  );
                  if (mounted && selection == version) show(completed);
                },
              ),
          ],
          TextButton(
            onPressed: () async {
              try {
                final version = selection;
                final source = await widget.api.get('$path/source');
                if (mounted && selection == version) _loadSource(source);
              } catch (error) {
                if (mounted) setState(() => problem = onlineError(error));
              }
            },
            child: const Text('Cập nhật trạng thái'),
          ),
          OnlineLink(
            'Xem từng dòng',
            _AdminPages(
              searchEnabled: false,
              load: (query) => widget.api.get('$path/rows', query: query),
              content: (data, _, _) => Column(
                children: [
                  for (final row in jsonRows(data))
                    ListTile(
                      title: Text("Dòng ${row['line_number']}"),
                      subtitle: Text(
                        jsonRows(
                          row,
                          'errors',
                        ).map((error) => error['message']).join('\n'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
