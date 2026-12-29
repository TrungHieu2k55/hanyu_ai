import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../practice/domain/local_practice.dart';
import '../../practice/presentation/recording_controls.dart';
import '../domain/lesson_types.dart';

ToneIcon lessonIcon(Object? kind) => switch (kind) {
  'pinyin' => const ToneIcon(Icons.graphic_eq_rounded, tone: HanyuTone.rose),
  'radical' => const ToneIcon(Icons.extension_rounded, tone: HanyuTone.amber),
  'sentence_order' => const ToneIcon(
    Icons.reorder_rounded,
    tone: HanyuTone.green,
  ),
  'pronunciation' => const ToneIcon(Icons.mic_rounded, tone: HanyuTone.rose),
  'dictation' => const ToneIcon(Icons.hearing_rounded, tone: HanyuTone.indigo),
  'reading' => const ToneIcon(Icons.article_rounded, tone: HanyuTone.green),
  'listening' => const ToneIcon(
    Icons.headphones_rounded,
    tone: HanyuTone.indigo,
  ),
  _ => const ToneIcon(Icons.menu_book_rounded),
};

/// "HSK 1 · Ngữ pháp", without the parts an old saved lesson may lack.
String lessonLabel(Json lesson) => [
  if (lesson['hsk_level'] case final int level) 'HSK $level',
  studyLessonTypes[lesson['kind']] ?? '${lesson['kind']}',
].join(' · ');

Future<void> openOnlineLesson(
  BuildContext context, {
  required LearnerApi api,
  required String lessonId,
  required String title,
  required bool soundEnabled,
  VoidCallback? onNext,
}) => openOnlinePage(
  context,
  title,
  OnlineResource(
    () => api.get('/v1/study/lessons/$lessonId'),
    (detail, _) => OnlineLesson(
      api: api,
      data: detail,
      soundEnabled: soundEnabled,
      onNext: onNext,
    ),
  ),
);

/// One skill exercise: what to remember, the question, then the result.
class OnlineLesson extends StatefulWidget {
  const OnlineLesson({
    super.key,
    required this.api,
    required this.data,
    required this.soundEnabled,
    this.enqueue,
    this.onNext,
  });
  final bool soundEnabled;
  final LearnerApi api;
  final Json data;

  /// Set for a downloaded lesson: keeps the answer on the device.
  final Future<void> Function(String, Json)? enqueue;
  final VoidCallback? onNext;

  @override
  State<OnlineLesson> createState() => _OnlineLessonState();
}

class _OnlineLessonState extends State<OnlineLesson> {
  final answer = TextEditingController();
  final sequence = <String>[];
  String? option;
  Json? result;
  LocalMediaInput? audio;
  bool recording = false;

  late final data = widget.data;
  late final kind = data['kind'];
  late final exercise = data['exercise'] as Json;
  late final options = exercise['options'] == null
      ? const <Json>[]
      : jsonRows(exercise, 'options');
  late final path = '/v1/study/lessons/${data['id']}';

  bool get offline => widget.enqueue != null;
  bool get answered => result != null;

  @override
  void dispose() {
    answer.dispose();
    super.dispose();
  }

  Object? get submission {
    if (kind == 'sentence_order') {
      return sequence.isNotEmpty && sequence.length == options.length
          ? List.of(sequence)
          : null;
    }
    if (options.isNotEmpty) return option;
    final text = answer.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _submit(String key, Object? submitted) async {
    final payload = {'revision': data['revision'], 'answer': submitted};
    final Json saved;
    if (widget.enqueue case final enqueue?) {
      await enqueue(key, payload);
      saved = {
        'feedback': 'Đã lưu trên thiết bị. Chờ đồng bộ để nhận kết quả.',
      };
    } else {
      saved = await widget.api.write('$path/attempts', key, payload);
    }
    if (mounted) setState(() => result = saved);
  }

  void _retry() => setState(() {
    result = null;
    option = null;
    sequence.clear();
  });

  Future<String> _audioUrl(String key, [Object? optionId]) async =>
      (await widget.api.write('$path/audio', key, {
            'revision': data['revision'],
            'option_id': ?optionId,
          }))['url']
          as String;

  @override
  Widget build(BuildContext context) {
    final submitted = submission;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _intro(context),
        const SizedBox(height: 16),
        if (exercise['passage'] case final String passage) ...[
          LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Caption('Đoạn văn'),
                const SizedBox(height: 6),
                SelectableText(
                  passage,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w400, height: 1.7),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        _question(context),
        const SizedBox(height: 16),
        if (options.isEmpty)
          ..._writtenAnswer()
        else if (kind == 'sentence_order')
          _SentenceBuilder(
            options: options,
            sequence: sequence,
            correct: result?['correct'] as bool?,
            onChanged: answered ? null : (change) => setState(change),
          )
        else
          for (final (index, row) in options.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _choice(index, row),
            ),
        SizedBox(height: kind == 'sentence_order' ? 20 : 8),
        if (result case final saved?)
          _LessonResult(result: saved, onRetry: _retry, onNext: widget.onNext)
        else
          OnlineAction(
            label: offline ? 'Lưu lượt học offline' : 'Nộp câu trả lời',
            busyLabel: offline ? 'Đang lưu…' : 'Đang chấm…',
            intent:
                'lesson:${data['id']}:${data['revision']}:${jsonEncode(submitted)}',
            enabled: submitted != null && !recording,
            submit: (key) => _submit(key, submitted),
          ),
      ],
    );
  }

