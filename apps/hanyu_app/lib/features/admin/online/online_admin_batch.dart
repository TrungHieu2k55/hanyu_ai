part of 'online_admin.dart';

class _BatchDialog extends StatefulWidget {
  const _BatchDialog({
    required this.api,
    required this.kind,
    required this.path,
    required this.filters,
  });
  final LearnerApi api;
  final String kind;
  final String path;
  final Map<String, String> filters;

  @override
  State<_BatchDialog> createState() => _BatchDialogState();
}

class _BatchDialogState extends State<_BatchDialog> {
  static const _labels = {
    'in_review': 'Gửi duyệt',
    'published': 'Công bố',
    'withdrawn': 'Thu hồi',
  };
  static const _expected = {
    'in_review': 'draft',
    'published': 'in_review',
    'withdrawn': 'published',
  };
  // Small enough for one transaction to finish within the client timeout.
  static const _chunk = 10;

  final rows = <Json>[];
  final selected = <String>{};
  final results = <String, String>{};
  final keys = <String, String>{};
  late String target = widget.filters['status'] == 'in_review'
      ? 'published'
      : 'in_review';
  String? next, problem;
  bool loading = false;
  bool busy = false;
  int ticket = 0;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load({bool more = false}) async {
    final current = ++ticket;
    setState(() {
      loading = true;
      problem = null;
      if (!more) {
        rows.clear();
        next = null;
      }
    });
    try {
      final data = await widget.api.get(
        widget.path,
        query: {
          'limit': '100',
          'q': ?widget.filters['q'],
          'hsk_level': ?widget.filters['hsk_level'],
          // A live version may have a newer draft, so withdrawals are not
          // narrowed by the latest status.
          if (target != 'withdrawn') 'status': _expected[target]!,
          'cursor': ?(more ? next : null),
        },
      );
      if (!mounted || current != ticket) return;
      setState(() {
        rows.addAll(jsonRows(data));
        next = data['next_cursor'] as String?;
      });
    } catch (error) {
      if (mounted && current == ticket) {
        setState(() => problem = onlineError(error));
      }
    } finally {
      if (mounted && current == ticket) setState(() => loading = false);
    }
  }

  Map<String, (Json, int?)> get eligible => {
    for (final row in rows)
      if (_batchRevision(row, target) case (final id, final version))
        id: (row, version),
  };

  Future<void> _one(String id) async {
    try {
      await widget.api.write(
        '/v1/admin/content/${widget.kind}/revisions/$id/transitions',
        keys.putIfAbsent(id, () => const Uuid().v4()),
        {'target_status': target, 'expected_status': _expected[target]},
      );
      results[id] = 'Thành công';
    } on LearnerApiError catch (error) {
      results[id] = error.message;
    } catch (_) {
      results[id] = 'Chưa xác nhận được kết quả. Hãy tải lại danh sách.';
    }
  }

  Future<void> _many(List<String> ids) async {
    if (ids.length == 1) return _one(ids.single);
    try {
      await widget.api.write(
        '/v1/admin/content/bulk-transitions',
        const Uuid().v4(),
        {
          'items': [
            for (final id in ids) {'kind': widget.kind, 'revision_id': id},
          ],
          'expected_status': _expected[target],
          'target_status': target,
        },
      );
      for (final id in ids) {
        results[id] = 'Thành công';
      }
    } on LearnerApiError catch (error) {
      if (error.retryable) {
        for (final id in ids) {
          results[id] = error.message;
        }
        return;
      }
      // The server rejected and rolled back the group. Find the invalid items
      // without holding back the others.
      for (final id in ids) {
        await _one(id);
        if (mounted) setState(() {});
      }
    } catch (_) {
      for (final id in ids) {
        results[id] = 'Chưa xác nhận được kết quả. Hãy tải lại danh sách.';
      }
    }
  }

  Future<void> apply() async {
    final label = _labels[target]!;
    final chosen = {
      for (final entry in eligible.entries)
        if (selected.contains(entry.key)) entry.key: entry.value,
    };
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('$label ${chosen.length} mục?'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (target != 'in_review')
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  target == 'published'
                      ? 'Người học sẽ thấy các phiên bản này ngay sau khi công bố.'
                      : 'Người học sẽ không còn thấy các phiên bản này.',
                ),
              ),
            for (final (row, version) in chosen.values.take(10))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  _itemTitle(row) + (version == null ? '' : ' · v$version'),
                ),
              ),
            if (chosen.length > 10) Text('và ${chosen.length - 10} mục khác'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => busy = true);
    final ids = chosen.keys.toList();
    for (var start = 0; start < ids.length; start += _chunk) {
      await _many(ids.skip(start).take(_chunk).toList());
      if (!mounted) return;
      setState(() {});
    }
    setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final items = eligible;
    final locked = busy || loading || results.isNotEmpty;
    final succeeded = results.values.where((v) => v == 'Thành công').length;
    final all = items.isNotEmpty && items.keys.every(selected.contains);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: const Text('Xử lý nhiều mục'),
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownMenu<String>(
                label: const Text('Thao tác'),
                initialSelection: target,
                enabled: !locked,
                onSelected: (value) {
                  if (value == null || value == target) return;
                  target = value;
                  selected.clear();
                  keys.clear();
                  unawaited(load());
                },
                dropdownMenuEntries: [
                  for (final entry in _labels.entries)
                    DropdownMenuEntry(value: entry.key, label: entry.value),
                ],
              ),
              const SizedBox(height: 12),
              if (results.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    busy
                        ? 'Đã xử lý ${results.length}/${selected.length} mục.'
                        : 'Thành công $succeeded/${results.length} mục.',
                  ),
                )
              else if (items.isNotEmpty)
                CheckboxListTile(
                  title: Text('Chọn tất cả ${items.length} mục đã tải'),
                  value: all
                      ? true
                      : selected.isEmpty
                      ? false
                      : null,
                  tristate: true,
                  onChanged: locked
                      ? null
                      : (_) => setState(
                          () => all
                              ? selected.clear()
                              : selected.addAll(items.keys),
                        ),
                )
              else if (!loading && problem == null)
                const Text('Không có mục phù hợp với thao tác và bộ lọc này.'),
              if (items.isNotEmpty) const Divider(height: 1),
              for (final entry in items.entries)
                CheckboxListTile(
                  title: Text(_itemTitle(entry.value.$1)),
                  subtitle: Text(
                    [
                      if (entry.value.$2 case final int version) 'v$version',
                      ?results[entry.key],
                    ].join(' · '),
                  ),
                  value: selected.contains(entry.key),
                  onChanged: locked
                      ? null
                      : (enabled) => setState(
                          () => enabled == true
                              ? selected.add(entry.key)
                              : selected.remove(entry.key),
                        ),
                ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: 'Đang tải',
                    ),
                  ),
                ),
              if (problem case final String message) ...[
                Semantics(liveRegion: true, child: Text(message)),
                TextButton(
                  onPressed: () => load(more: rows.isNotEmpty),
                  child: const Text('Thử lại'),
                ),
              ] else if (next != null && !locked)
                TextButton(
                  onPressed: () => load(more: true),
                  child: const Text('Tải thêm mục'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: locked || selected.isEmpty ? null : apply,
            child: Text(busy ? 'Đang xử lý' : 'Áp dụng'),
          ),
        ],
      ),
    );
  }
}
