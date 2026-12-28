import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../core/utils/search_normalizer.dart';
import '../../../shared/online/online_learner_menu.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../../shared/widgets/status_panel.dart';
import '../../exam/online/offline_attempt_queue.dart';
import '../../exam/online/online_exam_mistakes.dart';
import '../../practice/domain/local_practice.dart';
import '../../practice/presentation/recording_controls.dart';
import '../../vocabulary/online/online_saved_words.dart';
import '../../vocabulary_path/presentation/lesson_mistake_book.dart';

import 'online_reminder_notifications.dart';

const _lessonTypes = {
  'pinyin': 'Pinyin và thanh điệu',
  'radical': 'Bộ thủ',
  'grammar': 'Ngữ pháp',
  'sentence_order': 'Ghép câu',
  'pronunciation': 'Luyện nói',
  'dictation': 'Chính tả',
};

ToneIcon _lessonIcon(Object? kind) => switch (kind) {
  'pinyin' => const ToneIcon(Icons.graphic_eq_rounded, tone: HanyuTone.rose),
  'radical' => const ToneIcon(Icons.extension_rounded, tone: HanyuTone.amber),
  'sentence_order' => const ToneIcon(
    Icons.reorder_rounded,
    tone: HanyuTone.green,
  ),
  'pronunciation' => const ToneIcon(Icons.mic_rounded, tone: HanyuTone.rose),
  'dictation' => const ToneIcon(Icons.hearing_rounded, tone: HanyuTone.indigo),
  _ => const ToneIcon(Icons.menu_book_rounded),
};

String _studySoundKey(String userId) => 'hanyu.online.$userId.study.sound';

Future<void> rememberStudySound(String userId, bool enabled) async {
  try {
    await SharedPreferencesAsync().setBool(_studySoundKey(userId), enabled);
  } catch (_) {
    // The online profile remains usable if device storage is unavailable.
  }
}

class OnlineStudy extends StatelessWidget {
  const OnlineStudy({
    super.key,
    required this.api,
    required this.userId,
    required this.soundEnabled,
  });
  final LearnerApi api;
  final String userId;
  final bool soundEnabled;

