part of 'online_ocr.dart';

String _scanTime(Object? value) {
  final dt = DateTime.tryParse('$value')?.toLocal();
  if (dt == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(dt.hour)}:${two(dt.minute)}';
}

/// Dates use the learner's time zone, including the day before midnight.
String _dayLabel(DateTime? date, DateTime now) {
  if (date == null) return 'Chưa rõ ngày';
  if (DateUtils.isSameDay(date, now)) return 'Hôm nay';
  if (DateUtils.isSameDay(date, DateTime(now.year, now.month, now.day - 1))) {
    return 'Hôm qua';
  }
  return '${date.day} tháng ${date.month}, ${date.year}';
}

class _ScanTools extends StatelessWidget {
  const _ScanTools(this.pick);
  final ValueChanged<bool> pick;

  @override
  Widget build(BuildContext context) {
    final palette = context.hanyu;
    final text = Theme.of(context).textTheme;
    return LearnerSurface(
      color: palette.brandPanel,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .13),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.document_scanner_outlined,
                  color: Colors.white,
                  size: 25,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Đọc ảnh mới',
                  style: text.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (_, box) {
              final stacked =
                  box.maxWidth < 260 ||
                  MediaQuery.textScalerOf(context).scale(14) > 16;
              final width = stacked ? box.maxWidth : (box.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: width,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: brandTeal,
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () => pick(true),
                      icon: const Icon(Icons.photo_camera_outlined, size: 19),
                      label: const Text('Chụp ảnh'),
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: onBrandMuted),
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () => pick(false),
                      icon: const Icon(Icons.image_outlined, size: 19),
                      label: const Text('Chọn ảnh'),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ScanPreview extends StatelessWidget {
  const _ScanPreview({
    required this.scan,
    required this.time,
    required this.onTap,
  });
  final Json scan;
  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final type = Theme.of(context).textTheme;
    final preview = (scan['text_preview'] as String?)?.trim() ?? '';
    final completed = scan['status'] == 'completed';
    final failed = scan['status'] == 'failed';
    final gloss = completed ? RecognitionGloss.forText(preview) : null;
    final statusColor = failed
        ? colors.danger
        : completed
        ? colors.interactive
        : colors.muted;
    final statusIcon = failed
        ? Icons.error_outline_rounded
        : completed
        ? Icons.check_circle_outline_rounded
        : Icons.schedule_rounded;
    final status = failed ? 'Chưa đọc được' : _status(scan['status']);
    final compact = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.border),
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (!compact) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: failed ? colors.dangerSurface : colors.soft,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        failed
                            ? Icons.broken_image_outlined
                            : Icons.image_outlined,
                        size: 23,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          preview.isNotEmpty
                              ? preview
                              : completed
                              ? 'Ảnh chưa có chữ'
                              : 'Ảnh đã gửi',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: type.titleLarge?.copyWith(
                            fontSize: preview.isEmpty
                                ? 17
                                : preview.runes.length > 9
                                ? 21
                                : 27,
                            fontWeight: FontWeight.w600,
                            color: colors.heading,
                            height: 1.35,
                          ),
                        ),
                        if (gloss != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            gloss.pinyin,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.bodyMedium?.copyWith(
                              color: colors.interactive,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            gloss.meaning,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.bodyLarge?.copyWith(color: colors.ink),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.muted,
                    size: 22,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: colors.border),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 5,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(statusIcon, size: 16, color: statusColor),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          status,
                          style: type.labelMedium?.copyWith(color: statusColor),
                        ),
                      ),
                    ],
                  ),
                  if (time.isNotEmpty)
                    Text(
                      time,
                      style: type.bodyMedium?.copyWith(color: colors.muted),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanHistory extends StatefulWidget {
  final bool soundEnabled;
  final ValueChanged<bool>? onPick;
  const _ScanHistory({
    required this.soundEnabled,
    required this.api,
    this.onPick,
  });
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
  Future<void> openScan(Json item) async {
    await openOnlinePage(
      context,
      'Kết quả đọc chữ',
      _Scan(
        api: widget.api,
        soundEnabled: widget.soundEnabled,
        id: item['id'] as String,
      ),
    );
    if (mounted) next(cursor);
  }

  @override
  Widget build(BuildContext context) => OnlineData(
    future: page,
    retry: () => next(cursor),
    content: (data) {
      final now = DateTime.now();
      final sections = <String, List<Json>>{};
      for (final item in jsonRows(data)) {
        final dt = DateTime.tryParse('${item['created_at']}')?.toLocal();
        final label = _dayLabel(dt, now);
        (sections[label] ??= []).add(item);
      }
      final palette = context.hanyu;
      final type = Theme.of(context).textTheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.onPick case final pick?)
            _ScanTools((camera) {
              Navigator.pop(context);
              pick(camera);
            }),
          if (sections.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 8),
              child: Column(
                children: [
                  Icon(
                    Icons.photo_library_outlined,
                    size: 42,
                    color: palette.interactive,
                  ),
                  const SizedBox(height: 12),
                  Text('Chưa có ảnh đã gửi.', style: type.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'Khi bạn đọc chữ từ ảnh, kết quả sẽ xuất hiện ở đây.',
                    textAlign: TextAlign.center,
                    style: type.bodyMedium?.copyWith(color: palette.muted),
                  ),
                ],
              ),
            ),
          for (final entry in sections.entries) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.key,
                    style: type.titleMedium?.copyWith(
                      color: palette.heading,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${entry.value.length} ảnh',
                  style: type.bodyMedium?.copyWith(color: palette.muted),
                ),
              ],
            ),
            for (final scan in entry.value) ...[
              const SizedBox(height: 10),
              _ScanPreview(
                scan: scan,
                time: _scanTime(scan['created_at']),
                onTap: () => openScan(scan),
              ),
            ],
          ],
          if (cursor != null || data['next_cursor'] != null) ...[
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 8,
              children: [
                if (cursor != null)
                  TextButton(
                    onPressed: next,
                    child: const Text('Về trang đầu'),
                  ),
                if (data['next_cursor'] case final String value)
                  OutlinedButton(
                    onPressed: () => next(value),
                    child: const Text('Trang tiếp'),
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );
}
