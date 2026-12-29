import 'dart:async';
import 'dart:convert';
import 'dart:math' show pi;
import 'dart:typed_data';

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
import 'word_progress_panel.dart';
import '../domain/path_models.dart';

class LessonWordPracticeButton extends StatelessWidget {
  const LessonWordPracticeButton({
    required this.words,
    required this.soundEnabled,
    this.enabled = true,
    this.inline = false,
    this.imageApi,
    this.offlineImages = const {},
    this.lessonRevisionKey,
    super.key,
  });

  final List<PathWord> words;
  final bool soundEnabled, enabled, inline;
  final LearnerApi? imageApi;
  final Map<String, Uint8List> offlineImages;
  final String? lessonRevisionKey;

  void _open(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _LessonWordPractice(
          words: words,
          soundEnabled: soundEnabled,
          imageApi: imageApi,
          offlineImages: offlineImages,
          lessonRevisionKey: lessonRevisionKey,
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
  final mode = _Mode.values.byName(entries.first.kind.name);
  final prompts = <_Prompt>[
    for (final entry in entries)
      (word: entry.word, options: entry.options, correct: entry.correct),
  ];
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _LessonWordPractice(
        words: const [],
        soundEnabled: soundEnabled,
        imageApi: LessonMistakeScope.maybeOf(context)?.api,
        revisionByWord: {
          for (final entry in entries) entry.word: ?entry.revisionKey,
        },
        retake: (mode: mode, prompts: prompts),
        returnLabel: 'Về sổ lỗi',
      ),
    ),
  );
}

enum _Mode {
  flashcard('Flashcard'),
  listening('Nghe chọn chữ'),
  meaning('Đoán nghĩa'),
  hanzi('Nhập Hán tự'),
  pinyin('Nhập Pinyin'),
  fill('Điền từ'),
  matching('Ghép cặp'),
  image('Nhìn hình đoán từ'),
  sentence('Ghép câu');

  const _Mode(this.label);
  final String label;

  bool get typed => this == hanzi || this == pinyin;

  String answerFor(PathWord word) => switch (this) {
    listening || hanzi || fill || image => word.hanzi,
    pinyin => word.pinyin,
    sentence => word.exampleTokens.join(),
    _ => word.meaning,
  };

  bool supports(PathWord word) => switch (this) {
    fill => word.example.contains(word.hanzi) && word.hanzi.isNotEmpty,
    pinyin => word.pinyin.trim().isNotEmpty,
    image => word.illustration != null,
    sentence =>
      word.exampleTokens.length >= 2 &&
          word.exampleTokens.join() == word.example,
    hanzi => word.meaning.trim().isNotEmpty,
    _ => true,
  };

  String normalize(String value) => this == pinyin
      ? value
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'\s+'), '')
            .replaceAll('’', "'")
      : value.trim();
}

typedef _Prompt = ({PathWord word, List<String> options, String? correct});
typedef _Mistake = ({_Prompt prompt, String chosen});
typedef _Retake = ({_Mode mode, List<_Prompt> prompts});

