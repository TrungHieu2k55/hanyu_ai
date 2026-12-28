import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/hanzi_focus.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../../shared/widgets/status_panel.dart';

/// The learner's own word sets.
class OnlineDecks extends StatefulWidget {
  const OnlineDecks({super.key, required this.api, required this.soundEnabled});
  final LearnerApi api;
  final bool soundEnabled;

  @override
  State<OnlineDecks> createState() => _OnlineDecksState();
}

class _OnlineDecksState extends State<OnlineDecks> {
  final name = TextEditingController();
  String newId = const Uuid().v4();

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnlineResource(
    () => widget.api.get('/v1/study/decks'),
    (data, reload) {
      final decks = jsonRows(data);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Tên bộ từ mới'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                OnlineAction(
                  label: 'Tạo bộ từ',
                  intent: '$newId:${name.text}',
                  enabled: name.text.trim().isNotEmpty,
                  submit: (key) async {
                    await widget.api.write('/v1/study/decks/$newId', key, {
                      'name': name.text.trim(),
                    }, method: 'PUT');
                    if (mounted) {
                      name.clear();
                      newId = const Uuid().v4();
                      reload();
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (decks.isEmpty)
            const StatusPanel(
              icon: Icons.folder_open_rounded,
              title: 'Chưa có bộ từ nào',
              message: 'Tạo một bộ, rồi thêm các từ đã lưu để ôn riêng.',
            )
          else
            const SectionTitle('Các bộ đã tạo'),
          for (final row in decks)
            LearnerTile(
              leading: const ToneIcon(Icons.folder_rounded),
              title: row['name'] as String,
              onTap: () async {
                await openOnlinePage(
                  context,
                  'Bộ từ',
                  _Deck(
                    api: widget.api,
                    id: row['id'] as String,
                    soundEnabled: widget.soundEnabled,
                  ),
                );
                if (mounted) reload();
              },
            ),
        ],
      );
    },
  );
}

/// Every saved word still being reviewed. The server sends 100 at a time.
Future<List<Json>> _savedWords(LearnerApi api) async {
  final words = <Json>[];
  String? cursor;
  do {
    final page = await api.get(
      '/v1/learning-items',
      query: {'status': 'active', 'limit': '100', 'cursor': ?cursor},
    );
    words.addAll(jsonRows(page));
    cursor = page['next_cursor'] as String?;
  } while (cursor != null);
  return words;
}

class _Deck extends StatelessWidget {
  const _Deck({
    required this.api,
    required this.id,
    required this.soundEnabled,
  });
  final LearnerApi api;
  final String id;
  final bool soundEnabled;
  String get path => '/v1/study/decks/$id';

  @override
  Widget build(BuildContext context) => OnlineResource(
    () async {
      final (deck, saved) = await (api.get(path), _savedWords(api)).wait;
      return {...deck, 'saved': saved};
    },
    (deck, reload) {
      final saved = jsonRows(deck, 'saved');
      final ids = {for (final item in jsonRows(deck)) item['item_id']};
      final words = [
        for (final word in saved)
          if (ids.contains(word['id'])) word,
      ];
      Future<void> open(String title, Widget page) async {
        await openOnlinePage(context, title, page);
        reload();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LearnerHero(
            glyph: '词',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  deck['name'] as String,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(color: onBrand, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '${words.length} từ',
                  style: const TextStyle(color: onBrandMuted),
                ),
                if (words.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: onBrand,
                      foregroundColor: brandTeal,
                    ),
                    onPressed: () => openOnlinePage(
                      context,
                      deck['name'] as String,
                      _DeckCards(words: words, soundEnabled: soundEnabled),
                    ),
                    child: const Text('Ôn bộ này'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          LearnerTile(
            leading: const ToneIcon(
              Icons.playlist_add_rounded,
              tone: HanyuTone.green,
            ),
            title: 'Thêm hoặc bớt từ',
            onTap: () => open(
              'Chọn từ cho bộ',
              _DeckWords(api: api, path: path, saved: saved, chosen: ids),
            ),
          ),
          LearnerTile(
            leading: const ToneIcon(Icons.edit_rounded, tone: HanyuTone.indigo),
            title: 'Đổi tên bộ',
            onTap: () => open(
              'Đổi tên bộ',
              _DeckName(api: api, path: path, name: deck['name'] as String),
            ),
          ),
          if (words.isNotEmpty) ...[
            const SizedBox(height: 16),
            LearnerGroup(
              title: 'Từ trong bộ',
              children: [for (final word in words) _WordRow(word)],
            ),
          ],
          const SizedBox(height: 20),
          OnlineAction(
            label: 'Xóa bộ từ',
            secondary: true,
            intent: 'delete:$id',
            submit: (key) async {
              if (!await confirmOnline(
                context,
                'Xóa bộ từ?',
                'Các từ đã lưu vẫn có trong bộ ôn.',
              )) {
                return;
              }
              await api.change('DELETE', path, key);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      );
    },
  );
}

class _WordRow extends StatelessWidget {
  const _WordRow(this.word);
  final Json word;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(_wordTitle(word)),
    subtitle: Text(word['vietnamese'] as String? ?? 'Chưa có nghĩa Việt'),
  );
}

String _wordTitle(Json word) => [word['hanzi'], ?word['pinyin']].join(' · ');

class _DeckName extends StatefulWidget {
  const _DeckName({required this.api, required this.path, required this.name});
  final LearnerApi api;
  final String path, name;

  @override
  State<_DeckName> createState() => _DeckNameState();
}

class _DeckNameState extends State<_DeckName> {
  late final name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: name,
        maxLength: 80,
        decoration: const InputDecoration(labelText: 'Tên bộ từ'),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 8),
      OnlineAction(
        label: 'Lưu tên',
        intent: name.text,
        enabled: name.text.trim().isNotEmpty,
        submit: (key) async {
          await widget.api.write(widget.path, key, {
            'name': name.text.trim(),
          }, method: 'PUT');
          if (context.mounted) Navigator.pop(context);
        },
      ),
    ],
  );
}

