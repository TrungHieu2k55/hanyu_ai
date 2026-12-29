import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../shared/online/online_widgets.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../data/vocabulary_offline_store.dart';
import '../domain/path_models.dart';
import 'lesson_word_practice.dart';
import 'lesson_mistake_scope.dart';

class VocabularyOfflineScreen extends StatefulWidget {
  const VocabularyOfflineScreen({
    required this.store,
    required this.soundEnabled,
    required this.initialLevel,
    super.key,
  });
  final VocabularyOfflineStore store;
  final bool soundEnabled;
  final int initialLevel;
  @override
  State<VocabularyOfflineScreen> createState() =>
      _VocabularyOfflineScreenState();
}

class _VocabularyOfflineScreenState extends State<VocabularyOfflineScreen>
    with WidgetsBindingObserver {
  late int level = widget.initialLevel;
  late Future<List<PathLesson>> lessons = widget.store.read(level);
  late Future<Map<String, Uint8List>> images = widget.store.readImages(level);
  bool busy = false;
  bool _autoStarted = false, _syncing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_autoStarted) return;
    _autoStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_syncOnReturn());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(_syncOnReturn());
    }
  }

  Future<void> _syncOnReturn() async {
    if (_syncing || busy) return;
    final store = LessonMistakeScope.maybeOf(context);
    if (store == null || store.api == null) return;
    _syncing = true;
    try {
      if (await store.pendingCount() > 0) await store.syncPending();
    } catch (_) {
      // Keep the pending local copy; the user can also retry from the sync button.
    } finally {
      _syncing = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _reload() => setState(() {
    lessons = widget.store.read(level);
    images = widget.store.readImages(level);
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Tải từ đã công bố để luyện flashcard, nhập chữ và ôn trên thiết bị. Phát âm dùng giọng tiếng Trung đã cài trên máy.',
      ),
      const SizedBox(height: 12),
      if (LessonMistakeScope.maybeOf(context) case final store?) ...[
        FutureBuilder<int>(
          future: store.pendingCount(),
          builder: (context, snapshot) {
            if (snapshot.data case final int pending) {
              return Text(
                pending == 0
                    ? 'Đã đồng bộ dữ liệu luyện tập trên thiết bị.'
                    : '$pending bản luyện chờ đồng bộ.',
              );
            }
            return const SizedBox.shrink();
          },
        ),
        OnlineAction(
          label: 'Đồng bộ bản luyện',
          intent: 'sync-offline:$level',
          enabled: !busy,
          submit: (_) async {
            await store.syncPending();
            if (mounted) setState(() {});
          },
        ),
        const SizedBox(height: 12),
      ],
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 1; i <= 6; i++)
            ChoiceChip(
              label: Text('HSK $i'),
              selected: i == level,
              onSelected: busy
                  ? null
                  : (_) => setState(() {
                      level = i;
                      lessons = widget.store.read(level);
                      images = widget.store.readImages(level);
                    }),
            ),
        ],
      ),
      const SizedBox(height: 12),
      OnlineAction(
        label: 'Tải / cập nhật gói HSK $level',
        intent: 'offline:$level',
        enabled: !busy,
        submit: (_) async {
          setState(() => busy = true);
          try {
            await widget.store.download(level);
            if (mounted) _reload();
          } finally {
            if (mounted) setState(() => busy = false);
          }
        },
      ),
      const SizedBox(height: 12),
      FutureBuilder<List<PathLesson>>(
        future: lessons,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return const Text('Gói không hợp lệ. Hãy tải lại khi có mạng.');
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) return const Text('Chưa có bài đã tải ở cấp này.');
          return LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${rows.length} bài đã tải',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Text(
                  'Lượt luyện cá nhân được lưu và đồng bộ khi mở lại có mạng.',
                ),
                for (final lesson in rows) ...[
                  const Divider(),
                  Text(
                    lesson.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text('${lesson.words.length} từ · v${lesson.revision}'),
                  FutureBuilder<Map<String, Uint8List>>(
                    future: images,
                    builder: (context, snapshot) => LessonWordPracticeButton(
                      words: lesson.words,
                      lessonRevisionKey: '${lesson.id}:v${lesson.revision}',
                      offlineImages: snapshot.data ?? const {},
                      enabled: snapshot.connectionState == ConnectionState.done,
                      soundEnabled: widget.soundEnabled,
                    ),
                  ),
                ],
                TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          await widget.store.remove(level);
                          if (mounted) _reload();
                        },
                  child: const Text('Gỡ gói đã tải'),
                ),
              ],
            ),
          );
        },
      ),
    ],
  );
}
