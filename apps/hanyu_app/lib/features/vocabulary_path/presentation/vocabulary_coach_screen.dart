import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../domain/path_models.dart';
import 'lesson_word_practice.dart';
import 'vocabulary_speech_practice.dart';
import 'lesson_mistake_scope.dart';

class VocabularyCoachScreen extends StatefulWidget {
  const VocabularyCoachScreen({
    required this.api,
    required this.words,
    required this.level,
    required this.soundEnabled,
    super.key,
  });
  final LearnerApi api;
  final List<PathWord> words;
  final int level;
  final bool soundEnabled;
  @override
  State<VocabularyCoachScreen> createState() => _VocabularyCoachScreenState();
}

class _VocabularyCoachScreenState extends State<VocabularyCoachScreen> {
  final sentence = TextEditingController();
  String mode = 'explain';
  PathWord? comparison;
  Json? result;
  bool running = false, loadedMistakes = false;
  int? chosenExercise;
  List<PathWord> priorityWords = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loadedMistakes) return;
    loadedMistakes = true;
    final store = LessonMistakeScope.maybeOf(context);
    if (store == null) return;
    store
        .read()
        .then((mistakes) {
          if (!mounted) return;
          final ids = mistakes
              .where((m) => !m.resolved)
              .map((m) => m.word.id)
              .toSet();
          setState(
            () => priorityWords = widget.words
                .where((w) => ids.contains(w.id))
                .toList(),
          );
        })
        .catchError((Object _) {});
  }

  final labels = const {
    'explain': 'Cách dùng',
    'compare': 'So sánh từ',
    'example': 'Câu ví dụ',
    'correct': 'Sửa câu',
    'practice': 'Gợi ý luyện',
  };

  @override
  void dispose() {
    sentence.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = widget.words.first;
    final selected = mode == 'practice'
        ? [
            ...{
              for (final word in [...priorityWords, ...widget.words])
                word.id: word,
            }.values,
          ].take(5).toList()
        : [word, if (mode == 'compare' && comparison != null) comparison!];
    final valid = mode != 'compare' || comparison != null;
    final output = result?['output'] as Json?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                word.hanzi,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              Text('${word.pinyin} · ${word.meaning}'),
              const SizedBox(height: 8),
              Text('HSK ${widget.level} · Trợ giảng AI'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.mic_none),
          label: const Text('Luyện phát âm'),
          onPressed: running
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Luyện phát âm')),
                      body: SafeArea(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: VocabularySpeechPractice(
                            word: word,
                            api: widget.api,
                            soundEnabled: widget.soundEnabled,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in labels.entries)
              if (entry.key != 'compare' || widget.words.length > 1)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: mode == entry.key,
                  onSelected: running
                      ? null
                      : (_) => setState(() {
                          mode = entry.key;
                          result = null;
                          chosenExercise = null;
                        }),
                ),
          ],
        ),
        const SizedBox(height: 12),
        if (mode == 'compare')
          DropdownButtonFormField<PathWord>(
            initialValue: comparison,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'So sánh với từ trong bài',
            ),
            items: [
              for (final word in widget.words.skip(1))
                DropdownMenuItem(
                  value: word,
                  child: Text(
                    '${word.hanzi} · ${word.meaning}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: running
                ? null
                : (value) => setState(() {
                    comparison = value;
                    result = null;
                  }),
          ),
        if (mode == 'practice') ...[
          Text(
            priorityWords.isEmpty
                ? 'Luyện các từ đã công bố trong bài.'
                : 'Ưu tiên các từ cần củng cố từ sổ lỗi cá nhân.',
          ),
          Text(selected.map((w) => w.hanzi).join(' · ')),
        ],
        if (mode == 'correct')
          TextField(
            controller: sentence,
            maxLength: 500,
            maxLines: 3,
            enabled: !running,
            decoration: const InputDecoration(
              labelText: 'Nhập câu tiếng Trung của bạn',
            ),
            onChanged: (_) => setState(() => result = null),
          ),
        const SizedBox(height: 12),
        const Text(
          'Khi bấm gửi, từ đã chọn và câu luyện sẽ được gửi tới dịch vụ AI. Nội dung AI cần được đối chiếu khi học.',
        ),
        const SizedBox(height: 12),
        OnlineAction(
          label: 'Hỏi trợ giảng',
          intent:
              'coach:$mode:${selected.map((w) => w.id).join(',')}:${sentence.text}',
          enabled:
              valid &&
              !running &&
              (mode != 'correct' || sentence.text.trim().isNotEmpty),
          submit: (key) async {
            setState(() => running = true);
            try {
              final response = await widget.api.write(
                '/v1/study/vocabulary-coach',
                key,
                {
                  'mode': mode,
                  'entry_ids': selected.map((word) => word.id).toList(),
                  'hsk_level': widget.level,
                  if (mode == 'correct') 'text': sentence.text.trim(),
                },
              );
              if (mounted) {
                setState(() {
                  result = response;
                  chosenExercise = null;
                });
              }
            } finally {
              if (mounted) setState(() => running = false);
            }
          },
        ),
        if (output != null) ...[
          const SizedBox(height: 16),
          LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Gợi ý từ AI',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(output['summary_vi'] as String),
                if (output['correction'] case final Json correction) ...[
                  const Divider(),
                  Text('Câu của bạn: ${correction['original']}'),
                  const SizedBox(height: 8),
                  Text(
                    'Gợi ý: ${correction['suggestion']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(correction['explanation_vi'] as String),
                ],
                if (output['exercise'] case final Json exercise) ...[
                  const Divider(),
                  Text(
                    'Luyện ngay: ${exercise['hanzi']} có nghĩa là gì?',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  for (final (index, option)
                      in (exercise['options'] as List).indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OutlinedButton(
                        onPressed: chosenExercise == null
                            ? () => setState(() => chosenExercise = index)
                            : null,
                        child: Text(option as String),
                      ),
                    ),
                  if (chosenExercise != null)
                    Text(
                      chosenExercise == exercise['correct_index']
                          ? 'Chính xác!'
                          : 'Hãy luyện lại: ${(exercise['options'] as List)[exercise['correct_index'] as int]}',
                    ),
                ],
                for (final example in jsonRows(output, 'examples')) ...[
                  const Divider(),
                  Text(
                    example['hanzi'] as String,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(example['pinyin'] as String),
                  Text(example['vietnamese'] as String),
                  PronunciationButton(
                    hanzi: example['hanzi'] as String,
                    soundEnabled: widget.soundEnabled,
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        LessonWordPracticeButton(
          words: mode == 'practice' ? selected : widget.words,
          soundEnabled: widget.soundEnabled,
          imageApi: widget.api,
        ),
      ],
    );
  }
}
