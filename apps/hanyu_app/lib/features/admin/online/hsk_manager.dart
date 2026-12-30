import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../exam/hsk3/exam.dart';
import 'admin_sheet.dart';
import 'admin_sheet_file.dart';
import 'hsk_sheet.dart';

class HskManager extends StatefulWidget {
  const HskManager({super.key, required this.api});
  final LearnerApi api;
  @override
  State<HskManager> createState() => _HskManagerState();
}

class _HskManagerState extends State<HskManager> {
  final title = TextEditingController();
  List<Json> papers = [], items = [];
  String? problem, filename, saveKey;
  int level = 1;
  bool quick = true, busy = false;
  static const path = '/v1/admin/hsk-papers';
  @override
  void initState() {
    super.initState();
    run(refresh);
  }

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await action();
    } on LearnerApiError catch (e) {
      problem = e.message;
    } on AdminSheetException catch (e) {
      problem = e.message;
    } catch (_) {
      problem = 'Không hoàn tất được thao tác. Kiểm tra kết nối và thử lại.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    final res = await widget.api.get(path);
    papers = List<Json>.from(res['papers']);
  }

  void clear() {
    items = [];
    filename = null;
    saveKey = null;
    problem = null;
    title.clear();
  }

  Future<void> download([Json? paper]) async {
    final l = paper?['level'] as int? ?? level;
    final fast = paper?['quick'] as bool? ?? quick;
    final qs = paper == null ? null : await read(paper);
    final bytes = hskTemplate(l, fast, filled: qs);
    if (!await saveAdminTemplate(
      bytes,
      'hsk-$l-${fast ? "quick" : "full"}-${paper?["id"] ?? "mau"}.xlsx',
    )) {
      problem = 'Không tải được tệp. Kiểm tra quyền lưu tệp.';
    }
  }

  Future<void> pick() async {
    final file = await pickAdminSheet();
    if (file == null || !mounted) return;
    clear();
    final parsed = readHskSheet(file.$1, file.$2, level, quick);
    items = parsed;
    filename = file.$2;
    title.text = file.$2.replaceFirst(RegExp(r'\.[^.]+$'), '');
  }

  Future<void> save() async {
    if (items.isEmpty || title.text.trim().isEmpty) {
      problem = 'Nhập tên đề và chọn tệp hợp lệ.';
      return;
    }
    await widget.api.write(path, saveKey ??= const Uuid().v4(), {
      'title': title.text.trim(),
      'level': level,
      'quick': quick,
      'items': items,
    });
    if (!mounted) return;
    clear();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã lưu nháp. Chọn Công bố để học viên thấy đề.'),
      ),
    );
    await refresh();
  }

  Future<List<Json>> read(Json p) async =>
      List<Json>.from((await widget.api.get('$path/${p["id"]}'))['items']);
  Future<void> preview(String name, List<Json> rows) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name),
        content: SizedBox(
          width: 620,
          height: 480,
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const Divider(),
            itemBuilder: (_, i) {
              final q = rows[i];
              return SelectableText(
                [
                  '${i + 1}. ${skills[q["skill"]]} · Phần ${q["part"]}',
                  q['passage'],
                  q['prompt'],
                  (q['options'] as List).join('   /   '),
                  'Đáp án hoặc gợi ý · ${q["key"]}',
                  if (q['minimum'] > 1) 'Tối thiểu ${q["minimum"]} chữ Hán',
                ].where((x) => x != '').join('\n'),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Future<void> transition(Json p) async {
    final off = p['status'] == 'published';
    final action = off ? 'Thu hồi' : 'Công bố';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$action đề?'),
        content: Text(
          '${p["title"]}\nHSK ${p["level"]} · ${hskMode(p["quick"])}\n\n${off ? "Không thể bắt đầu lượt mới. Các lượt đang làm vẫn tiếp tục được." : "Học viên sẽ thấy đề này trong phòng thi HSK 3.0."}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.api.write('$path/status', const Uuid().v4(), {
      'id': p['id'],
      'revision': p['revision'],
      'status': off ? 'withdrawn' : 'published',
    });
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final f = quick ? sprint : formats[level - 1];
    final layout = hskLayout(level, quick);
    final visible = papers.where(
      (p) => p['level'] == level && p['quick'] == quick,
    );
    final heading = Theme.of(context).textTheme.titleMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (int i = 1; i <= 6; i++)
              ChoiceChip(
                label: Text('HSK $i'),
                selected: level == i,
                onSelected: busy || items.isNotEmpty
                    ? null
                    : (_) => setState(() {
                        level = i;
                        problem = null;
                      }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          children: [
            for (final mode in [true, false])
              ChoiceChip(
                label: Text(hskMode(mode)),
                selected: quick == mode,
                onSelected: busy || items.isNotEmpty
                    ? null
                    : (_) => setState(() {
                        quick = mode;
                        problem = null;
                      }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${layout.length} câu · ${f.total} phút', style: heading),
                Text(
                  [
                    for (int s = 0; s < f.parts.length; s++)
                      '${f.count(s)} câu ${skills[s].toLowerCase()}',
                  ].join('   ·   '),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Giữ nguyên cột A–E và M. Điền lời thoại nghe hoặc đoạn đọc ở F, câu hỏi ở G. Với trắc nghiệm, điền 2–4 lựa chọn và ký tự đáp án ở L. Với bài viết, chỉ điền đáp án hoặc bài mẫu ở L.',
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => run(() => download()),
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('Tải mẫu Excel'),
                    ),
                    if (items.isEmpty)
                      FilledButton.icon(
                        onPressed: busy ? null : () => run(pick),
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Chọn Excel / CSV'),
                      )
                    else
                      TextButton(
                        onPressed: busy ? null : () => setState(clear),
                        child: const Text('Bỏ tệp đã chọn'),
                      ),
                  ],
                ),
                if (items.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('$filename · ${items.length} câu hợp lệ'),
                  const SizedBox(height: 10),
                  TextField(
                    controller: title,
                    enabled: !busy,
                    maxLength: 160,
                    onChanged: (_) => saveKey = null,
                    decoration: const InputDecoration(labelText: 'Tên đề thi'),
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => preview(title.text, items),
                        child: const Text('Xem trước'),
                      ),
                      FilledButton(
                        onPressed: busy ? null : () => run(save),
                        child: const Text('Lưu nháp'),
                      ),
                    ],
                  ),
                ],
                if (busy) const LinearProgressIndicator(),
                if (problem != null)
                  SelectableText(
                    problem!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text('Đề HSK $level · ${hskMode(quick)}', style: heading),
            ),
            IconButton(
              tooltip: 'Tải lại',
              onPressed: busy ? null : () => run(refresh),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (visible.isEmpty && !busy && problem == null)
          const Text('Chưa có đề ở cấp và chế độ này.'),
        for (final p in visible)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(p['title'], style: heading),
                  Text(switch (p['status']) {
                    'published' => 'Đã công bố',
                    'withdrawn' => 'Đã thu hồi',
                    _ => 'Bản nháp',
                  }),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => run(
                                () async => preview(p['title'], await read(p)),
                              ),
                        child: const Text('Xem đề'),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => run(() => download(p)),
                        child: const Text('Xuất Excel'),
                      ),
                      OutlinedButton(
                        onPressed: busy ? null : () => run(() => transition(p)),
                        child: Text(
                          p['status'] == 'published' ? 'Thu hồi' : 'Công bố',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        const Text(
          'Để sửa, xuất Excel, chỉnh nội dung rồi nhập lại thành đề mới. Thu hồi đề cũ khi không còn sử dụng.',
        ),
      ],
    );
  }
}
