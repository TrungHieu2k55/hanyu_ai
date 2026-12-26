import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/widgets/pronunciation_button.dart';

import '../../../core/media/practice_media.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../practice/domain/local_practice.dart';
import '../../vocabulary/data/recognition_gloss.dart';

part 'scan_history.dart';

const onlinePhotoWritingTitle = 'Chụp chữ trên giấy';

class OnlineOcr extends StatefulWidget {
  const OnlineOcr({super.key, required this.api, this.soundEnabled = false});
  final bool soundEnabled;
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
            interval: const Duration(seconds: 1),
            onDone: (job) {
              setState(() {
                jobId = null;
                image = null;
              });
              if (job['status'] == 'completed') {
                final id = (job['target'] as Json)['scan_id'] as String;
                openOnlinePage(
                  context,
                  'Kết quả đọc chữ',
                  _Scan(
                    api: widget.api,
                    soundEnabled: widget.soundEnabled,
                    id: id,
                  ),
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
        OnlineLink(
          'Lịch sử ảnh',
          _ScanHistory(
            api: widget.api,
            soundEnabled: widget.soundEnabled,
            onPick: picking || image != null || jobId != null ? null : pick,
          ),
        ),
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

String _status(Object? value) => switch (value) {
  'completed' => 'Đã nhận diện',
  'processing' => 'Đang đọc chữ',
  'queued' => 'Đang chờ xử lý',
  'canceled' => 'Đã hủy',
  'failed' => 'Đọc ảnh thất bại. Hãy thử chụp lại.',
  _ => 'Chưa có kết quả',
};

RecognitionGloss? _wholeGloss(String text, List<Json> tokens) {
  if (tokens.length == 1 && tokens.first['hanzi'] == text) {
    final word = RecognitionGloss.fromResult(tokens.first);
    if (!word.sample &&
        (tokens.first['vietnamese'] as String?)?.trim().isNotEmpty == true) {
      return word;
    }
  }
  return RecognitionGloss.forText(text);
}

class _ScanReading extends StatelessWidget {
  const _ScanReading({
    required this.text,
    required this.gloss,
    required this.onEdit,
    required this.soundEnabled,
  });
  final String text;
  final RecognitionGloss? gloss;
  final VoidCallback onEdit;
  final bool soundEnabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final type = Theme.of(context).textTheme;
    final short = text.runes.length <= 6;
    return LearnerSurface(
      color: colors.soft,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.document_scanner_outlined,
                size: 20,
                color: colors.interactive,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Đã nhận diện',
                  style: type.labelLarge?.copyWith(
                    color: colors.interactive,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (text.isNotEmpty && text.length <= 200)
                PronunciationButton(hanzi: text, soundEnabled: soundEnabled),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            text.isEmpty ? 'Chưa nhận diện được chữ' : text,
            style: type.headlineMedium?.copyWith(
              color: colors.heading,
              fontSize: text.isEmpty
                  ? 20
                  : short
                  ? 48
                  : 24,
              height: 1.32,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (gloss case final word?) ...[
            if (word.pinyin.isNotEmpty)
              Text(
                word.pinyin,
                style: type.titleMedium?.copyWith(
                  fontSize: 17,
                  color: colors.interactive,
                ),
              ),
            const SizedBox(height: 4),
            Text(
              word.meaning,
              style: type.titleLarge?.copyWith(
                color: colors.heading,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Divider(height: 1, color: colors.control.withValues(alpha: .28)),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              if (text.isNotEmpty)
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Đã sao chép văn bản.')),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Sao chép'),
                ),
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 19),
                label: const Text('Sửa chữ'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Scan extends StatefulWidget {
  final bool soundEnabled;
  const _Scan({
    required this.soundEnabled,
    required this.api,
    required this.id,
  });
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
  bool editing = false;
  bool loadingMore = false;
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
      final revision = data['revision'] as int? ?? 0;
      final original = data['raw_text'] as String? ?? '';
      final current = (data['corrected_text'] as String? ?? original).trim();
      final completed = data['status'] == 'completed';
      final palette = context.hanyu;
      final type = Theme.of(context).textTheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data['image_state'] != 'ready' && current.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Ảnh gốc đã hết hạn hoặc đã bị xóa. Bạn vẫn có thể đọc phần chữ đã lưu.',
              ),
            ),
          if (!completed)
            LearnerSurface(child: Text(_status(data['status'])))
          else if (editing) ...[
            TextField(
              key: const Key('ocr-edit'),
              controller: edit,
              autofocus: true,
              minLines: 2,
              maxLines: 8,
              maxLength: 4000,
              style: type.titleLarge,
              decoration: const InputDecoration(
                labelText: 'Sửa chữ nhận diện',
                alignLabelWithHint: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (original.isNotEmpty) Text('Bản gốc: $original'),
            const SizedBox(height: 12),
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
                    editing = false;
                    setScan(result);
                    scan = Future.value(result);
                  });
                }
              },
            ),
            TextButton(
              onPressed: () {
                edit.text = current;
                setState(() => editing = false);
              },
              child: const Text('Hủy chỉnh sửa'),
            ),
          ] else ...[
            _ScanReading(
              text: current,
              gloss: _wholeGloss(current, tokens),
              onEdit: () => setState(() => editing = true),
              soundEnabled: widget.soundEnabled,
            ),
            if (original.isNotEmpty && current != original.trim())
              ExpansionTile(
                title: const Text('Xem văn bản gốc'),
                tilePadding: EdgeInsets.zero,
                children: [SelectableText(original)],
              ),
            const SizedBox(height: 22),
            if (tokens.isNotEmpty) ...[
              Text(
                'Từ trong ảnh',
                style: type.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: palette.heading,
                ),
              ),
              const SizedBox(height: 10),
              LearnerSurface(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Column(
                  children: [
                    for (final (i, token) in tokens.indexed) ...[
                      if (i > 0) Divider(height: 1, color: palette.border),
                      _OcrWord(
                        key: ValueKey(token['id']),
                        api: widget.api,
                        token: token,
                        revisionId: data['revision_id'] as String?,
                        scanId: widget.id,
                      ),
                    ],
                  ],
                ),
              ),
              if (tokens.any(
                (t) =>
                    t['entry_id'] == null ||
                    RecognitionGloss.fromResult(t).sample,
              ))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'Nghĩa mẫu chỉ để tham khảo. Từ chưa duyệt được lưu vào bộ từ riêng.',
                    style: type.bodySmall?.copyWith(color: palette.muted),
                  ),
                ),
            ] else
              const Text(
                'Chưa tách được từ. Hãy kiểm tra và sửa lại chữ trong ảnh.',
              ),
            if (tokenCursor != null)
              OutlinedButton(
                onPressed: loadingMore
                    ? null
                    : () async {
                        final cursor = tokenCursor!;
                        setState(() => loadingMore = true);
                        try {
                          final page = await widget.api.get(
                            '$path/tokens',
                            query: {'revision': '$revision', 'cursor': cursor},
                          );
                          if (mounted && !editing && tokenCursor == cursor) {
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
                        } finally {
                          if (mounted) setState(() => loadingMore = false);
                        }
                      },
                child: Text(loadingMore ? 'Đang tải…' : 'Tải thêm từ'),
              ),
          ],
          const SizedBox(height: 18),
          OutlinedButtonTheme(
            data: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.danger,
                side: BorderSide.none,
              ),
            ),
            child: OnlineAction(
              secondary: true,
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
    final gloss = RecognitionGloss.fromResult(token);
    final theme = Theme.of(context).textTheme;
    final hanzi = token['hanzi'] as String;
    final colors = context.hanyu;
    final compact = hanzi.runes.length <= 2;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          if (compact) ...[
            Container(
              width: 64,
              constraints: const BoxConstraints(minHeight: 60),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.soft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                hanzi,
                textAlign: TextAlign.center,
                style: theme.headlineSmall?.copyWith(
                  fontSize: hanzi.runes.length == 1 ? 30 : 23,
                  color: colors.heading,
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!compact) Text(hanzi, style: theme.titleLarge),
                if (gloss.pinyin.isNotEmpty)
                  Text(
                    gloss.pinyin,
                    style: theme.bodyMedium?.copyWith(
                      color: colors.interactive,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                Text(
                  gloss.meaning,
                  style: theme.bodyLarge?.copyWith(color: colors.ink),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, maxWidth: 94),
            child: Semantics(
              container: true,
              label: 'Bộ ôn · $hanzi',
              child: OutlinedButtonTheme(
                data: OutlinedButtonThemeData(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(64, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    foregroundColor: colors.interactive,
                    side: BorderSide(color: colors.control),
                  ),
                ),
                child: _saveButton(token, gloss),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _saveButton(Json token, RecognitionGloss gloss) {
    if (saved || token['saved_item_id'] != null) {
      return Icon(
        Icons.bookmark_rounded,
        color: context.hanyu.interactive,
        semanticLabel: 'Đã lưu',
      );
    }
    if (token['entry_id'] is String) {
      return OnlineAction(
        label: 'Lưu',
        secondary: true,
        intent: 'ocr-save:${token['id']}',
        submit: (key) async {
          await widget.api.write('/v1/learning-items', key, {
            'source': {'kind': 'canonical', 'entry_id': token['entry_id']},
          });
          if (mounted) setState(() => saved = true);
        },
      );
    }
    if (widget.revisionId != null) {
      return OnlineAction(
        label: 'Lưu riêng',
        secondary: true,
        intent: 'ocr-personal:${token['id']}',
        submit: (key) async {
          await widget.api.write('/v1/learning-items', key, {
            'source': {
              'kind': 'personal_new',
              'personal': {
                'hanzi': token['hanzi'],
                'pinyin': gloss.pinyin.isEmpty ? null : gloss.pinyin,
                'vietnamese': gloss.sample
                    ? gloss.meaning
                    : token['vietnamese'],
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
      );
    }
    return const SizedBox.shrink();
  }
}