  @override
  Widget build(BuildContext context) {
    const lessonTitle = 'Danh mục bài học';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerHero(
          glyph: '书',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            lessonTitle,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: onBrand,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Chọn bài theo cấp HSK hoặc dạng luyện tập.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: onBrandMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: onBrand,
                  foregroundColor: brandTeal,
                ),
                onPressed: () => openOnlinePage(
                  context,
                  lessonTitle,
                  OnlineLessonCatalog(api: api, soundEnabled: soundEnabled),
                ),
                child: const Text('Xem bài học'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        LearnerSplit(
          main: OnlineLearnerMenu(
            title: 'Ôn lại và tra cứu',
            items: [
              (
                const ToneIcon(Icons.rate_review_rounded, tone: HanyuTone.rose),
                'Sổ lỗi cá nhân',
                'Luyện lại câu sai trong bài học và đề thi',
                OnlineStudyMistakes(api: api, soundEnabled: soundEnabled),
              ),
              (
                const ToneIcon(Icons.bookmarks_rounded, tone: HanyuTone.teal),
                'Bộ từ của tôi',
                'Mở bộ từ đã lưu để học lại',
                _Decks(api: api),
              ),
              (
                const ToneIcon(Icons.history_rounded, tone: HanyuTone.indigo),
                'Lịch sử tra từ',
                'Tìm lại những từ đã tra',
                _Lookups(api: api),
              ),
            ],
          ),
          aside: OnlineLearnerMenu(
            title: 'Duy trì việc học',
            items: [
              (
                const ToneIcon(
                  Icons.emoji_events_rounded,
                  tone: HanyuTone.amber,
                ),
                'Thử thách và huy hiệu',
                'Xem mục tiêu hôm nay và thành tích',
                _StudyGoals(api: api),
              ),
              (
                const ToneIcon(
                  Icons.notifications_rounded,
                  tone: HanyuTone.rose,
                ),
                'Nhắc lịch học',
                'Chọn giờ nhận nhắc nhở',
                OnlineResource(
                  () => api.get('/v1/study/reminder'),
                  (data, _) => _Reminder(api: api, data: data),
                ),
              ),
              (
                const ToneIcon(Icons.download_rounded, tone: HanyuTone.green),
                'Gói bài học offline',
                'Tải bài để học khi mất mạng',
                OnlineOffline(
                  api: api,
                  userId: userId,
                  soundEnabled: soundEnabled,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StudyGoals extends StatelessWidget {
  const _StudyGoals({required this.api});

  final LearnerApi api;

  @override
  Widget build(BuildContext context) => OnlineResource(
    () => api.get('/v1/study/goals'),
    (data, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerHero(
          glyph: '赢',
          child: Text(
            "Hôm nay: ${data['completed']}/${data['target']} hoạt động",
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(color: onBrand),
          ),
        ),
        const SizedBox(height: 20),
        const SectionTitle('Huy hiệu'),
        const SizedBox(height: 5),
        for (final badge in jsonRows(data, 'achievements'))
          LearnerTile(
            leading: badge['unlocked'] == true
                ? const ToneIcon(
                    Icons.emoji_events_rounded,
                    tone: HanyuTone.amber,
                  )
                : const ToneIcon(Icons.lock_outline_rounded),
            title: switch (badge['id']) {
              'first_lesson' => 'Bài học đầu tiên',
              'first_review' => 'Lượt ôn đầu tiên',
              _ =>
                badge['unlocked'] == true
                    ? 'Đã mở huy hiệu'
                    : 'Huy hiệu đang luyện',
            },
            subtitle: "${badge['progress']}/${badge['target']}",
          ),
      ],
    ),
  );
}

enum _MistakeView { all, words, exams }

class OnlineStudyMistakes extends StatefulWidget {
  const OnlineStudyMistakes({
    required this.api,
    required this.soundEnabled,
    super.key,
  });

  final LearnerApi api;
  final bool soundEnabled;

  @override
  State<OnlineStudyMistakes> createState() => _OnlineStudyMistakesState();
}

class _OnlineStudyMistakesState extends State<OnlineStudyMistakes> {
  _MistakeView view = _MistakeView.all;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const StatusPanel(
        icon: Icons.rate_review_outlined,
        highlighted: true,
        title: 'Ôn lại theo nguồn',
        message: 'Chọn lỗi luyện từ hoặc câu sai trong đề thi để làm lại.',
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final (value, label) in const [
            (_MistakeView.all, 'Tất cả'),
            (_MistakeView.words, 'Luyện từ'),
            (_MistakeView.exams, 'Đề thi'),
          ])
            ChoiceChip(
              label: Text(label),
              selected: view == value,
              onSelected: (_) => setState(() => view = value),
            ),
        ],
      ),
      const SizedBox(height: 16),
      if (view != _MistakeView.exams) ...[
        LearnerSurface(
          child: LessonMistakeBook(soundEnabled: widget.soundEnabled),
        ),
        const SizedBox(height: 16),
      ],
      OnlineResource(() => widget.api.get('/v1/study/mistakes'), (data, _) {
        final rows = jsonRows(data);
        final other = rows.where((row) => row['source'] != 'exam');
        final seen = <(Object?, Object?)>{};
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (view != _MistakeView.words)
              ExamMistakeEntries(api: widget.api, entries: rows),
            if (view != _MistakeView.exams && other.isNotEmpty) ...[
              const SizedBox(height: 16),
              OnlineLearnerMenu(
                title: 'Bài học và lượt ôn cần xem lại',
                items: [
                  for (final row in other)
                    if (seen.add((row['source'], row['reference'])))
                      _mistakeEntry(row),
                ],
              ),
            ],
          ],
        );
      }),
    ],
  );

  (Widget, String, String, Widget) _mistakeEntry(Json row) {
    final localDate = DateTime.tryParse('${row['happened_at']}')?.toLocal();
    final date = localDate == null
        ? 'Đã lưu trong tài khoản'
        : MaterialLocalizations.of(context).formatCompactDate(localDate);
    if (row['source'] == 'lesson') {
      final lessonId = row['reference'] as String;
      return (
        const Icon(Icons.assignment_outlined, size: 20),
        'Làm lại bài học',
        date,
        OnlineResource(
          () => widget.api.get('/v1/study/lessons/$lessonId'),
          (data, _) => _Lesson(
            api: widget.api,
            data: data,
            soundEnabled: widget.soundEnabled,
          ),
        ),
      );
    }
    return (
      const ToneIcon(Icons.bookmarks_rounded, tone: HanyuTone.teal),
      'Xem lại từ đã lưu',
      date,
      OnlineSavedWords(api: widget.api),
    );
  }
}

class OnlineLessonCatalog extends StatefulWidget {
  const OnlineLessonCatalog({
    super.key,
    required this.api,
    required this.soundEnabled,
  });
  final LearnerApi api;
  final bool soundEnabled;

