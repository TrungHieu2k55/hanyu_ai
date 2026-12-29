import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/files/local_file_transfer.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/widgets/learner_surface.dart';
import 'admin_illustration_field.dart';
import 'online_admin_exam_fields.dart';

class OnlineAdminPackages extends StatefulWidget {
  const OnlineAdminPackages({required this.api, super.key});
  final LearnerApi api;
  @override
  State<OnlineAdminPackages> createState() => _OnlineAdminPackagesState();
}

class _OnlineAdminPackagesState extends State<OnlineAdminPackages> {
  Json? packet, staged;
  String? name, error;
  int selection = 0;
  bool busy = false;
  late Future<Json> history = widget.api.get('/v1/admin/content-packages');

  Future<void> _resume(Json summary) async {
    setState(() => busy = true);
    try {
      final batch = await widget.api.get(
        '/v1/admin/content-packages/${summary['id']}',
      );
      if (!mounted) return;
      setState(() {
        packet = batch['payload'] as Json;
        staged = batch;
        name = 'Gói đã lưu';
        selection++;
      });
    } on LearnerApiError catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _edit(int index) async {
    final items = packet!['items'] as List;
    final row = Map<String, dynamic>.from(items[index] as Json);
    final content = Map<String, dynamic>.from(row['content'] as Json? ?? {});
    final fields = row['kind'] == 'word'
        ? Map<String, dynamic>.from(content['content'] as Json? ?? {})
        : content;
    final external = TextEditingController(
      text: row['external_id']?.toString() ?? '',
    );
    final title = TextEditingController(
      text:
          (row['kind'] == 'word' ? content['hanzi'] : fields['title'])
              ?.toString() ??
          '',
    );
    final pinyin = TextEditingController(
      text: fields['pinyin_display']?.toString() ?? '',
    );
    final meaning = TextEditingController(
      text: fields['vietnamese']?.toString() ?? '',
    );
    final reading = TextEditingController(
      text: content['reading_key']?.toString() ?? '',
    );
    final form = GlobalKey<FormState>();
    final kind = row['kind'];
    final word = kind == 'word';
    final lesson = kind == 'lesson';
    final scenario = kind == 'scenario';
    final nested = word
        ? fields
        : lesson
        ? content
        : Map<String, dynamic>.from(content['content'] as Json? ?? {});
    final exam = kind == 'exam';
    if (exam) {
      final raw = nested['questions'];
      nested['questions'] = [
        if (raw is List)
          for (final question in raw.whereType<Json>())
            Map<String, dynamic>.from(question),
      ];
    }
    final extra = <String, TextEditingController>{};
    final labels = <String, String>{};
    void add(String key, String label, Object? value) {
      extra[key] = TextEditingController(text: value?.toString() ?? '');
      labels[key] = label;
    }

    add(
      'hsk_level',
      'Cấp HSK',
      (word || scenario ? nested : content)['hsk_level'],
    );
    if (word) {
      add('part_of_speech', 'Từ loại', nested['part_of_speech']);
      add('source_name', 'Nguồn', nested['source_name']);
      add('source_external_id', 'Mã nguồn', nested['source_external_id']);
      add('source_version', 'Phiên bản nguồn', nested['source_version']);
    } else if (lesson) {
      add('lesson_id', 'Mã bài học', content['lesson_id']);
      add('position', 'Thứ tự', content['position']);
      add(
        'expected_revision',
        'Phiên bản hiện tại',
        content['expected_revision'],
      );
    } else {
      if (!exam) add('source', 'Nguồn', nested['source']);
      if (scenario) {
        add('scenario_id', 'Mã kịch bản', content['scenario_id']);
        add('learner_role', 'Vai người học', nested['learner_role']);
        add('ai_role', 'Vai AI', nested['ai_role']);
        add('goal', 'Mục tiêu', nested['goal']);
        add('system_prompt', 'Hướng dẫn AI', nested['system_prompt']);
      }
    }
    if (!lesson && !exam) {
      add('license', 'Giấy phép sử dụng', nested['license']);
    }
    if (lesson) {
      add(
        'entry_ids',
        'Mã từ đã công bố, mỗi dòng một mã',
        (content['entry_ids'] is List ? content['entry_ids'] as List : const [])
            .join('\n'),
      );
    }
    String? validateExtra(String field, String? raw) {
      final value = raw?.trim() ?? '';
      if (value.isEmpty) {
        return field == 'part_of_speech' ||
                (field == 'hsk_level' && (word || scenario))
            ? null
            : 'Vui lòng nhập';
      }
      if (field == 'entry_ids') {
        final ids = value
            .split(RegExp(r'[\s,;]+'))
            .where((id) => id.isNotEmpty)
            .toList();
        if (ids.length < 10 ||
            ids.length > 15 ||
            !ids.every(AdminAudioPreview.validId)) {
          return 'Cần 10–15 mã từ hợp lệ.';
        }
        if (ids.toSet().length != ids.length) return 'Có mã từ trùng nhau.';
      }
      if (['hsk_level', 'position', 'expected_revision'].contains(field)) {
        final number = int.tryParse(value);
        final minimum = field == 'expected_revision' ? 0 : 1;
        final maximum = field == 'hsk_level' ? 6 : 100000;
        if (number == null || number < minimum || number > maximum) {
          return 'Giá trị ngoài phạm vi';
        }
      }
      return null;
    }

    Widget input(TextEditingController controller, String label) =>
        TextFormField(
          controller: controller,
          decoration: InputDecoration(labelText: label),
          validator: (value) =>
              value == null || value.trim().isEmpty ? 'Vui lòng nhập' : null,
        );
    final route = DialogRoute<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Chỉnh nội dung trong gói'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  input(external, 'Mã nội dung'),
                  input(title, word ? 'Hán tự' : 'Tiêu đề'),
                  if (word) ...[
                    input(reading, 'Pinyin số (ni3hao3)'),
                    input(pinyin, 'Pinyin hiển thị'),
                    input(meaning, 'Nghĩa Việt'),
                  ],
                  if (exam)
                    StatefulBuilder(
                      builder: (context, refresh) => AdminExamFields(
                        api: widget.api,
                        level: int.tryParse(extra['hsk_level']!.text) ?? 1,
                        content: nested,
                        onChanged: (value) =>
                            refresh(() => nested.addAll(value)),
                      ),
                    ),
                  if (word || scenario)
                    AdminIllustrationField(
                      api: widget.api,
                      value: nested['illustration'] as Json?,
                      onChanged: (image) {
                        if (image == null) {
                          nested.remove('illustration');
                        } else {
                          nested['illustration'] = image;
                        }
                      },
                    ),
                  for (final entry in extra.entries)
                    TextFormField(
                      controller: entry.value,
                      decoration: InputDecoration(labelText: labels[entry.key]),
                      maxLines: switch (entry.key) {
                        'entry_ids' => 6,
                        'system_prompt' => 4,
                        _ => 1,
                      },
                      validator: (value) => validateExtra(entry.key, value),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('Lưu chỉnh sửa'),
          ),
        ],
      ),
    );
    try {
      final saved = await Navigator.of(context).push(route);
      if (saved != true || !mounted) return;
      row['external_id'] = external.text.trim();
      if (word) {
        content['hanzi'] = title.text.trim();
        content['reading_key'] = reading.text.trim();
        fields['pinyin_display'] = pinyin.text.trim();
        fields['vietnamese'] = meaning.text.trim();
        content['content'] = fields;
      } else {
        content['title'] = title.text.trim();
      }
      for (final entry in extra.entries) {
        final field = entry.key;
        final value = entry.value.text.trim();
        if (field == 'hsk_level') {
          final target = word || scenario ? nested : content;
          if (value.isEmpty) {
            target.remove(field);
          } else {
            target[field] = int.parse(value);
          }
        } else if (field == 'entry_ids') {
          content[field] = value
              .split(RegExp(r'[\s,;]+'))
              .where((item) => item.isNotEmpty)
              .toList();
        } else if (field == 'part_of_speech') {
          nested[field] = value.isEmpty ? null : value;
        } else if (field == 'position' || field == 'expected_revision') {
          content[field] = int.parse(value);
        } else if (field == 'lesson_id' || field == 'scenario_id') {
          content[field] = value;
        } else {
          nested[field] = value;
        }
      }
      if (!lesson) content['content'] = nested;
      row['content'] = content;
      setState(() {
        items[index] = row;
        staged = null;
        selection++;
      });
    } finally {
      await route.completed;
      external.dispose();
      title.dispose();
      pinyin.dispose();
      meaning.dispose();
      reading.dispose();
      for (final controller in extra.values) {
        controller.dispose();
      }
    }
  }

  Future<void> _bulk(
    Json batch,
    String expected,
    String target,
    String key,
  ) async {
    final kinds = {
      'word': 'vocabulary',
      'exam': 'tests',
      'scenario': 'scenarios',
    };
    final items = [
      for (final row in jsonRows(batch))
        if (kinds.containsKey(row['kind']) &&
            row['change'] != 'same' &&
            row['revision_id'] != null)
          {'kind': kinds[row['kind']], 'revision_id': row['revision_id']},
    ];
    if (items.isEmpty) return;
    if (!await confirmOnline(
      context,
      target == 'published' ? 'Công bố bản đã duyệt?' : 'Gửi duyệt học liệu?',
      '${items.length} phiên bản sẽ được cập nhật trong một giao dịch. Bài học lộ trình được duyệt riêng từ trình biên soạn.',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      final result = await widget.api.write(
        '/v1/admin/content/bulk-transitions',
        key,
        {'items': items, 'expected_status': expected, 'target_status': target},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã cập nhật ${jsonRows(result).length} phiên bản.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pick() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'JSON',
            extensions: ['json'],
            mimeTypes: ['application/json'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final size = await file.length();
      if (size > 64 * 1024) throw const FormatException();
      final decoded = jsonDecode(await file.readAsString()) as Json;
      final entries = decoded['items'];
      if (entries is! List ||
          entries.isEmpty ||
          entries.length > 30 ||
          entries.any(
            (row) =>
                row is! Json ||
                !const {
                  'word',
                  'lesson',
                  'exam',
                  'scenario',
                }.contains(row['kind']) ||
                row['content'] is! Json ||
                (row['kind'] != 'lesson' &&
                    (row['content'] as Json)['content'] is! Json),
          ) ||
          decoded['package_key'] is! String ||
          decoded['version'] is! String) {
        throw const FormatException();
      }
      if (mounted) {
        setState(() {
          packet = decoded;
          staged = null;
          name = file.name;
          error = null;
          selection++;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Chọn gói JSON đúng mẫu, tối đa 64 KiB và 30 nội dung.',
        );
      }
    }
  }

  Future<void> _template({
    bool download = false,
    bool lessonOnly = false,
  }) async {
    final sample = {
      'package_key': 'hsk4-work-demo',
      'version': '1',
      'items': [
        {
          'external_id': 'arrange',
          'kind': 'word',
          'content': {
            'hanzi': '安排',
            'reading_key': 'an1pai2',
            'content': {
              'pinyin_display': 'ānpái',
              'vietnamese': 'sắp xếp',
              'hsk_level': 4,
              'source_name': 'Hanyu AI demo',
              'source_external_id': 'work-arrange',
              'source_version': '1',
              'license': 'Nội dung tự biên soạn',
              'examples': [
                {
                  'hanzi': '我安排了会议。',
                  'pinyin': 'Wǒ ānpái le huìyì.',
                  'vietnamese': 'Tôi đã sắp xếp cuộc họp.',
                },
              ],
            },
          },
        },

        {
          'kind': 'exam',
          'external_id': 'demo-reading',
          'content': {
            'title': 'Demo đọc HSK 1',
            'hsk_level': 1,
            'content': {
              'duration_seconds': 1200,
              'source': 'Hanyu AI dev lesson samples',
              'license': 'Internal draft learning sample; editorial review required before publication.',
              'questions': [
                {
                  'position': 1,
                  'kind': 'reading',
                  'prompt': '你好 có nghĩa là gì?',
                  'options': ['xin chào', 'cảm ơn', 'tạm biệt', 'xin lỗi'],
                  'correct_index': 0,
                  'explanation': '你好 là lời chào.',
                  'audio_media_id': null,
                },
              ],
            },
          },
        },
        {
          'kind': 'scenario',
          'external_id': 'demo-cafe',
          'content': {
            'scenario_id': 'demo-cafe-admin',
            'title': 'Gọi cà phê',
            'content': {
              'learner_role': 'Khách hàng',
              'ai_role': 'Nhân viên quán',
              'goal': 'Gọi một ly cà phê và hỏi giá.',
              'opening': {
                'hanzi': '你好，您想喝什么？',
                'pinyin': 'Nǐ hǎo, nín xiǎng hē shénme?',
                'vietnamese': 'Xin chào, bạn muốn uống gì?',
              },
              'system_prompt': 'Role-play a cafe server. Speak simple Mandarin. Keep the price fixed at 15 yuan.',
              'source': 'Hanyu AI dev lesson samples',
              'license': 'Internal draft learning sample; editorial review required before publication.',
              'vocabulary_entry_ids': [],
              'hsk_level': 1,
            },
          },
        },
      ],
    };
    if (lessonOnly) {
      sample['package_key'] = 'hsk4-lesson-demo';
      sample['items'] = [
        {
          'external_id': 'work-lesson',
          'kind': 'lesson',
          'content': {
            'lesson_id': 'hsk4-work-demo',
            'expected_revision': 0,
            'title': 'Sắp xếp công việc',
            'hsk_level': 4,
            'position': 1,
            'entry_ids': <String>[],
            'quiz_modes': ['meaning', 'auto', 'meaning', 'auto', 'meaning'],
          },
        },
      ];
    }
    final content = const JsonEncoder.withIndent('  ').convert(sample);
    try {
      if (download) {
        final result = await DeviceLocalFileTransfer().save(
          LocalJsonFile.fromBytes(
            Uint8List.fromList(utf8.encode(content)),
            name: lessonOnly
                ? 'hanyu-mau-bai-hsk.json'
                : 'hanyu-mau-goi-hoc-lieu.json',
            kind: LocalJsonKind.contentPackage,
          ),
        );
        if (result == FileHandoff.canceled) return;
        if (result == FileHandoff.unavailable) {
          throw const FormatException();
        }
      } else {
        await Clipboard.setData(ClipboardData(text: content));
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              download
                  ? 'Đã chuyển tệp mẫu đến trình tải xuống.'
                  : 'Đã sao chép mẫu gói JSON.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chưa xuất được mẫu. Thử lại.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = packet, batch = staged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Nhập gói học liệu JSON',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'Nhập từ vựng, bài học, đề thi và kịch bản trong cùng gói. Ảnh/audio dùng mã học liệu đã tải vào kho. Kết quả luôn là bản nháp. Với mẫu bài HSK, chỉnh dòng bài học để thêm 10–15 mã từ đã công bố đúng cấp.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: busy ? null : _pick,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Chọn gói JSON'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _template(),
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Sao chép mẫu'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _template(download: true),
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Tải mẫu JSON'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        _template(download: true, lessonOnly: true),
                    icon: const Icon(Icons.menu_book_outlined),
                    label: const Text('Tải mẫu bài HSK'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FutureBuilder<Json>(
          future: history,
          builder: (context, snapshot) {
            final items = snapshot.data?['items'];
            if (items is! List || items.isEmpty) return const SizedBox.shrink();
            return LearnerSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Gói đã lưu',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final item in items.cast<Json>())
                    Material(
                      color: Colors.transparent,
                      child: ListTile(
                        title: Text(
                          "${item['package_key']} · v${item['version']}",
                        ),
                        subtitle: Text(
                          item['status'] == 'completed'
                              ? 'Đã nhập'
                              : 'Đang chuẩn bị',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: busy ? null : () => _resume(item),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        if (error != null) Text(error!),
        if (preview != null) ...[
          const SizedBox(height: 16),
          Text(
            name ?? 'Gói đã chọn',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            "${preview['package_key']} · v${preview['version']} · ${(preview['items'] as List).length} nội dung",
          ),
          for (final (index, raw) in (preview['items'] as List).indexed)
            if (raw is Json)
              ListTile(
                title: Text(raw['external_id'].toString()),
                subtitle: Text(raw['kind'].toString()),
                trailing: IconButton(
                  tooltip: 'Chỉnh nội dung',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: busy || batch?['status'] == 'completed'
                      ? null
                      : () => _edit(index),
                ),
              ),
          OnlineAction(
            label: 'Kiểm tra gói',
            intent: 'package:$selection',
            enabled: !busy,
            submit: (key) async {
              setState(() => busy = true);
              try {
                final result = await widget.api.write(
                  '/v1/admin/content-packages',
                  key,
                  preview,
                );
                if (mounted) {
                  setState(() {
                    staged = result;
                    history = widget.api.get('/v1/admin/content-packages');
                  });
                }
              } finally {
                if (mounted) setState(() => busy = false);
              }
            },
          ),
        ],
        if (batch != null) ...[
          const SizedBox(height: 16),
          LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(switch (batch['status']) {
                  'validated' => 'Sẵn sàng nhập bản nháp',
                  'completed' => 'Đã nhập bản nháp',
                  _ => 'Cần sửa gói',
                }, style: Theme.of(context).textTheme.titleLarge),
                for (final row in jsonRows(batch))
                  ListTile(
                    title: Text(row['external_id'] as String),
                    subtitle: Text(
                      (row['errors'] as List).isEmpty
                          ? (batch['status'] == 'completed'
                                ? 'Đã tạo bản nháp'
                                : 'Hợp lệ')
                          : (row['errors'] as List).join('\n'),
                    ),
                  ),
              ],
            ),
          ),
          if (batch['status'] == 'completed' &&
              jsonRows(batch).any(
                (row) => row['kind'] != 'lesson' && row['change'] != 'same',
              )) ...[
            const SizedBox(height: 12),
            OnlineAction(
              label: 'Gửi duyệt cả gói',
              intent: "review:${batch['id']}",
              enabled: !busy,
              submit: (key) => _bulk(batch, 'draft', 'in_review', key),
            ),
            const SizedBox(height: 8),
            OnlineAction(
              label: 'Công bố bản đã duyệt',
              intent: "publish:${batch['id']}",
              enabled: !busy,
              submit: (key) => _bulk(batch, 'in_review', 'published', key),
            ),
          ],
          if (batch['status'] == 'validated')
            OnlineAction(
              label: 'Xác nhận nhập toàn bộ',
              intent: "commit:${batch['id']}:${batch['hash']}",
              enabled: !busy,
              submit: (key) async {
                if (!await confirmOnline(
                  context,
                  'Nhập gói học liệu?',
                  'Tất cả mục được tạo thành bản nháp trong cùng một giao dịch.',
                )) {
                  return;
                }
                setState(() => busy = true);
                try {
                  final result = await widget.api.write(
                    "/v1/admin/content-packages/${batch['id']}/commit",
                    key,
                    {'hash': batch['hash']},
                  );
                  if (mounted) {
                    setState(() {
                      staged = result;
                      history = widget.api.get('/v1/admin/content-packages');
                    });
                  }
                } finally {
                  if (mounted) setState(() => busy = false);
                }
              },
            ),
        ],
      ],
    );
  }
}