  Widget _intro(BuildContext context) => LearnerSurface(
    color: context.hanyu.soft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            lessonIcon(kind),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Caption(lessonLabel(data)),
                  const SectionTitle('Ghi nhớ'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          data['explanation'] as String,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5),
        ),
      ],
    ),
  );

  Widget _question(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final player = _lessonAudio();
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Caption('Câu hỏi'),
          const SizedBox(height: 6),
          Text(
            exercise['prompt'] as String,
            style: type.titleLarge?.copyWith(height: 1.45),
          ),
          if (exercise['reference_text'] case final String reference) ...[
            const SizedBox(height: 12),
            Text(
              reference,
              style: type.headlineSmall?.copyWith(
                color: context.hanyu.heading,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (exercise['reference_pinyin'] case final String pinyin)
            Text(
              pinyin,
              style: type.titleMedium?.copyWith(
                color: context.hanyu.interactive,
              ),
            ),
          if (player != null) ...[const SizedBox(height: 14), player],
        ],
      ),
    );
  }

  Widget? _lessonAudio() {
    if (!const {
      'pinyin',
      'pronunciation',
      'dictation',
      'listening',
    }.contains(kind)) {
      return null;
    }
    if (!offline) {
      // Each pinyin answer has its own sound instead.
      if (kind == 'pinyin' && options.isNotEmpty) return null;
      return OnlineAudio(
        label: 'Nghe bài học',
        secondary: true,
        load: _audioUrl,
      );
    }
    return switch (exercise['audio_text']) {
      final String text => Align(
        alignment: AlignmentDirectional.centerStart,
        child: PronunciationButton(
          hanzi: text,
          soundEnabled: widget.soundEnabled,
          soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
          label: 'Nghe bài học',
        ),
      ),
      _ => null,
    };
  }

  Widget _choice(int index, Json row) {
    final id = row['id'] as String;
    final text = row['text'] as String;
    final tone = (exercise['tone_audio'] as Json?)?[id];
    final tile = _AnswerTile(
      letter: String.fromCharCode(65 + index),
      text: text,
      selected: option == id,
      correct: option == id ? (result?['correct'] as bool?) : null,
      onTap: answered ? null : () => setState(() => option = id),
    );
    final Widget? sound = kind != 'pinyin'
        ? null
        : !offline
        ? SizedBox(
            width: 84,
            child: Semantics(
              label: 'Nghe $text',
              child: OnlineAudio(
                key: ValueKey(id),
                label: 'Nghe',
                compact: true,
                load: (key) => _audioUrl(key, id),
              ),
            ),
          )
        : tone is String
        ? PronunciationButton(
            hanzi: tone,
            soundEnabled: widget.soundEnabled,
            soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
            label: 'Nghe $text',
          )
        : null;
    if (sound == null) return tile;
    return Row(
      children: [
        Expanded(child: tile),
        const SizedBox(width: 10),
        sound,
      ],
    );
  }

  List<Widget> _writtenAnswer() {
    final recorded = audio;
    return [
      if (kind == 'pronunciation' && !offline && !answered) ...[
        LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Caption('Nói lại câu mẫu'),
              const SizedBox(height: 10),
              RecordingControls(
                recordedMessage: 'Đã thu xong. Bấm “Chép lời bản thu” để xem app nghe được gì.',
                onRecording: (value) => setState(() => recording = value),
                onRecorded: (value) => setState(() => audio = value),
              ),
              if (recorded != null && !recording) ...[
                const SizedBox(height: 12),
                OnlineAction(
                  label: 'Chép lời bản thu',
                  busyLabel: 'Đang nghe bản thu…',
                  secondary: true,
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
                      setState(
                        () => answer.text = reply['transcript'] as String,
                      );
                    }
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
      TextField(
        controller: answer,
        enabled: !answered,
        minLines: 2,
        maxLines: 4,
        maxLength: 400,
        style: Theme.of(context).textTheme.titleMedium,
        decoration: const InputDecoration(
          labelText: 'Câu trả lời',
          hintText: 'Nhập bằng chữ Hán',
          alignLabelWithHint: true,
        ),
        onChanged: (_) => setState(() {}),
      ),
    ];
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.labelLarge
        ?.copyWith(color: context.hanyu.muted),
  );
}

/// Fill and ink for something chosen, before and after it is marked.
(Color fill, Color ink) _markColors(BuildContext context, bool? correct) {
  final colors = context.hanyu;
  return switch (correct) {
    true => (colors.successSurface, colors.success),
    false => (colors.dangerSurface, colors.danger),
    null => (colors.soft, colors.interactive),
  };
}

class _AnswerTile extends StatelessWidget {
  const _AnswerTile({
    required this.letter,
    required this.text,
    required this.selected,
    required this.correct,
    required this.onTap,
  });
  final String letter, text;
  final bool selected;
  final bool? correct;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final (fill, ink) = _markColors(context, correct);
    final radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? fill : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? ink : colors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? ink : colors.page,
                      ),
                      child: correct == null
                          ? Text(
                              letter,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: selected ? colors.surface : colors.muted,
                              ),
                            )
                          : Icon(
                              correct! ? Icons.check : Icons.close,
                              size: 20,
                              color: colors.surface,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 18,
                        color: colors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Words are tapped from the bank into the sentence, and back out of it.
class _SentenceBuilder extends StatelessWidget {
  const _SentenceBuilder({
    required this.options,
    required this.sequence,
    required this.correct,
    required this.onChanged,
  });
  final List<Json> options;
  final List<String> sequence;
  final bool? correct;
  final void Function(VoidCallback)? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final (fill, ink) = _markColors(context, correct);
    final change = onChanged;
    final left = options.where((row) => !sequence.contains(row['id']));
    Widget word(Json row, String hint, VoidCallback onTap) => ActionChip(
      label: Text(row['text'] as String),
      labelStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontSize: 18,
        color: colors.ink,
        fontWeight: FontWeight.w600,
      ),
      backgroundColor: colors.surface,
      disabledColor: colors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      tooltip: hint,
      onPressed: change == null ? null : () => change(onTap),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Caption('Câu của bạn'),
        const SizedBox(height: 8),
        Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.all(12),
          alignment: AlignmentDirectional.centerStart,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: correct == null ? colors.border : ink,
              width: correct == null ? 1 : 2,
            ),
          ),
          child: sequence.isEmpty
              ? Text(
                  'Chạm từng từ bên dưới theo đúng thứ tự.',
                  style: TextStyle(color: colors.muted),
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final id in sequence)
                      word(
                        options.firstWhere((row) => row['id'] == id),
                        'Bỏ khỏi câu',
                        () => sequence.remove(id),
                      ),
                  ],
                ),
        ),
        if (left.isNotEmpty) ...[
          const SizedBox(height: 16),
          const _Caption('Các từ còn lại'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final row in left)
                word(
                  row,
                  'Thêm vào câu',
                  () => sequence.add(row['id'] as String),
                ),
            ],
          ),
        ] else if (change != null) ...[
          const SizedBox(height: 8),
          Text(
            'Chạm vào một từ trong câu để bỏ ra và xếp lại.',
            style: TextStyle(color: colors.muted),
          ),
        ],
      ],
    );
  }
}