  @override
  State<OnlineLessonCatalog> createState() => _LessonCatalogState();
}

class _LessonCatalogState extends State<OnlineLessonCatalog> {
  int level = 0;
  String kind = '';
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
    level = 0;
    kind = '';
    search.clear();
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.hanyu;
    final theme = Theme.of(context);
    final queryText = normalizeSearch(search.text.trim());
    final filtering = level != 0 || kind.isNotEmpty || queryText.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          color: palette.soft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Tìm bài để luyện', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  labelText: 'Tìm bài học',
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Xóa từ khóa',
                          onPressed: () => setState(search.clear),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                key: ValueKey(level),
                initialValue: level,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Cấp HSK'),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('Tất cả cấp')),
                  for (final level in [1, 2, 3])
                    DropdownMenuItem(value: level, child: Text('HSK $level')),
                ],
                onChanged: (value) => setState(() => level = value!),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(kind),
                initialValue: kind,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Dạng bài'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Tất cả dạng bài'),
                  ),
                  for (final entry in _lessonTypes.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) => setState(() => kind = value!),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        OnlineResource(
          () => widget.api.get(
            '/v1/study/lessons',
            query: {
              if (level != 0) 'level': '$level',
              if (kind.isNotEmpty) 'kind': kind,
            },
          ),
          (data, _) {
            final lessons = jsonRows(data).where((lesson) {
              final type = _lessonTypes[lesson['kind']] ?? '';
              return normalizeSearch('${lesson['title']} $type')
                  .contains(queryText);
            }).toList();
            if (lessons.isEmpty) {
              return StatusPanel(
                icon: Icons.menu_book_outlined,
                title: filtering
                    ? 'Chưa có bài học phù hợp với bộ lọc.'
                    : 'Chưa có bài học được công bố',
                message: filtering ? 'Thử đổi từ khóa, cấp HSK hoặc dạng bài.' : 'Các bài luyện theo kỹ năng sẽ xuất hiện ở đây khi được công bố.',
                actionLabel: filtering ? 'Xóa bộ lọc' : null,
                onAction: filtering ? _reset : null,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${lessons.length} bài học',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final lesson in lessons)
                  Padding(
                    padding: EdgeInsets.zero,
                    child: LearnerTile(
                      leading: _lessonIcon(lesson['kind']),
                      title: lesson['title'] as String,
                      subtitle:
                          "HSK ${lesson['hsk_level']} · ${_lessonTypes[lesson['kind']] ?? lesson['kind']}",
                      onTap: () => openOnlineLesson(
                        context,
                        api: widget.api,
                        lessonId: lesson['id'] as String,
                        title: lesson['title'] as String,
                        soundEnabled: widget.soundEnabled,
                      ),
                    ),
                  ),
              ],
            );
          },
          key: ValueKey((level, kind)),
        ),
      ],
    );
  }
}

Future<void> openOnlineLesson(
  BuildContext context, {
  required LearnerApi api,
  required String lessonId,
  required String title,
  required bool soundEnabled,
}) => openOnlinePage(
  context,
  title,
  OnlineResource(
    () => api.get('/v1/study/lessons/$lessonId'),
    (detail, _) => _Lesson(api: api, data: detail, soundEnabled: soundEnabled),
  ),
);

class _Lesson extends StatefulWidget {
  const _Lesson({
    required this.api,
    required this.data,
    required this.soundEnabled,
    this.enqueue,
  });
  final bool soundEnabled;
  final LearnerApi api;
  final Json data;
  final Future<void> Function(String, Json)? enqueue;
  @override
  State<_Lesson> createState() => _LessonState();
}