class _PracticeRun {
  _PracticeRun(List<PathWord> words, _Mode mode)
    : prompts = words
          .where(mode.supports)
          .map((word) {
            if (mode == _Mode.flashcard) {
              return (word: word, options: const <String>[], correct: null);
            }
            final correct = mode.answerFor(word);
            if (mode == _Mode.sentence) {
              return (
                word: word,
                options: [...word.exampleTokens]..shuffle(),
                correct: correct,
              );
            }
            if (mode.typed) {
              return (word: word, options: const <String>[], correct: correct);
            }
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

  _PracticeRun.restore(this.prompts, Json json) {
    index = json['index'] as int;
    correctCount = json['correctCount'] as int;
    revealed = json['revealed'] as bool;
    selected = json['selected'] as String?;
    final sequence = json['sentenceSelection'];
    if (sequence is List && index >= 0 && index < prompts.length) {
      final indices = sequence.cast<int>();
      if (indices.toSet().length == indices.length &&
          indices.every((i) => i >= 0 && i < prompts[index].options.length)) {
        sentenceSelection.addAll(indices);
      }
    }
    final pairs = json['matchingPairs'];
    if (pairs is Map) {
      for (final entry in pairs.entries) {
        matchingPairs[int.parse(entry.key as String)] = entry.value as String;
      }
    }
    if (index < 0 ||
        index > prompts.length ||
        correctCount < 0 ||
        correctCount > prompts.length) {
      throw const FormatException('Invalid practice state');
    }
    for (final mistake in (json['mistakes'] as List).cast<Json>()) {
      mistakes.add((
        prompt: prompts[mistake['index'] as int],
        chosen: mistake['chosen'] as String,
      ));
    }
  }

  Json toJson() => {
    'index': index,
    'correctCount': correctCount,
    'revealed': revealed,
    'selected': selected,
    if (sentenceSelection.isNotEmpty)
      'sentenceSelection': [...sentenceSelection],
    if (matchingPairs.isNotEmpty)
      'matchingPairs': {
        for (final entry in matchingPairs.entries)
          entry.key.toString(): entry.value,
      },
    'prompts': [
      for (final prompt in prompts)
        {
          'word': prompt.word.id,
          'options': prompt.options,
          'correct': prompt.correct,
        },
    ],
    'mistakes': [
      for (final mistake in mistakes)
        {'index': prompts.indexOf(mistake.prompt), 'chosen': mistake.chosen},
    ],
  };

  final List<_Prompt> prompts;
  final mistakes = <_Mistake>[];
  int index = 0;
  int correctCount = 0;
  // Only the first reveal counts as a view. Flipping back is visual only.
  bool revealed = false;
  bool revisitingFront = false;
  bool get showingAnswer => revealed && !revisitingFront;
  String? selected;
  final sentenceSelection = <int>[];
  final matchingPairs = <int, String>{};
  int? matchingLeft;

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
    sentenceSelection.clear();
    index++;
    revealed = false;
    revisitingFront = false;
    selected = null;
  }
}

class _LessonWordPractice extends StatefulWidget {
  const _LessonWordPractice({
    required this.words,
    required this.soundEnabled,
    this.imageApi,
    this.offlineImages = const {},
    this.lessonRevisionKey,
    this.retake,
    this.revisionByWord = const {},
    this.returnLabel = 'Về kết quả ban đầu',
  });
  final List<PathWord> words;
  final bool soundEnabled;
  final LearnerApi? imageApi;
  final Map<String, Uint8List> offlineImages;
  final String? lessonRevisionKey;
  final _Retake? retake;
  final Map<PathWord, String> revisionByWord;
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
      for (final option in [
        _Mode.listening,
        _Mode.meaning,
        _Mode.hanzi,
        _Mode.pinyin,
        _Mode.fill,
        _Mode.matching,
        if (widget.imageApi != null || widget.offlineImages.isNotEmpty)
          _Mode.image,
        _Mode.sentence,
      ])
        if (option.typed || option == _Mode.sentence
            ? widget.words.any(option.supports)
            : widget.words.any(option.supports) &&
                  widget.words.map(option.answerFor).toSet().length > 1)
          option,
    ],
  ];
  late _Mode mode = modes.first;
  final _runs = <_Mode, _PracticeRun>{};
  final _feedbackKey = GlobalKey();
  final _typedAnswer = TextEditingController();
  final _readyImages = <String>{};
  LessonMistakeStore? _store;
  bool _initialized = false;
  bool _restoring = false;
  late final String _sessionIdentity = widget.lessonRevisionKey == null
      ? jsonEncode(widget.words.map((word) => word.toJson()).toList())
      : 'lesson:${widget.lessonRevisionKey}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _store = LessonMistakeScope.maybeOf(context);
    if (_store != null && widget.retake == null) {
      _restoring = true;
      unawaited(_restore());
    }
  }

  Future<void> _restore() async {
    try {
      var snapshot = await _store!.readSession(_sessionIdentity);
      if (snapshot == null && widget.lessonRevisionKey != null) {
        final legacy = jsonEncode(
          widget.words.map((word) => word.toJson()).toList(),
        );
        snapshot = await _store!.migrateLegacySession(legacy, _sessionIdentity);
      }
      if (snapshot == null || !mounted) return;
      final restored = <_Mode, _PracticeRun>{};
      final byId = {for (final word in widget.words) word.id: word};
      for (final entry in (snapshot['runs'] as Json).entries) {
        final kind = _Mode.values.byName(entry.key);
        if (!modes.contains(kind)) continue;
        final json = entry.value as Json;
        final prompts = <_Prompt>[
          for (final item in (json['prompts'] as List).cast<Json>())
            (
              word: byId[item['word']]!,
              options: List<String>.from(item['options'] as List),
              correct: item['correct'] as String?,
            ),
        ];
        if (prompts.isNotEmpty) {
          restored[kind] = _PracticeRun.restore(prompts, json);
        }
      }
      final selectedMode = _Mode.values.byName(snapshot['mode'] as String);
      setState(() {
        _runs.addAll(restored);
        if (modes.contains(selectedMode)) mode = selectedMode;
        _typedAnswer.text = _runs[mode]?.selected ?? '';
      });
    } catch (_) {
      // A stale or malformed draft should not prevent starting a new practice.
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  void _persist() {
    final store = _store;
    if (store == null || widget.retake != null) return;
    final snapshot = {
      'mode': mode.name,
      'runs': {
        for (final entry in _runs.entries) entry.key.name: entry.value.toJson(),
      },
    };
    unawaited(
      store.saveSession(_sessionIdentity, snapshot).catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    _typedAnswer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_restoring) {
      return Scaffold(
        appBar: AppBar(title: const Text('Luyện từ trong bài')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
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
              key: ValueKey((mode, run.index)),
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
                              if (selected) {
                                setState(() {
                                  mode = option;
                                  _typedAnswer.text =
                                      _runs[mode]?.selected ?? '';
                                });
                                _persist();
                              }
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
                      _Mode.listening ||
                      _Mode.meaning ||
                      _Mode.fill ||
                      _Mode.image => _quiz(context, run),
                      _Mode.matching => _matching(context, run),
                      _Mode.sentence => _sentenceQuiz(context, run),
                      _Mode.hanzi || _Mode.pinyin => _typedQuiz(context, run),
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

  void _flipCard(_PracticeRun run) {
    if (run.finished || mode != _Mode.flashcard) return;
    if (run.revealed) {
      setState(() => run.revisitingFront = !run.revisitingFront);
      return;
    }
    setState(() => run.revealed = true);
    _recordRecall(run.prompts[run.index].word, null);
    _persist();
  }

  Widget _cardFace(BuildContext context, _PracticeRun run, bool revealed) {
    final word = run.prompts[run.index].word;
    final theme = Theme.of(context).textTheme;
    final colors = context.hanyu;
    return LearnerSurface(
      color: revealed ? colors.soft : colors.brandPanel,
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _flipCard(run),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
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
                    if (word.illustration case final Json image) ...[
                      if (widget.offlineImages[image['media_id']]
                          case final bytes?)
                        Image.memory(bytes, height: 140, fit: BoxFit.contain)
                      else if (widget.imageApi case final LearnerApi api)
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
                    const SizedBox(height: 12),
                    Text(
                      'Chạm để xem lại mặt trước',
                      style: theme.labelLarge?.copyWith(
                        color: colors.interactive,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ] else ...[
                    PronunciationButton(
                      hanzi: word.hanzi,
                      soundEnabled: widget.soundEnabled,
                      showLabel: true,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Chạm vào thẻ để xem nghĩa',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: onBrandMuted),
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

  List<Widget> _flashcard(BuildContext context, _PracticeRun run) {
    final word = run.prompts[run.index].word;
    final theme = Theme.of(context).textTheme;
    final colors = context.hanyu;
    final revealed = run.showingAnswer;
    final side = revealed ? 1.0 : 0.0;
    return [
      TweenAnimationBuilder<double>(
        key: ValueKey(word.id),
        tween: Tween(begin: side, end: side),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 260),
        curve: Curves.easeInOut,
        builder: (context, progress, _) {
          final back = progress >= 0.5;
          final angle = (back ? progress - 1 : progress) * pi;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..rotateY(angle),
            child: _cardFace(context, run, back),
          );
        },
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
    if (!run.finished &&
        (flashcard ? !run.showingAnswer : run.selected == null)) {
      return null;
    }
    final colors = context.hanyu;
    final last = run.index == run.prompts.length - 1;
    final label = run.finished
        ? (run.mistakes.isEmpty ? 'Luyện lại' : 'Luyện câu sai')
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
                        setState(() {
                          run.next();
                          _typedAnswer.clear();
                        });
                        _persist();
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
    final expected = prompt.correct;
    final matched =
        expected != null && mode.normalize(answer) == mode.normalize(expected);
    if (matched) answer = expected;
    setState(() => run.choose(answer));
    _persist();
    _recordAnswer(prompt, answer);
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

  String? _revision(PathWord word) =>
      widget.revisionByWord[word] ?? widget.lessonRevisionKey;

  void _recordRecall(PathWord word, String? answer) {
    final store = _store;
    if (store == null) return;
    unawaited(
      store.recall
          .record(_revision(word), word.id, mode.name, answer)
          .catchError((Object _) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Chưa lưu được lượt luyện trên thiết bị.'),
              ),
            );
          }),
    );
  }

  void _recordAnswer(_Prompt prompt, String answer) {
    final store = LessonMistakeScope.maybeOf(context);
    final correct = prompt.correct;
    if (correct != null) {
      _recordRecall(prompt.word, answer);
    }
    if (store != null &&
        correct != null &&
        correct == answer &&
        widget.retake != null) {
      unawaited(
        store.resolve(
          LessonMistake(
            revisionKey: _revision(prompt.word),
            kind: LessonMistakeKind.values.byName(mode.name),
            word: prompt.word,
            options: prompt.options,
            chosen: answer,
            correct: correct,
            at: DateTime.now().toUtc(),
          ),
        ),
      );
    }
    if (store != null && correct != null && correct != answer) {
      unawaited(
        _saveMistake(
          store,
          LessonMistake(
            revisionKey: _revision(prompt.word),
            kind: LessonMistakeKind.values.byName(mode.name),
            word: prompt.word,
            options: prompt.options,
            chosen: answer,
            correct: correct,
            at: DateTime.now().toUtc(),
          ),
        ),
      );
    }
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

  List<Widget> _typedQuiz(BuildContext context, _PracticeRun run) {
    final prompt = run.prompts[run.index];
    final answered = run.selected != null;
    final theme = Theme.of(context).textTheme;
    final colors = context.hanyu;
    final hanzi = mode == _Mode.hanzi;
    return [
      LearnerSurface(
        color: colors.soft,
        child: Column(
          children: [
            Text(
              hanzi ? 'Nhìn nghĩa, nhớ Hán tự' : 'Nhìn chữ, nhập Pinyin có dấu',
              style: theme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            if (hanzi)
              Text(
                prompt.word.meaning,
                style: theme.headlineSmall,
                textAlign: TextAlign.center,
              )
            else
              HanziFocus(prompt.word.hanzi, size: 52),
          ],
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _typedAnswer,
        maxLength: 300,
        enabled: !answered,
        onChanged: (_) => setState(() {}),
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: hanzi ? 'Nhập Hán tự' : 'Nhập Pinyin có dấu',
        ),
        onSubmitted: (value) {
          if (value.trim().isNotEmpty) _selectAnswer(run, value);
        },
      ),
      const SizedBox(height: 12),
      if (!answered)
        FilledButton(
          onPressed: _typedAnswer.text.trim().isEmpty
              ? null
              : () => _selectAnswer(run, _typedAnswer.text),
          child: const Text('Kiểm tra đáp án'),
        ),
      if (answered)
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
                  '${prompt.word.hanzi} · ${prompt.word.pinyin} · ${prompt.word.meaning}',
                ),
                if (prompt.word.example.isNotEmpty) Text(prompt.word.example),
                PronunciationButton(
                  hanzi: prompt.word.hanzi,
                  soundEnabled: widget.soundEnabled,
                ),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _sentenceQuiz(BuildContext context, _PracticeRun run) {
    final prompt = run.prompts[run.index];
    final answered = run.selected != null;
    return [
      LearnerSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Sắp xếp các cụm từ thành câu'),
            const SizedBox(height: 12),
            Text(
              prompt.word.translation,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (run.sentenceSelection.isEmpty && !answered)
                  const Text('Chạm các từ bên dưới'),
                if (answered) Text(run.selected!),
                for (final index in run.sentenceSelection)
                  if (!answered)
                    ActionChip(
                      label: Text(prompt.options[index]),
                      onPressed: () {
                        setState(() => run.sentenceSelection.remove(index));
                        _persist();
                      },
                    ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (!answered)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, token) in prompt.options.indexed)
              OutlinedButton(
                onPressed: run.sentenceSelection.contains(index)
                    ? null
                    : () {
                        setState(() => run.sentenceSelection.add(index));
                        _persist();
                      },
                child: Text(token),
              ),
          ],
        ),
      const SizedBox(height: 16),
      if (!answered)
        FilledButton(
          onPressed: run.sentenceSelection.length != prompt.options.length
              ? null
              : () => _selectAnswer(
                  run,
                  run.sentenceSelection.map((i) => prompt.options[i]).join(),
                ),
          child: const Text('Kiểm tra đáp án'),
        ),
      if (answered)
        LearnerSurface(
          key: _feedbackKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                run.selected == prompt.correct
                    ? 'Chính xác'
                    : 'Chưa đúng. Đáp án là ${prompt.correct}.',
              ),
              Text(prompt.word.translation),
              PronunciationButton(
                hanzi: prompt.word.example,
                soundEnabled: widget.soundEnabled,
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _matching(BuildContext context, _PracticeRun run) {
    // Keep a group unambiguous even if two words share the same translation.
    final group = <int>[];
    final meanings = <String>{};
    final characters = <String>{};
    for (var i = run.index; i < run.prompts.length && group.length < 4; i++) {
      final prompt = run.prompts[i];
      if (!meanings.add(prompt.correct!) ||
          !characters.add(prompt.word.hanzi)) {
        break;
      }
      group.add(i);
    }
    // Retakes may have a single remaining pair; retain the original choices.
    if (group.length < 2 || run.selected != null) return _quiz(context, run);
    // Existing option permutations were randomized when the run started and
    // persist with its snapshot, so group order stays stable across resumes.
    final options = {
      ...run.prompts[group.first].options.where(
        (option) => group.any((i) => run.prompts[i].correct == option),
      ),
      ...group.map((i) => run.prompts[i].correct!),
    }.toList(growable: false);
    final complete = group.every(run.matchingPairs.containsKey);
    return [
      LearnerSurface(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Ghép Hán tự với nghĩa',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text('Chọn một chữ, rồi chọn nghĩa tương ứng.'),
            const SizedBox(height: 16),
            for (final i in group) ...[
              OutlinedButton(
                key: ValueKey('matching-word-$i'),
                onPressed: () => setState(() => run.matchingLeft = i),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 52),
                  backgroundColor: run.matchingLeft == i
                      ? context.hanyu.soft
                      : null,
                ),
                child: Text(
                  run.matchingPairs.containsKey(i)
                      ? '${run.prompts[i].word.hanzi} · ${run.matchingPairs[i]}'
                      : run.prompts[i].word.hanzi,
                ),
              ),
              const SizedBox(height: 8),
            ],
            const Divider(),
            for (final option in options) ...[
              OutlinedButton(
                key: ValueKey('matching-meaning-$option'),
                onPressed: run.matchingLeft == null
                    ? null
                    : () {
                        setState(() {
                          run.matchingPairs.removeWhere(
                            (_, value) => value == option,
                          );
                          run.matchingPairs[run.matchingLeft!] = option;
                          run.matchingLeft = null;
                        });
                        _persist();
                      },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                child: Text(option),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed: !complete
                  ? null
                  : () {
                      setState(() {
                        if (!group.every(run.matchingPairs.containsKey)) return;
                        for (final i in group) {
                          final prompt = run.prompts[i];
                          final answer = run.matchingPairs[i]!;
                          run.choose(answer);
                          _recordAnswer((
                            word: prompt.word,
                            options: options,
                            correct: prompt.correct,
                          ), answer);
                          run.next();
                        }
                        run.matchingPairs.clear();
                        run.matchingLeft = null;
                      });
                      _persist();
                    },
              child: const Text('Kiểm tra cặp từ'),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _quiz(BuildContext context, _PracticeRun run) {
    final prompt = run.prompts[run.index];
    final listening = mode == _Mode.listening;
    final mediaId = prompt.word.illustration?['media_id'];
    final imageAvailable =
        mode != _Mode.image ||
        (mediaId is String &&
            (_readyImages.contains(mediaId) ||
                widget.offlineImages.containsKey(mediaId)));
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
              listening
                  ? 'Nghe và chọn chữ đúng'
                  : mode == _Mode.fill
                  ? 'Điền từ vào câu'
                  : mode == _Mode.matching
                  ? 'Ghép Hán tự với nghĩa'
                  : mode == _Mode.image
                  ? 'Nhìn hình và chọn từ'
                  : 'Chọn nghĩa tiếng Việt',
              textAlign: TextAlign.center,
              style: theme.titleMedium?.copyWith(color: colors.interactive),
            ),
            const SizedBox(height: 12),
            if (mode == _Mode.image && prompt.word.illustration != null)
              if (widget.offlineImages[prompt.word.illustration!['media_id']]
                  case final bytes?)
                Image.memory(bytes, height: 180, fit: BoxFit.contain)
              else if (widget.imageApi != null)
                LearningIllustration(
                  api: widget.imageApi!,
                  image: prompt.word.illustration!,
                  zoom: false,
                  showCaption: false,
                  onAvailabilityChanged: (ready) {
                    final id = prompt.word.illustration!['media_id'] as String;
                    if (!mounted || _readyImages.contains(id) == ready) return;
                    setState(() {
                      if (ready) {
                        _readyImages.add(id);
                      } else {
                        _readyImages.remove(id);
                      }
                    });
                  },
                )
              else
                const Text('Ảnh chưa được tải. Hãy cập nhật gói khi có mạng.')
            else if (mode == _Mode.fill) ...[
              Text(
                prompt.word.example.replaceAll(prompt.word.hanzi, '＿＿'),
                style: theme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(prompt.word.translation, textAlign: TextAlign.center),
            ] else if (!listening)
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
      if ((!listening || widget.soundEnabled) && imageAvailable)
        for (final (index, option) in prompt.options.indexed) ...[
          const SizedBox(height: 8),
          _QuizOption(
            position: index,
            label: option,
            hanzi: listening || mode == _Mode.fill || mode == _Mode.image,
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

  void _restart(_PracticeRun run) {
    setState(() {
      _typedAnswer.clear();
      if (widget.retake == null) {
        _runs.remove(mode);
      } else {
        _runs[mode] = _PracticeRun.retake(run.prompts);
      }
    });
    _persist();
  }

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
          imageApi: widget.imageApi,
          offlineImages: widget.offlineImages,
          lessonRevisionKey: widget.lessonRevisionKey,
          revisionByWord: widget.revisionByWord,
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
        if (widget.lessonRevisionKey case final revision?)
          WordProgressPanel(revisionKey: revision, words: widget.words),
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
