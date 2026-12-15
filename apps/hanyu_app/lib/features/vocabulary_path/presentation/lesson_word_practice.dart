import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/hanzi_focus.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../domain/lesson_mistake.dart';
import '../data/lesson_mistake_store.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/learning_illustration.dart';

import 'lesson_mistake_scope.dart';
import '../domain/path_models.dart';

class LessonWordPracticeButton extends StatelessWidget {
  const LessonWordPracticeButton({
    required this.words,
    required this.soundEnabled,
    this.enabled = true,
    this.inline = false,
    this.imageApi,
    super.key,
  });

  final List<PathWord> words;
  final bool soundEnabled, enabled, inline;
  final LearnerApi? imageApi;

  void _open(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _LessonWordPractice(
          words: words,
          soundEnabled: soundEnabled,
          imageApi: imageApi,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final VoidCallback? onPressed = enabled && words.isNotEmpty
        ? () => _open(context)
        : null;
    if (inline) {
      return TextButton.icon(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsetsDirectional.only(end: 8),
        ),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.chevron_right),
        label: const Text('Luyện flashcard'),
      );
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.style_outlined),
      label: const Text('Học bằng flashcard'),
    );
  }
}

Future<void> openSavedLessonMistakes(
  BuildContext context, {
  required List<LessonMistake> entries,
  required bool soundEnabled,
}) async {
  if (entries.isEmpty) return;
  final mode = entries.first.kind == LessonMistakeKind.listening
      ? _Mode.listening
      : _Mode.meaning;
  final prompts = <_Prompt>[
    for (final entry in entries)
      (word: entry.word, options: entry.options, correct: entry.correct),
  ];
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _LessonWordPractice(
        words: const [],
        soundEnabled: soundEnabled,
        retake: (mode: mode, prompts: prompts),
        returnLabel: 'Về sổ lỗi',
      ),
    ),
  );
}

enum _Mode {
  flashcard('Flashcard'),
  listening('Nghe chọn chữ'),
  meaning('Đoán nghĩa');

  const _Mode(this.label);
  final String label;

  String answerFor(PathWord word) =>
      this == listening ? word.hanzi : word.meaning;
}

typedef _Prompt = ({PathWord word, List<String> options, String? correct});
typedef _Mistake = ({_Prompt prompt, String chosen});
typedef _Retake = ({_Mode mode, List<_Prompt> prompts});

class _PracticeRun {
  _PracticeRun(List<PathWord> words, _Mode mode)
    : prompts = words
          .map((word) {
            if (mode == _Mode.flashcard) {
              return (word: word, options: const <String>[], correct: null);
            }
            final correct = mode.answerFor(word);
            final distractors = words.map(mode.answerFor).toSet()
              ..remove(correct);
            final shuffled = distractors.toList()..shuffle();
            final options = [correct, ...shuffled.take(3)]..shuffle();
            return (word: word, options: options, correct: correct);
          })
          .toList(growable: false);

  _PracticeRun.retake(Iterable<_Prompt> previous)
    : prompts = [
        for (final prompt in previous)
          (
            word: prompt.word,
            options: [...prompt.options]..shuffle(),
            correct: prompt.correct,
          ),
      ];

  final List<_Prompt> prompts;
  final mistakes = <_Mistake>[];
  int index = 0;
  int correctCount = 0;
  bool revealed = false;
  String? selected;

  bool get finished => index == prompts.length;

  void choose(String answer) {
    if (selected != null) return;
    selected = answer;
    final prompt = prompts[index];
    if (answer == prompt.correct) {
      correctCount++;
    } else {
      mistakes.add((prompt: prompt, chosen: answer));
    }
  }

  void next() {
    index++;
    revealed = false;
    selected = null;
  }
}

class _LessonWordPractice extends StatefulWidget {
  const _LessonWordPractice({
    required this.words,
    required this.soundEnabled,
    this.imageApi,
    this.retake,
    this.returnLabel = 'Về kết quả ban đầu',
  });
  final List<PathWord> words;
  final bool soundEnabled;
  final LearnerApi? imageApi;
  final _Retake? retake;
  final String returnLabel;

  @override
  State<_LessonWordPractice> createState() => _LessonWordPracticeState();
}