class _LessonState extends State<_Lesson> {
  final answer = TextEditingController();
  final sequence = <String>[];
  String? option;
  Json? result;
  LocalMediaInput? audio;
  bool recording = false;
  @override
  void dispose() {
    answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final kind = data['kind'];
    final exercise = data['exercise'] as Json;
    final options = exercise['options'] == null
        ? <Json>[]
        : jsonRows(exercise, 'options');
    final path = '/v1/study/lessons/${data['id']}';
    final submission = kind == 'sentence_order'
        ? (sequence.length == options.length && sequence.isNotEmpty
              ? List.of(sequence)
              : null)
        : (options.isEmpty
              ? answer.text.trim().isEmpty
                    ? null
                    : answer.text.trim()
              : option);
    final recorded = audio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          data['title'] as String,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        Text(data['explanation'] as String),
        const SizedBox(height: 12),
        Text(
          exercise['prompt'] as String,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (exercise['reference_text'] case final String reference)
          Text(reference),
        if (exercise['reference_pinyin'] case final String pinyin) Text(pinyin),
        if (['pinyin', 'pronunciation', 'dictation'].contains(kind))
          if (widget.enqueue == null && (kind != 'pinyin' || options.isEmpty))
            OnlineAudio(
              label: 'Nghe bài học',
              load: (key) async =>
                  (await widget.api.write('$path/audio', key, {
                        'revision': data['revision'],
                      }))['url']
                      as String,
            )
          else if (widget.enqueue != null && exercise['audio_text'] is String)
            PronunciationButton(
              hanzi: exercise['audio_text'] as String,
              soundEnabled: widget.soundEnabled,
              soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
              label: 'Nghe bài học',
            ),
        if (kind == 'pronunciation' && widget.enqueue == null) ...[
          RecordingControls(
            onRecording: (value) => setState(() => recording = value),
            onRecorded: (value) => setState(() => audio = value),
          ),
          if (recorded != null && !recording)
            OnlineAction(
              label: 'Chép lời bản thu',
              intent: recorded.id,
              submit: (key) async {
                final reply = await widget.api.upload(
                  '$path/transcriptions',
                  key,
                  field: 'audio',
                  bytes: recorded.bytes,
                  mime: recorded.mime,
                  filename: 'speech.wav',
                  fields: {'revision': '${data['revision']}'},
                );
                if (mounted) {
                  setState(() => answer.text = reply['transcript'] as String);
                }
              },
            ),
        ],
        if (options.isEmpty)
          TextField(
            controller: answer,
            maxLines: 2,
            maxLength: 400,
            decoration: const InputDecoration(labelText: 'Câu trả lời'),
            onChanged: (_) => setState(() => result = null),
          )
        else ...[
          if (kind == 'sentence_order') ...[
            Text(
              sequence
                  .map(
                    (id) =>
                        options.firstWhere((row) => row['id'] == id)['text'],
                  )
                  .join(' '),
            ),
            TextButton(
              onPressed: sequence.isEmpty
                  ? null
                  : () => setState(() {
                      sequence.removeLast();
                      result = null;
                    }),
              child: const Text('Bỏ từ cuối'),
            ),
          ],
          for (final row in options)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChoiceChip(
                  label: Text(row['text'] as String),
                  selected: kind == 'sentence_order'
                      ? sequence.contains(row['id'])
                      : option == row['id'],
                  onSelected: (selected) => setState(() {
                    result = null;
                    if (kind == 'sentence_order') {
                      if (selected) {
                        sequence.add(row['id'] as String);
                      } else {
                        sequence.remove(row['id']);
                      }
                    } else {
                      option = selected ? row['id'] as String : null;
                    }
                  }),
                ),
                if (kind == 'pinyin' && widget.enqueue == null)
                  OnlineAudio(
                    key: ValueKey(row['id']),
                    label: 'Nghe ${row['text']}',
                    load: (key) async =>
                        (await widget.api.write('$path/audio', key, {
                              'revision': data['revision'],
                              'option_id': row['id'],
                            }))['url']
                            as String,
                  )
                else if (kind == 'pinyin' &&
                    widget.enqueue != null &&
                    (exercise['tone_audio'] as Json?)?[row['id']] is String)
                  PronunciationButton(
                    hanzi:
                        (exercise['tone_audio'] as Json)[row['id']] as String,
                    soundEnabled: widget.soundEnabled,
                    soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
                    label: 'Nghe ${row['text']}',
                  ),
              ],
            ),
        ],
        const SizedBox(height: 12),
        OnlineAction(
          label: widget.enqueue == null
              ? 'Nộp câu trả lời'
              : 'Lưu lượt học offline',
          intent:
              'lesson:${data['id']}:${data['revision']}:${jsonEncode(submission)}',
          enabled: submission != null && !recording && result == null,
          submit: (key) async {
            final payload = {
              'revision': data['revision'],
              'answer': submission,
            };
            final Json saved;
            if (widget.enqueue case final enqueue?) {
              await enqueue(key, payload);
              saved = {
                'feedback':
                    'Đã lưu trên thiết bị. Chờ đồng bộ để nhận kết quả.',
              };
            } else {
              saved = await widget.api.write('$path/attempts', key, payload);
            }
            if (mounted) setState(() => result = saved);
          },
        ),
        if (result case final Json saved) ...[
          if (saved['correct'] != null)
            Text(saved['correct'] == true ? 'Đúng' : 'Chưa đúng'),
          Text(saved['feedback'] as String),
        ],
      ],
    );
  }
}

