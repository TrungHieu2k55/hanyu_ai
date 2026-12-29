import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';

/// The word behind an ID, so nobody has to read the ID itself.
class AdminWordName extends StatefulWidget {
  const AdminWordName({required this.api, required this.entryId, super.key});
  final LearnerApi? api;
  final String entryId;

  @override
  State<AdminWordName> createState() => _AdminWordNameState();
}

class _AdminWordNameState extends State<AdminWordName> {
  late final Future<String>? name = widget.api
      ?.get('/v1/admin/vocabulary/${widget.entryId}')
      .then(
        (word) =>
            "${word['hanzi']} · ${(word['content'] as Json)['vietnamese']}",
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: name,
    builder: (context, snapshot) => Text(
      snapshot.data ??
          (snapshot.hasError || name == null
              ? 'Chưa tải được tên từ'
              : 'Đang tải…'),
    ),
  );
}

/// Finds published words by level and text.
class AdminWordSearch extends StatefulWidget {
  const AdminWordSearch({
    required this.api,
    required this.level,
    required this.canAdd,
    required this.onAdd,
    super.key,
  });
  final LearnerApi api;
  final int level;
  final bool Function(String entryId) canAdd;
  final ValueChanged<Json> onAdd;

  @override
  State<AdminWordSearch> createState() => _AdminWordSearchState();
}

class _AdminWordSearchState extends State<AdminWordSearch> {
  final search = TextEditingController();
  late int level = widget.level;
  Future<Json>? results;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _search() => setState(() {
    results = widget.api.get(
      '/v1/admin/path-words',
      query: {'hsk_level': '$level', 'q': search.text.trim(), 'limit': '30'},
    );
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButtonFormField<int>(
        initialValue: level,
        decoration: const InputDecoration(labelText: 'Tìm trong cấp'),
        items: [
          for (var i = 1; i <= 6; i++)
            DropdownMenuItem(value: i, child: Text('HSK $i')),
        ],
        onChanged: (value) => setState(() {
          level = value!;
          results = null;
        }),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: search,
        decoration: const InputDecoration(labelText: 'Tìm từ đã công bố'),
        onChanged: (_) {
          if (results != null) setState(() => results = null);
        },
        onSubmitted: (_) => _search(),
      ),
      TextButton(onPressed: _search, child: const Text('Tìm từ')),
      if (results != null)
        OnlineData(
          future: results!,
          retry: _search,
          content: (result) {
            final words = jsonRows(result);
            if (words.isEmpty) {
              return const Text('Không có từ đã công bố nào khớp.');
            }
            return Column(
              children: [
                for (final word in words)
                  ListTile(
                    title: Text(word['hanzi'] as String),
                    subtitle: Text(word['vietnamese'] as String),
                    trailing: IconButton(
                      tooltip: 'Thêm liên kết',
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: widget.canAdd(word['entry_id'] as String)
                          ? () => widget.onAdd(word)
                          : null,
                    ),
                  ),
              ],
            );
          },
        ),
    ],
  );
}

/// The words a conversation practises, picked by name.
class AdminScenarioWords extends StatefulWidget {
  const AdminScenarioWords({
    required this.api,
    required this.level,
    required this.entryIds,
    required this.onChanged,
    super.key,
  });
  final LearnerApi? api;
  final int level;
  final List<String> entryIds;
  final ValueChanged<List<String>> onChanged;

  @override
  State<AdminScenarioWords> createState() => _AdminScenarioWordsState();
}

class _AdminScenarioWordsState extends State<AdminScenarioWords> {
  final names = <String, String>{};

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Từ vựng trong hội thoại'),
    subtitle: Text(
      widget.entryIds.isEmpty
          ? 'Chưa chọn từ nào'
          : '${widget.entryIds.length} từ',
    ),
    children: [
      for (final id in widget.entryIds)
        ListTile(
          key: ValueKey(id),
          title: switch (names[id]) {
            final String name => Text(name),
            null => AdminWordName(api: widget.api, entryId: id),
          },
          trailing: IconButton(
            tooltip: 'Bỏ liên kết',
            icon: const Icon(Icons.close),
            onPressed: () => widget.onChanged(
              widget.entryIds.where((item) => item != id).toList(),
            ),
          ),
        ),
      if (widget.api case final LearnerApi api)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: AdminWordSearch(
            api: api,
            level: widget.level,
            canAdd: (id) => !widget.entryIds.contains(id),
            onAdd: (word) {
              final id = word['entry_id'] as String;
              names[id] = "${word['hanzi']} · ${word['vietnamese']}";
              widget.onChanged([...widget.entryIds, id]);
            },
          ),
        ),
    ],
  );
}