class _LessonWordPracticeState extends State<_LessonWordPractice> {
  late final List<_Mode> modes = [
    if (widget.retake case final retake?)
      retake.mode
    else ...[
      _Mode.flashcard,
      for (final option in [_Mode.listening, _Mode.meaning])
        if (widget.words.map(option.answerFor).toSet().length > 1) option,
    ],
  ];
  late _Mode mode = modes.first;
  final _runs = <_Mode, _PracticeRun>{};
  final _feedbackKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final retake = widget.retake;
    final run = _runs.putIfAbsent(
      mode,
      () => retake == null
          ? _PracticeRun(widget.words, mode)
          : _PracticeRun.retake(retake.prompts),
    );
    final colors = context.hanyu;
    final flashcard = mode == _Mode.flashcard;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          retake == null ? 'Luyện từ trong bài' : 'Luyện lại câu sai',
        ),
      ),
      bottomNavigationBar: _footer(context, run),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              key: ValueKey((mode, run.index, run.revealed)),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (modes.length > 1) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final option in modes)
                          ChoiceChip(
                            label: Text(option.label),
                            showCheckmark: false,
                            selected: mode == option,
                            selectedColor: colors.soft,
                            backgroundColor: colors.surface,
                            side: BorderSide(color: colors.border),
                            labelStyle: TextStyle(
                              color: mode == option
                                  ? colors.interactive
                                  : colors.muted,
                              fontWeight: mode == option
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                            onSelected: (selected) {
                              if (selected) setState(() => mode = option);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (run.finished)
                    _finished(context, run)
                  else ...[
                    Text(
                      '${flashcard ? 'Từ' : 'Câu'} ${run.index + 1}/${run.prompts.length}',
                      style: TextStyle(color: context.hanyu.muted),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                      color: colors.interactive,
                      backgroundColor: colors.soft,
                      value: (run.index + 1) / run.prompts.length,
                      semanticsLabel: 'Vị trí trong bài luyện',
                    ),
                    const SizedBox(height: 16),
                    ...switch (mode) {
                      _Mode.flashcard => _flashcard(context, run),
                      _Mode.listening || _Mode.meaning => _quiz(context, run),
                    },
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _flashcard(BuildContext context, _PracticeRun run) {
    final word = run.prompts[run.index].word;
    final revealed = run.revealed;
    final theme = Theme.of(context).textTheme;
    final colors = context.hanyu;
    return [
      LearnerSurface(
        color: revealed ? colors.soft : colors.brandPanel,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 26),
        child: Column(
          children: [
            Text(
              revealed ? 'Mặt đáp án' : 'Mặt trước',
              style: theme.labelLarge?.copyWith(
                color: revealed ? colors.interactive : onBrandMuted,
              ),
            ),
            const SizedBox(height: 16),
            HanziFocus(word.hanzi, dark: !revealed, size: 58),
            const SizedBox(height: 12),
            if (revealed) ...[
              if (widget.imageApi case final LearnerApi api)
                if (word.illustration case final Json image) ...[
                  LearningIllustration(api: api, image: image),
                  const SizedBox(height: 12),
                ],
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    word.pinyin,
                    textAlign: TextAlign.center,
                    style: theme.titleMedium?.copyWith(
                      color: colors.interactive,
                    ),
                  ),
                  PronunciationButton(
                    hanzi: word.hanzi,
                    soundEnabled: widget.soundEnabled,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                word.meaning,
                textAlign: TextAlign.center,
                style: theme.headlineSmall?.copyWith(
                  color: colors.heading,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ] else
              const Text(
                'Thử nhớ nghĩa trước khi lật.',
                textAlign: TextAlign.center,
                style: TextStyle(color: onBrandMuted),
              ),
          ],
        ),
      ),
      if (revealed && word.example.isNotEmpty) ...[
        const SizedBox(height: 12),
        LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ví dụ',
                style: theme.labelLarge?.copyWith(color: colors.interactive),
              ),
              const SizedBox(height: 6),
              Text(
                word.example,
                style: theme.titleMedium?.copyWith(fontFamily: 'Noto Sans SC'),
              ),
              if (word.translation.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  word.translation,
                  style: theme.bodyMedium?.copyWith(color: colors.muted),
                ),
              ],
            ],
          ),
        ),
      ],
    ];
  }

  Widget? _footer(BuildContext context, _PracticeRun run) {
    final flashcard = mode == _Mode.flashcard;
    if (!run.finished && !flashcard && run.selected == null) return null;
    final colors = context.hanyu;
    final flip = flashcard && !run.revealed;
    final last = run.index == run.prompts.length - 1;
    final label = run.finished
        ? (run.mistakes.isEmpty ? 'Luyện lại' : 'Luyện câu sai')
        : flip
        ? 'Lật thẻ'
        : last
        ? 'Xem kết quả'
        : flashcard
        ? 'Thẻ tiếp theo'
        : 'Câu tiếp theo';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 52),
                    ),
                    onPressed: () {
                      if (run.finished) {
                        if (run.mistakes.isEmpty) {
                          _restart(run);
                        } else {
                          _practiceMistakes(run);
                        }
                      } else {
                        setState(flip ? () => run.revealed = true : run.next);
                      }
                    },
                    child: Text(label, textAlign: TextAlign.center),
                  ),
                  if (run.finished) ...[
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        widget.retake == null
                            ? 'Đóng phần luyện'
                            : widget.returnLabel,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _selectAnswer(_PracticeRun run, String answer) {
    if (run.selected != null) return;
    final prompt = run.prompts[run.index];
    setState(() => run.choose(answer));
    final store = LessonMistakeScope.maybeOf(context);
    final correct = prompt.correct;
    if (store != null && correct != null && correct != answer) {
      unawaited(
        _saveMistake(
          store,
          LessonMistake(
            kind: mode == _Mode.listening
                ? LessonMistakeKind.listening
                : LessonMistakeKind.meaning,
            word: prompt.word,
            options: prompt.options,
            chosen: answer,
            correct: correct,
            at: DateTime.now().toUtc(),
          ),
        ),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _feedbackKey.currentContext;
      if (mounted && target != null && identical(_runs[mode], run)) {
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  Future<void> _saveMistake(
    LessonMistakeStore store,
    LessonMistake entry,
  ) async {
    try {
      await store.save(entry);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Chưa lưu được câu sai vào sổ lỗi.'),
          action: SnackBarAction(
            label: 'Thử lưu lại',
            onPressed: () => unawaited(_saveMistake(store, entry)),
          ),
        ),
      );
    }
  }

  List<Widget> _quiz(BuildContext context, _PracticeRun run) {
    final prompt = run.prompts[run.index];
    final listening = mode == _Mode.listening;
    final answered = run.selected != null;
    final colors = context.hanyu;
    final theme = Theme.of(context).textTheme;
    return [
      LearnerSurface(
        color: colors.soft,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
        child: Column(
          children: [
            Text(
              listening ? 'Nghe và chọn chữ đúng' : 'Chọn nghĩa tiếng Việt',
              textAlign: TextAlign.center,
              style: theme.titleMedium?.copyWith(color: colors.interactive),
            ),
            const SizedBox(height: 12),
            if (!listening)
              HanziFocus(prompt.word.hanzi, size: 52)
            else if (widget.soundEnabled)
              PronunciationButton(
                key: ValueKey(prompt.word.id),
                label: 'Nghe từ',
                showLabel: true,
                hanzi: prompt.word.hanzi,
                soundEnabled: true,
              )
            else
              const Text(
                'Bật Âm thanh bài học trong Cá nhân để luyện nghe.',
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
      if (!listening || widget.soundEnabled)
        for (final (index, option) in prompt.options.indexed) ...[
          const SizedBox(height: 8),
          _QuizOption(
            position: index,
            label: option,
            hanzi: listening,
            correct: answered && option == prompt.correct,
            incorrect:
                answered && option == run.selected && option != prompt.correct,
            onPressed: answered ? null : () => _selectAnswer(run, option),
          ),
        ],
      if (answered) ...[
        const SizedBox(height: 12),
        LearnerSurface(
          key: _feedbackKey,
          child: Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  run.selected == prompt.correct
                      ? 'Chính xác'
                      : 'Chưa đúng. Đáp án là ${prompt.correct}.',
                  style: theme.titleMedium?.copyWith(
                    color: run.selected == prompt.correct
                        ? colors.success
                        : colors.danger,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${prompt.word.pinyin} · ${prompt.word.meaning}',
                  style: theme.bodyMedium?.copyWith(color: colors.muted),
                ),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  void _restart(_PracticeRun run) => setState(() {
    if (widget.retake == null) {
      _runs.remove(mode);
    } else {
      _runs[mode] = _PracticeRun.retake(run.prompts);
    }
  });

  void _practiceMistakes(_PracticeRun run) {
    final prompts = [for (final mistake in run.mistakes) mistake.prompt];
    if (widget.retake != null) {
      setState(() => _runs[mode] = _PracticeRun.retake(prompts));
      return;
    }
    final retry = (mode: mode, prompts: prompts);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _LessonWordPractice(
          words: widget.words,
          soundEnabled: widget.soundEnabled,
          retake: retry,
        ),
      ),
    );
  }

  Widget _finished(BuildContext context, _PracticeRun run) {
    final flashcard = mode == _Mode.flashcard;
    final total = run.prompts.length;
    final missed = run.mistakes.length;
    final colors = context.hanyu;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Hoàn thành lượt luyện',
            style: theme.headlineSmall?.copyWith(
              color: colors.heading,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 12),
        LearnerSurface(
          color: colors.soft,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: flashcard
                    ? 'Đã xem $total thẻ'
                    : 'Đúng ${run.correctCount} trên $total câu, $missed câu chưa đúng',
                excludeSemantics: true,
                child: Wrap(
                  spacing: 20,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      flashcard ? '$total' : '${run.correctCount}/$total',
                      style: theme.displayMedium?.copyWith(
                        color: colors.heading,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          flashcard ? 'Thẻ đã xem' : 'Câu trả lời đúng',
                          style: theme.titleMedium?.copyWith(
                            color: colors.interactive,
                          ),
                        ),
                        if (missed > 0)
                          Text(
                            '$missed câu chưa đúng',
                            style: theme.bodyMedium?.copyWith(
                              color: colors.muted,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                  color: colors.interactive,
                  backgroundColor: colors.surface,
                  value: flashcard ? 1 : run.correctCount / total,
                ),
              ),
            ],
          ),
        ),
        if (missed > 0) ...[
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text('Xem lại câu sai', style: theme.titleLarge),
          ),
          const SizedBox(height: 8),
          _MistakeReview(
            mistakes: run.mistakes,
            listening: mode == _Mode.listening,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => _restart(run),
            child: Text(
              widget.retake == null ? 'Luyện lại tất cả' : 'Luyện lại lượt này',
            ),
          ),
        ],
      ],
    );
  }
}

class _MistakeReview extends StatelessWidget {
  const _MistakeReview({required this.mistakes, required this.listening});

  final List<_Mistake> mistakes;
  final bool listening;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final theme = Theme.of(context).textTheme;
    return LearnerSurface(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, mistake) in mistakes.indexed) ...[
            if (index > 0) Divider(height: 1, color: colors.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 2,
                    children: [
                      Text(
                        mistake.prompt.word.hanzi,
                        style: theme.titleLarge?.copyWith(
                          fontFamily: 'Noto Sans SC',
                        ),
                      ),
                      Text(
                        listening
                            ? '${mistake.prompt.word.pinyin} · ${mistake.prompt.word.meaning}'
                            : mistake.prompt.word.pinyin,
                        style: theme.bodyMedium?.copyWith(color: colors.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Bạn chọn ${mistake.chosen}',
                    style: theme.bodyMedium?.copyWith(color: colors.danger),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Đáp án ${mistake.prompt.correct}',
                    style: theme.bodyMedium?.copyWith(
                      color: colors.interactive,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuizOption extends StatelessWidget {
  const _QuizOption({
    required this.position,
    required this.label,
    required this.hanzi,
    required this.correct,
    required this.incorrect,
    required this.onPressed,
  });

  final int position;
  final String label;
  final bool hanzi, correct, incorrect;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final theme = Theme.of(context).textTheme;
    final feedback = correct || incorrect;
    final accent = correct
        ? colors.success
        : incorrect
        ? colors.danger
        : colors.interactive;
    final surface = correct
        ? colors.successSurface
        : incorrect
        ? colors.dangerSurface
        : colors.surface;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.ink,
        disabledForegroundColor: colors.ink,
        backgroundColor: surface,
        disabledBackgroundColor: surface,
        side: BorderSide(color: feedback ? accent : colors.control),
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: feedback ? colors.surface : colors.soft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                child: Text(
                  String.fromCharCode(65 + position),
                  style: theme.labelMedium?.copyWith(color: accent),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: hanzi
                  ? theme.titleMedium?.copyWith(fontFamily: 'Noto Sans SC')
                  : theme.bodyLarge,
            ),
          ),
          if (feedback) ...[
            const SizedBox(width: 8),
            Icon(
              correct ? Icons.check_circle_outline : Icons.cancel_outlined,
              color: accent,
              semanticLabel: correct
                  ? 'Đáp án đúng'
                  : 'Đáp án đã chọn, chưa đúng',
            ),
          ],
        ],
      ),
    );
  }
}