class _Decks extends StatefulWidget {
  const _Decks({required this.api});
  final LearnerApi api;
  @override
  State<_Decks> createState() => _DecksState();
}

class _DecksState extends State<_Decks> {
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
    (data, reload) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: name,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Tên bộ từ mới'),
          onChanged: (_) => setState(() {}),
        ),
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
        for (final row in jsonRows(data))
          LearnerTile(
            leading: const ToneIcon(Icons.folder_rounded),
            title: row['name'] as String,
            onTap: () async {
              await openOnlinePage(
                context,
                row['name'] as String,
                _Deck(api: widget.api, id: row['id'] as String),
              );
              if (mounted) reload();
            },
          ),
      ],
    ),
  );
}

class _Deck extends StatelessWidget {
  const _Deck({required this.api, required this.id});
  final LearnerApi api;
  final String id;
  String get path => '/v1/study/decks/$id';

  @override
  Widget build(BuildContext context) => OnlineResource(
    () async {
      final deck = await api.get(path);
      final vocabulary = await api.get(
        '/v1/learning-items',
        query: {'status': 'active', 'limit': '100'},
      );
      return {...deck, 'words': jsonRows(vocabulary)};
    },
    (deck, reload) {
      final ids = jsonRows(deck).map((item) => item['item_id']).toSet();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            deck['name'] as String,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (jsonRows(deck, 'words').isEmpty)
            const Text('Lưu từ vào bộ ôn trước khi thêm vào bộ riêng.'),
          for (final word in jsonRows(deck, 'words'))
            OnlineAction(
              key: ValueKey(word['id']),
              label:
                  "${ids.contains(word['id']) ? 'Bỏ' : 'Thêm'} ${word['hanzi']} · ${word['vietnamese'] ?? ''}",
              intent: "deck:${word['id']}:${ids.contains(word['id'])}",
              submit: (key) async {
                await api.change(
                  ids.contains(word['id']) ? 'DELETE' : 'PUT',
                  '$path/items/${word['id']}',
                  key,
                );
                reload();
              },
            ),
          const SizedBox(height: 12),
          OnlineAction(
            label: 'Xóa bộ từ',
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

class _Lookups extends StatelessWidget {
  const _Lookups({required this.api});
  final LearnerApi api;
  @override
  Widget build(BuildContext context) => OnlineResource(
    () => api.get('/v1/study/lookups'),
    (data, reload) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (jsonRows(data).isEmpty) const Text('Chưa có từ đã tra.'),
        for (final row in jsonRows(data))
          LearnerTile(
            title: "${row['hanzi']} · ${row['pinyin']}",
            subtitle: row['vietnamese'] as String,
          ),
        if (jsonRows(data).isNotEmpty)
          OnlineAction(
            label: 'Xóa lịch sử tra',
            intent: 'clear-lookups',
            submit: (key) async {
              if (!await confirmOnline(
                context,
                'Xóa lịch sử tra từ?',
                'Các từ đã lưu vẫn có trong bộ ôn.',
              )) {
                return;
              }
              await api.change('DELETE', '/v1/study/lookups', key);
              reload();
            },
          ),
      ],
    ),
  );
}

class _Reminder extends StatefulWidget {
  const _Reminder({required this.api, required this.data});
  final LearnerApi api;
  final Json data;
  @override
  State<_Reminder> createState() => _ReminderState();
}

class _ReminderState extends State<_Reminder> {
  late bool enabled = widget.data['enabled'] as bool;
  late final hours = (widget.data['local_time'] as String).split(':');
  late TimeOfDay time = TimeOfDay(
    hour: int.parse(hours.first),
    minute: int.parse(hours[1]),
  );
  late final days = (widget.data['weekdays'] as List).cast<int>().toSet();
  late Json current = widget.data;
  String? notice;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Lịch được lưu theo tài khoản. Điện thoại sẽ xin quyền gửi thông báo khi bạn lưu lịch.',
      ),
      SwitchListTile(
        title: const Text('Bật lịch học'),
        value: enabled,
        onChanged: (value) => setState(() => enabled = value),
      ),
      OutlinedButton(
        onPressed: () async {
          final picked = await showTimePicker(
            context: context,
            initialTime: time,
          );
          if (mounted && picked != null) setState(() => time = picked);
        },
        child: Text(time.format(context)),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (var day = 1; day <= 7; day++)
            FilterChip(
              label: Text(day == 7 ? 'Chủ nhật' : 'Thứ ${day + 1}'),
              selected: days.contains(day),
              onSelected: (value) => setState(() {
                value ? days.add(day) : days.remove(day);
              }),
            ),
        ],
      ),
      if (current['next_at'] case final String next)
        Text('Lịch tiếp theo: $next'),
      if (notice case final String message)
        Semantics(liveRegion: true, child: Text(message)),
      OnlineAction(
        label: 'Lưu lịch học',
        intent: '$enabled:$time:$days',
        enabled: days.isNotEmpty,
        submit: (key) async {
          final saved = await widget.api.write('/v1/study/reminder', key, {
            'enabled': enabled,
            'local_time':
                '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
            'timezone': widget.data['timezone'] ?? 'Asia/Ho_Chi_Minh',
            'weekdays': days.toList()..sort(),
          }, method: 'PUT');
          final message = await LearnerReminderNotifications.apply(saved);
          if (mounted) {
            setState(() {
              current = saved;
              notice = message;
            });
          }
        },
      ),
    ],
  );
}