/// Ticks words in and out of a set. Each tick is saved at once.
class _DeckWords extends StatefulWidget {
  const _DeckWords({
    required this.api,
    required this.path,
    required this.saved,
    required this.chosen,
  });
  final LearnerApi api;
  final String path;
  final List<Json> saved;
  final Set<Object?> chosen;

  @override
  State<_DeckWords> createState() => _DeckWordsState();
}

class _DeckWordsState extends State<_DeckWords> {
  late final chosen = {...widget.chosen};
  final saving = <Object?>{};

  Future<void> _change(Object? id, bool add) async {
    setState(() => saving.add(id));
    try {
      await widget.api.change(
        add ? 'PUT' : 'DELETE',
        '${widget.path}/items/$id',
        const Uuid().v4(),
      );
      if (mounted) setState(() => add ? chosen.add(id) : chosen.remove(id));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(onlineError(error))));
      }
    } finally {
      if (mounted) setState(() => saving.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) => widget.saved.isEmpty
      ? const StatusPanel(
          icon: Icons.bookmark_add_outlined,
          title: 'Chưa có từ đã lưu',
          message: 'Tra từ và lưu vào bộ ôn trước, rồi quay lại đây để chọn.',
        )
      : LearnerGroup(
          title: 'Đã chọn ${chosen.length} từ',
          children: [
            for (final word in widget.saved)
              CheckboxListTile(
                title: Text(_wordTitle(word)),
                subtitle: Text(
                  word['vietnamese'] as String? ?? 'Chưa có nghĩa Việt',
                ),
                value: chosen.contains(word['id']),
                onChanged: saving.contains(word['id'])
                    ? null
                    : (value) => _change(word['id'], value ?? false),
              ),
          ],
        );
}

/// Free practice with one set. It never moves the scheduled review dates.
class _DeckCards extends StatefulWidget {
  const _DeckCards({required this.words, required this.soundEnabled});
  final List<Json> words;
  final bool soundEnabled;

  @override
  State<_DeckCards> createState() => _DeckCardsState();
}

class _DeckCardsState extends State<_DeckCards> {
  late var queue = _shuffled();
  bool revealed = false;

  List<Json> _shuffled() => [...widget.words]..shuffle();

  void _answer(bool remembered) => setState(() {
    final card = queue.removeAt(0);
    if (!remembered) queue.add(card);
    revealed = false;
  });

  @override
  Widget build(BuildContext context) {
    if (queue.isEmpty) {
      return StatusPanel(
        highlighted: true,
        icon: Icons.task_alt,
        title: 'Đã nhớ hết ${widget.words.length} từ',
        message: 'Ôn lại lúc nào cũng được.',
        actionLabel: 'Ôn lại từ đầu',
        onAction: () => setState(() => queue = _shuffled()),
      );
    }
    final word = queue.first;
    final done = widget.words.length - queue.length;
    final theme = Theme.of(context).textTheme;
    final muted = context.hanyu.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Đã nhớ $done/${widget.words.length} từ',
          style: theme.titleMedium,
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: done / widget.words.length),
        const SizedBox(height: 16),
        LearnerSurface(
          color: revealed ? context.hanyu.soft : context.hanyu.brandPanel,
          child: Column(
            children: [
              HanziFocus(word['hanzi'] as String, dark: !revealed),
              if (revealed) ...[
                const SizedBox(height: 8),
                if (word['pinyin'] case final String pinyin)
                  Text(pinyin, style: theme.titleMedium),
                Text(
                  word['vietnamese'] as String? ?? 'Chưa có nghĩa Việt',
                  textAlign: TextAlign.center,
                  style: theme.titleMedium,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        PronunciationButton(
          hanzi: word['hanzi'] as String,
          soundEnabled: widget.soundEnabled,
          label: 'Nghe phát âm',
          soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
        ),
        const SizedBox(height: 12),
        if (!revealed)
          FilledButton(
            onPressed: () => setState(() => revealed = true),
            child: const Text('Lật thẻ'),
          )
        else
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _answer(false),
                  child: const Text('Chưa nhớ'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => _answer(true),
                  child: const Text('Đã nhớ'),
                ),
              ),
            ],
          ),
        const SizedBox(height: 12),
        Text(
          'Từ chưa nhớ sẽ quay lại cuối lượt. Lượt này không đổi lịch ôn.',
          style: theme.bodyMedium?.copyWith(color: muted),
        ),
      ],
    );
  }
}