class _LessonResult extends StatefulWidget {
  const _LessonResult({
    required this.result,
    required this.onRetry,
    required this.onNext,
  });
  final Json result;
  final VoidCallback onRetry;
  final VoidCallback? onNext;

  @override
  State<_LessonResult> createState() => _LessonResultState();
}

class _LessonResultState extends State<_LessonResult> {
  @override
  void initState() {
    super.initState();
    // On a small screen the result can start below the fold.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: const Duration(milliseconds: 250),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final correct = widget.result['correct'] as bool?;
    final (fill, ink) = _markColors(context, correct);
    final next = widget.onNext;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: LearnerSurface(
            color: fill,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(switch (correct) {
                    true => Icons.check_circle_rounded,
                    false => Icons.cancel_rounded,
                    null => Icons.download_done_rounded,
                  }, color: ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        switch (correct) {
                          true => 'Đúng',
                          false => 'Chưa đúng',
                          null => 'Đã lưu',
                        },
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: ink, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(widget.result['feedback'] as String),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (correct == false) ...[
          FilledButton(onPressed: widget.onRetry, child: const Text('Làm lại')),
          if (next != null)
            TextButton(onPressed: next, child: const Text('Bài tiếp theo')),
        ] else
          FilledButton(
            onPressed: next ?? () => Navigator.maybePop(context),
            child: Text(next == null ? 'Xong' : 'Bài tiếp theo'),
          ),
      ],
    );
  }
}
