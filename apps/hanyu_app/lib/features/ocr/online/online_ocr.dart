import 'package:flutter/material.dart';

import '../../../core/media/practice_media.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../practice/domain/local_practice.dart';

const onlinePhotoWritingTitle = 'Chụp chữ trên giấy';

class OnlineOcr extends StatefulWidget {
  const OnlineOcr({super.key, required this.api});
  final LearnerApi api;
  @override
  State<OnlineOcr> createState() => _OnlineOcrState();
}

class _OnlineOcrState extends State<OnlineOcr> {
  LocalMediaInput? image;
  String? jobId;
  String? pickError;
  bool picking = false;

  Future<void> pick(bool camera) async {
    setState(() {
      picking = true;
      pickError = null;
    });
    try {
      final picked = await DeviceImagePicker().pick(camera: camera);
      if (picked != null && mounted) setState(() => image = picked);
    } catch (_) {
      if (mounted) {
        setState(
          () => pickError =
              'Chưa mở được ảnh. Kiểm tra quyền hoặc chọn PNG/JPEG dưới 5 MiB.',
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = image;
    final currentJob = jobId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ảnh cần đọc',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'Chụp thẳng mặt giấy, đủ sáng và lấy nét vào chữ.',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: context.hanyu.muted),
              ),
              const SizedBox(height: 12),
              if (selected != null) ...[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.hanyu.page,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      selected.bytes,
                      height: 220,
                      fit: BoxFit.contain,
                      semanticLabel: 'Ảnh đã chọn để đọc chữ',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: picking || currentJob != null
                        ? null
                        : () => pick(true),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Chụp ảnh'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: picking || currentJob != null
                        ? null
                        : () => pick(false),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Chọn ảnh'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                  ),
                ],
              ),
              if (pickError != null) ...[
                const SizedBox(height: 8),
                Semantics(liveRegion: true, child: Text(pickError!)),
              ],
            ],
          ),
        ),
        if (selected != null && currentJob == null) ...[
          const SizedBox(height: 12),
          OnlineAction(
            label: 'Đọc chữ trong ảnh',
            busyLabel: 'Đang gửi ảnh…',
            intent: selected.id,
            submit: (key) async {
              final data = await widget.api.upload(
                '/v1/ocr/jobs',
                key,
                field: 'image',
                bytes: selected.bytes,
                mime: selected.mime,
                filename: selected.mime == 'image/png'
                    ? 'scan.png'
                    : 'scan.jpg',
              );
              if (mounted) setState(() => jobId = data['job_id'] as String);
            },
          ),
        ],
        const SizedBox(height: 12),
        if (currentJob != null)
          OnlineJob(
            key: ValueKey(currentJob),
            api: widget.api,
            id: currentJob,
            onDone: (job) {
              setState(() {
                jobId = null;
                image = null;
              });
              if (job['status'] == 'completed') {
                final id = (job['target'] as Json)['scan_id'] as String;
                openOnlinePage(
                  context,
                  'Kết quả OCR',
                  _Scan(api: widget.api, id: id),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      (job['error'] as Json?)?['message'] as String? ??
                          'Tác vụ đã dừng.',
                    ),
                  ),
                );
              }
            },
          ),
        OnlineLink('Lịch sử ảnh', _ScanHistory(api: widget.api)),
        OnlineLink(
          'Tác vụ đang chạy',
          OnlineResource(
            () => widget.api.get('/v1/jobs', query: {'status': 'active'}),
            (data, reload) => Column(
              children: [
                if (jsonRows(data).where((row) => row['kind'] == 'ocr').isEmpty)
                  const Text('Không có ảnh đang nhận diện.'),
                for (final job in jsonRows(
                  data,
                ).where((row) => row['kind'] == 'ocr'))
                  OnlineJob(
                    key: ValueKey(job['job_id']),
                    api: widget.api,
                    id: job['job_id'] as String,
                    onDone: (_) => reload(),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ScanHistory extends StatefulWidget {
  const _ScanHistory({required this.api});
  final LearnerApi api;
  @override
  State<_ScanHistory> createState() => _ScanHistoryState();
}

class _ScanHistoryState extends State<_ScanHistory> {
  String? cursor;
  late Future<Json> page = load();
  Future<Json> load() =>
      widget.api.get('/v1/ocr/scans', query: {'cursor': ?cursor});
  void next([String? value]) => setState(() {
    cursor = value;
    page = load();
  });
  @override
  Widget build(BuildContext context) => OnlineData(
    future: page,
    retry: () => next(cursor),
    content: (data) => Column(
      children: [
        if (jsonRows(data).isEmpty) const Text('Chưa có ảnh đã gửi.'),
        for (final scan in jsonRows(data))
          ListTile(
            title: Text(scan['text_preview'] as String? ?? 'Ảnh nhận diện'),
            subtitle: Text('${scan['created_at']} · ${scan['status']}'),
            onTap: () async {
              await openOnlinePage(
                context,
                'Kết quả OCR',
                _Scan(api: widget.api, id: scan['id'] as String),
              );
              if (mounted) next(cursor);
            },
          ),
        if (cursor != null)
          TextButton(onPressed: next, child: const Text('Về trang đầu')),
        if (data['next_cursor'] case final String value)
          TextButton(
            onPressed: () => next(value),
            child: const Text('Trang tiếp'),
          ),
      ],
    ),
  );
}

class _Scan extends StatefulWidget {
  const _Scan({required this.api, required this.id});
  final LearnerApi api;
  final String id;
  @override
  State<_Scan> createState() => _ScanState();
}

class _ScanState extends State<_Scan> {
  final edit = TextEditingController();
  String get path => '/v1/ocr/scans/${widget.id}';
  late Future<Json> scan = load();
  late List<Json> tokens;
  String? tokenCursor;
  @override
  void dispose() {
    edit.dispose();
    super.dispose();
  }

  Future<Json> load() async {
    final data = await widget.api.get(path);
    if (mounted) setScan(data);
    return data;
  }

  void setScan(Json data) {
    edit.text = (data['corrected_text'] ?? data['raw_text'] ?? '') as String;
    tokens = List.of(jsonRows(data, 'tokens'));
    tokenCursor = data['tokens_next_cursor'] as String?;
  }

  @override
  Widget build(BuildContext context) => OnlineData(
    future: scan,
    retry: () => setState(() {
      scan = load();
    }),
    content: (data) {
      final version = data['version'] as int;
      final revision = data['revision'] as int;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Trạng thái · ${data['status']}'),
          if (data['image_state'] != 'ready')
            const Text(
              'Không còn mở được ảnh gốc. Văn bản đã lưu vẫn có thể xem.',
            ),
          if (data['raw_text'] case final String original) ...[
            const SizedBox(height: 12),
            Text('Văn bản gốc: $original'),
          ],
          if (data['status'] == 'completed') ...[
            TextField(
              controller: edit,
              maxLines: 4,
              maxLength: 4000,
              decoration: const InputDecoration(labelText: 'Văn bản đã sửa'),
              onChanged: (_) => setState(() {}),
            ),
            OnlineAction(
              label: 'Lưu và tra lại',
              intent: 'edit:$version:${edit.text}',
              enabled:
                  edit.text.trim().isNotEmpty &&
                  edit.text.trim() !=
                      (data['corrected_text'] ?? data['raw_text']),
              submit: (key) async {
                final result = await widget.api.write('$path/revisions', key, {
                  'expected_version': version,
                  'text': edit.text.trim(),
                });
                if (mounted) {
                  setState(() {
                    setScan(result);
                    scan = Future.value(result);
                  });
                }
              },
            ),
            for (final token in tokens)
              _OcrWord(
                key: ValueKey(token['id']),
                api: widget.api,
                token: token,
                revisionId: data['revision_id'] as String?,
                scanId: widget.id,
              ),
            if (tokenCursor != null)
              OutlinedButton(
                onPressed: () async {
                  try {
                    final page = await widget.api.get(
                      '$path/tokens',
                      query: {'revision': '$revision', 'cursor': tokenCursor!},
                    );
                    if (mounted) {
                      setState(() {
                        tokens.addAll(jsonRows(page));
                        tokenCursor = page['next_cursor'] as String?;
                      });
                    }
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(onlineError(error))),
                      );
                    }
                  }
                },
                child: const Text('Tải thêm từ'),
              ),
          ],
          const SizedBox(height: 12),
          OnlineAction(
            label: 'Xóa kết quả',
            intent: 'delete:$version',
            submit: (key) async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Xóa ảnh và kết quả?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Giữ lại'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Xóa'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !mounted) return;
              await widget.api.change(
                'DELETE',
                path,
                key,
                query: {'expected_version': '$version'},
              );
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      );
    },
  );
}

class _OcrWord extends StatefulWidget {
  const _OcrWord({
    super.key,
    required this.api,
    required this.token,
    required this.revisionId,
    required this.scanId,
  });
  final String? revisionId;
  final String scanId;
  final LearnerApi api;
  final Json token;
  @override
  State<_OcrWord> createState() => _OcrWordState();
}

class _OcrWordState extends State<_OcrWord> {
  bool saved = false;
  @override
  Widget build(BuildContext context) {
    final token = widget.token;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${token['hanzi']} ${token['pinyin'] ?? ''}'),
            if (token['vietnamese'] case final String meaning) Text(meaning),
            if (saved || token['saved_item_id'] != null)
              const Text('Đã lưu')
            else if (token['entry_id'] is String)
              OnlineAction(
                label: 'Lưu vào bộ ôn',
                intent: 'ocr-save:${token['id']}',
                submit: (key) async {
                  await widget.api.write('/v1/learning-items', key, {
                    'source': {
                      'kind': 'canonical',
                      'entry_id': token['entry_id'],
                    },
                  });
                  if (mounted) setState(() => saved = true);
                },
              )
            else if (widget.revisionId != null)
              OnlineAction(
                label: 'Lưu làm từ riêng chưa duyệt',
                intent: 'ocr-personal:${token['id']}',
                submit: (key) async {
                  await widget.api.write('/v1/learning-items', key, {
                    'source': {
                      'kind': 'personal_new',
                      'personal': {
                        'hanzi': token['hanzi'],
                        'pinyin': token['pinyin'],
                        'vietnamese': token['vietnamese'],
                        'source': {
                          'kind': 'ocr',
                          'resource_id': widget.scanId,
                          'revision_id': widget.revisionId,
                        },
                      },
                    },
                  });
                  if (mounted) setState(() => saved = true);
                },
              )
            else
              const Text('Chưa có mục từ được duyệt.'),
          ],
        ),
      ),
    );
  }
}