class OnlineOffline extends StatefulWidget {
  const OnlineOffline({
    super.key,
    required this.api,
    required this.userId,
    this.storage,
    this.soundEnabled,
  });
  final bool? soundEnabled;
  final SharedPreferencesAsync? storage;
  final LearnerApi api;
  final String userId;
  @override
  State<OnlineOffline> createState() => _OnlineOfflineState();
}

class _OnlineOfflineState extends State<OnlineOffline> {
  late final storage = widget.storage ?? SharedPreferencesAsync();
  String packKey(int level) => 'hanyu.online.${widget.userId}.pack.$level';
  late final pendingAttempts = OfflineAttemptQueue(storage, widget.userId);
  bool syncing = false;
  final updatingPacks = <int>{};
  String? syncNotice;
  Future<Json> read() async => {
    'levels': [
      for (final level in [1, 2, 3])
        if (await storage.getString(packKey(level)) != null) level,
    ],
    'pending': (await pendingAttempts.pending()).length,
    'rejected': await pendingAttempts.rejected(),
    'synced': await pendingAttempts.results(),
    'sound_enabled':
        widget.soundEnabled ??
        await storage.getBool(_studySoundKey(widget.userId)) ??
        false,
  };
  Future<void> queue(Json lesson, String key, Json body) =>
      pendingAttempts.enqueue(
        QueuedStudyAttempt(
          key,
          lesson['id'] as String,
          body,
          title: lesson['title'] as String,
        ),
      );

  @override
  Widget build(BuildContext context) => OnlineResource(read, (data, reload) {
    final results = data['synced'] as List<SyncedStudyAttempt>;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text("${data['pending']} lượt học chờ đồng bộ"),
        if (results.isNotEmpty)
          OnlineLink(
            'Kết quả đã đồng bộ (${results.length})',
            Column(
              children: [
                for (final row in results)
                  ListTile(
                    title: Text(
                      row.attempt.title ?? 'Bài ${row.attempt.lesson}',
                    ),
                    subtitle: Text(
                      [
                        switch (row.response['correct']) {
                          true => 'Đúng',
                          false => 'Chưa đúng',
                          _ => 'Đã đồng bộ',
                        },
                        if (row.response['feedback'] case final String feedback
                            when feedback.isNotEmpty)
                          feedback,
                      ].join('\n'),
                    ),
                  ),
              ],
            ),
          ),
        if (syncNotice case final String message)
          Semantics(liveRegion: true, child: Text(message)),
        if ((data['rejected'] as List<RejectedStudyAttempt>).isNotEmpty) ...[
          const Text('Lượt học bị từ chối'),
          for (final row in data['rejected'] as List<RejectedStudyAttempt>)
            ListTile(
              title: Text('Bài ${row.attempt.lesson}'),
              subtitle: Text(row.reason),
              trailing: TextButton(
                onPressed: syncing
                    ? null
                    : () async {
                        final remove = await confirmOnline(
                          context,
                          'Bỏ lượt học này?',
                          'Lượt học sẽ được gỡ khỏi hàng chờ trên thiết bị.',
                        );
                        if (!remove || !mounted) return;
                        await pendingAttempts.acknowledge(row.attempt.id);
                        reload();
                      },
                child: const Text('Bỏ lượt'),
              ),
            ),
        ],
        for (final level in [1, 2, 3]) ...[
          OnlineAction(
            label: (data['levels'] as List).contains(level)
                ? 'Cập nhật gói HSK $level'
                : 'Tải gói HSK $level',
            intent: 'pack:$level',
            enabled: !updatingPacks.contains(level),
            submit: (_) async {
              setState(() => updatingPacks.add(level));
              try {
                final pack = await widget.api.get(
                  '/v1/study/offline-packs/$level',
                );
                if (pack['format_version'] != 1 || pack['level'] != level) {
                  throw const LearnerApiError(
                    'PACK_FORMAT',
                    'Gói bài học chưa được phiên bản này hỗ trợ.',
                  );
                }
                await storage.setString(packKey(level), jsonEncode(pack));
                reload();
              } finally {
                if (mounted) setState(() => updatingPacks.remove(level));
              }
            },
          ),
          if ((data['levels'] as List).contains(level))
            ListTile(
              title: Text('Mở gói đã tải HSK $level'),
              trailing: TextButton(
                onPressed: updatingPacks.contains(level)
                    ? null
                    : () async {
                        final remove = await confirmOnline(
                          context,
                          'Gỡ gói HSK $level?',
                          'Các lượt học đang chờ đồng bộ vẫn được giữ trên thiết bị.',
                        );
                        if (!remove ||
                            !mounted ||
                            updatingPacks.contains(level)) {
                          return;
                        }
                        setState(() => updatingPacks.add(level));
                        try {
                          await storage.remove(packKey(level));
                          reload();
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              const SnackBar(
                                content: Text('Chưa gỡ được gói. Hãy thử lại.'),
                              ),
                            );
                          }
                        } finally {
                          if (mounted) {
                            setState(() => updatingPacks.remove(level));
                          }
                        }
                      },
                child: const Text('Gỡ gói'),
              ),
              onTap: () async {
                await openOnlinePage(
                  context,
                  'Gói HSK $level',
                  OnlineResource(
                    () async {
                      final payload = await storage.getString(packKey(level));
                      if (payload == null) {
                        throw const LearnerApiError(
                          'PACK_MISSING',
                          'Gói đã được gỡ khỏi thiết bị.',
                        );
                      }
                      return jsonDecode(payload) as Json;
                    },
                    (pack, _) => Column(
                      children: [
                        for (final lesson in jsonRows(pack))
                          OnlineLink(
                            lesson['title'] as String,
                            _Lesson(
                              api: widget.api,
                              data: lesson,
                              soundEnabled: data['sound_enabled'] as bool,
                              enqueue: (key, body) => queue(lesson, key, body),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
                reload();
              },
            ),
          const SizedBox(height: 8),
        ],
        if (data['pending'] != 0)
          OnlineAction(
            label: 'Đồng bộ lượt học',
            intent: 'sync',
            enabled: !syncing,
            submit: (_) async {
              setState(() {
                syncing = true;
                syncNotice = null;
              });
              try {
                await pendingAttempts.sync(
                  (attempt) => widget.api.write(
                    '/v1/study/lessons/${attempt.lesson}/attempts',
                    attempt.id,
                    attempt.body,
                  ),
                );
              } catch (error) {
                if (mounted) {
                  syncNotice = 'Đồng bộ tạm dừng. ${onlineError(error)}';
                }
              } finally {
                if (mounted) {
                  setState(() => syncing = false);
                  reload();
                }
              }
            },
          ),
      ],
    );
  });
}
