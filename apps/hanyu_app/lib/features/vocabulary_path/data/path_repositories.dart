import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../core/local/local_repository.dart';
import '../../vocabulary/domain/vocabulary_item.dart';
import 'local_path_content.dart';
import '../domain/path_models.dart';

class OnlinePathRepository implements PathRepository {
  OnlinePathRepository(
    this.api, {
    required this.owner,
    SharedPreferencesAsync? preferences,
  }) : _providedPrefs = preferences;

  final LearnerApi api;
  final String? owner;
  final _sessionPending = <String, PathPending>{};
  final SharedPreferencesAsync? _providedPrefs;
  late final SharedPreferencesAsync _prefs =
      _providedPrefs ?? SharedPreferencesAsync();
  static const _base = '/v1/study/vocabulary-path';

  String _key(String id) => 'hanyu.online.$owner.vocabulary-path.$id';

  Future<T> _call<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on LearnerApiError catch (e) {
      throw PathError(
        e.message,
        reload: const {
          'PATH_PROGRESS_CONFLICT',
          'PATH_LESSON_UNAVAILABLE',
          'IDEMPOTENCY_CONFLICT',
        }.contains(e.code),
      );
    }
  }

  @override
  Future<PathCatalog> catalog() => _call(() async {
    final value = await api.get(_base);
    final lessons = (value['items'] as List)
        .cast<PathJson>()
        .map(PathLesson.fromJson)
        .toList();
    final pending = <({String id, int time})>[];
    if (owner != null && lessons.isNotEmpty) {
      Map<String, Object?>? stored;
      try {
        stored = await _prefs.getAll(
          allowList: {for (final lesson in lessons) _key(lesson.id)},
        );
      } catch (_) {
        // A platform storage failure can still leave individual keys readable.
      }
      for (final lesson in lessons) {
        try {
          final raw = stored?[_key(lesson.id)];
          final data = stored == null
              ? await _read(lesson.id)
              : raw is String
              ? jsonDecode(raw) as PathJson
              : null;
          if (data != null &&
              (data['body'] as PathJson)['revision'] == lesson.revision) {
            pending.add((id: lesson.id, time: data['time'] as int));
          }
        } catch (_) {
          // One unreadable draft must not hide other drafts or the server catalog.
        }
      }
    }
    pending.sort((a, b) => b.time.compareTo(a.time));
    final pendingIds = pending.map((draft) => draft.id).toList(growable: false);
    return PathCatalog(
      lessons,
      resume: pendingIds.firstOrNull ?? value['resume'] as String?,
      pendingLessonIds: pendingIds,
      history: (value['history'] as List).cast<PathJson>(),
    );
  });

  @override
  Future<PathLesson> lesson(String id) =>
      _call(() async => PathLesson.fromJson(await api.get('$_base/$id')));

  Future<PathJson?> _read(String lesson) async {
    final raw = await _prefs.getString(_key(lesson));
    return raw == null ? null : jsonDecode(raw) as PathJson;
  }

  @override
  Future<PathPending?> pending(String id) async {
    if (owner == null) return _sessionPending[id];
    final data = await _read(id);
    return data == null
        ? null
        : PathPending(
            data['key'] as String,
            data['body'] as PathJson,
            submission: data['submission'] as bool,
          );
  }

  @override
  Future<void> discardPending(String id, String key) async {
    if ((await pending(id))?.key != key) return;
    if (owner == null) {
      _sessionPending.remove(id);
    } else {
      await _prefs.remove(_key(id));
    }
  }

  @override
  Future<PathProgress> retryPending(String id, PathPending operation) =>
      _call(() async {
        final route = operation.submission ? 'submit' : 'draft';
        final result = await api.write(
          '$_base/$id/$route',
          operation.key,
          operation.body,
          method: operation.submission ? 'POST' : 'PUT',
        );
        await discardPending(id, operation.key);
        return PathProgress.fromJson(result);
      });

  Future<PathProgress> _persistAndSend(String id, PathPending operation) async {
    final existing = await pending(id);
    if (existing != null && existing.key != operation.key) {
      throw const PathError(
        'Có thay đổi chưa lưu từ lần học trước. Hãy mở lại bài.',
        reload: true,
      );
    }
    if (existing == null && owner == null) {
      _sessionPending[id] = operation;
    } else if (existing == null) {
      await _prefs.setString(
        _key(id),
        jsonEncode({
          'key': operation.key,
          'body': operation.body,
          'submission': operation.submission,
          'time': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    }
    return retryPending(id, operation);
  }

  @override
  Future<PathProgress> save(
    PathLesson lesson,
    int version,
    PathDraft draft,
    String key,
  ) => _persistAndSend(
    lesson.id,
    PathPending(key, {
      'revision': lesson.revision,
      'version': version,
      ...draft.toJson(),
    }, submission: false),
  );

  @override
  Future<PathProgress> submit(
    PathLesson lesson,
    int version,
    List<int> answers,
    String key,
  ) => _persistAndSend(
    lesson.id,
    PathPending(key, {
      'revision': lesson.revision,
      'version': version,
      'answers': answers,
    }, submission: true),
  );

  @override
  Future<void> saveWord(PathLesson lesson, PathWord word) => _call(() async {
    await api.write('/v1/learning-items', const Uuid().v4(), {
      'source': {'kind': 'canonical', 'entry_id': word.id},
    });
  });
}

abstract class _SamplePathRepository implements PathRepository {
  const _SamplePathRepository();

  Future<PathJson> readState();
  Future<PathJson> updateState(PathJson Function(PathJson) change);

  @override
  Future<PathPending?> pending(String id) async => null;

  @override
  Future<PathProgress> retryPending(String id, PathPending operation) async =>
      throw const PathError('Bài local không có thao tác chờ đồng bộ.');

  @override
  Future<void> discardPending(String id, String key) async {}

  static int _answer(int index) => (index + 1) % 4;

  // The first lesson keeps the existing top-level save format for old installs.
  PathJson _progressFor(PathJson state, String id) =>
      id == firstLocalPathLessonId
      ? state
      : ((state['lessons'] as PathJson?)?[id] as PathJson? ?? {});

  PathLesson _lesson(String id, PathJson data) {
    final definition = localPathLessons[id];
    if (definition == null) {
      throw const PathError('Bài học này hiện không còn mở.', reload: true);
    }
    final words = definition.words;
    return PathLesson(
      id: id,
      revision: 1,
      level: definition.level,
      title: definition.title,
      wordCount: words.length,
      words: words,
      sample: true,
      progress: PathProgress.fromJson(_progressFor(data, id)),
      questions: [
        for (final (index, word) in words.take(5).indexed)
          PathQuestion(
            word.hanzi,
            words
                .where((item) => item.id != word.id)
                .map((item) => item.meaning)
                .take(3)
                .toList()
              ..insert(_answer(index), word.meaning),
          ),
      ],
    );
  }

  @override
  Future<PathCatalog> catalog() async {
    final data = await readState();
    final lessons = localPathLessons.keys
        .map((id) => _lesson(id, data))
        .toList();
    final inProgress = lessons.where((item) => item.progress.draft != null);
    final preferred = data['current_lesson'];
    return PathCatalog(
      lessons,
      resume:
          inProgress.where((item) => item.id == preferred).firstOrNull?.id ??
          inProgress.firstOrNull?.id,
    );
  }

  @override
  Future<PathLesson> lesson(String id) async => _lesson(id, await readState());

  @override
  Future<PathProgress> save(
    PathLesson lesson,
    int version,
    PathDraft draft,
    String key,
  ) => _update(
    lesson.id,
    version,
    key,
    (state) => {...state, 'draft': draft.toJson()},
  );

  @override
  Future<PathProgress> submit(
    PathLesson lesson,
    int version,
    List<int> answers,
    String key,
  ) => _update(lesson.id, version, key, (state) {
    final draft = PathProgress.fromJson(state).draft;
    if (answers.length != lesson.questions.length ||
        draft?.stage != 'quiz' ||
        draft?.index != lesson.questions.length - 1 ||
        draft?.answers.join(',') != answers.join(',')) {
      throw PathError(
        'Hãy trả lời và lưu đủ ${lesson.questions.length} câu trước khi nộp.',
      );
    }
    return {
      ...state,
      'draft': null,
      'score': answers.indexed
          .where((entry) => entry.$2 == _answer(entry.$1))
          .length,
      'assessment': {
        'lesson_id': lesson.id,
        'revision': lesson.revision,
        'items': [
          for (final (index, answer) in answers.indexed)
            {
              'entry_id': lesson.words[index].id,
              'hanzi': lesson.questions[index].hanzi,
              'options': lesson.questions[index].options,
              'selected': answer,
              'correct': _answer(index),
            },
        ],
      },
    };
  });

  Future<PathProgress> _update(
    String id,
    int version,
    String key,
    PathJson Function(PathJson) change,
  ) async {
    final stored = await updateState((state) {
      final progress = _progressFor(state, id);
      if (progress['request_key'] == key) return state;
      if ((progress['version'] as int? ?? 0) != version) {
        throw const PathError(
          'Bài học đã được cập nhật. Hãy mở lại bài.',
          reload: true,
        );
      }
      final updated = {
        ...change(progress),
        'version': version + 1,
        'request_key': key,
      };
      return {
        ...state,
        if (id == firstLocalPathLessonId)
          ...updated
        else
          'lessons': {...?state['lessons'] as PathJson?, id: updated},
        'current_lesson': id,
      };
    });
    return PathProgress.fromJson(_progressFor(stored, id));
  }
}

// Only opened explicitly in dev. Never write draft words into the online
// vocabulary, review schedule or official course progress.
class DevPathRepository extends _SamplePathRepository {
  DevPathRepository(String owner, {SharedPreferencesAsync? preferences})
    : _key = 'hanyu.preview.v1.${Uri.encodeComponent(owner)}',
      _prefs = preferences ?? SharedPreferencesAsync() {
    if (const bool.fromEnvironment('dart.vm.product') || owner.trim().isEmpty) {
      throw const PathError('Bài học thử không khả dụng.');
    }
  }

  final String _key;
  final SharedPreferencesAsync _prefs;
  static Future<void> _writes = Future.value();

  @override
  Future<PathJson> readState() async {
    final value = await _prefs.getString(_key);
    return value == null ? {} : jsonDecode(value) as PathJson;
  }

  @override
  Future<PathJson> updateState(PathJson Function(PathJson) change) {
    final write = _writes.then((_) async {
      final next = change(await readState());
      await _prefs.setString(_key, jsonEncode(next));
      return next;
    });
    _writes = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  @override
  Future<void> saveWord(PathLesson lesson, PathWord word) async =>
      throw const PathError('Từ mẫu chưa thể lưu vào bộ ôn trực tuyến.');
}

class LocalPathRepository extends _SamplePathRepository {
  const LocalPathRepository(this.storage, {this.onWordSaved});
  final LocalRepository storage;
  final Future<void> Function()? onWordSaved;

  @override
  Future<PathJson> readState() => storage.loadVocabularyPath();

  @override
  Future<PathJson> updateState(PathJson Function(PathJson) change) =>
      storage.updateVocabularyPath(change);

  @override
  Future<void> saveWord(PathLesson lesson, PathWord word) async {
    var data = await storage.load();
    final matching = data.words
        .where(
          (item) =>
              item.entry.hanzi == word.hanzi &&
              item.entry.pinyin == word.pinyin,
        )
        .firstOrNull;
    final id = matching?.entry.id ?? 'personal:path-${word.id}';
    if (matching?.saved == true) {
      await onWordSaved?.call();
      return;
    }
    if (matching == null) {
      data = await storage.putWord(
        VocabularyItem(
          id: id,
          level: null,
          personal: true,
          hanzi: word.hanzi,
          pinyin: word.pinyin,
          vietnamese: word.meaning,
          exampleHanzi: word.example,
          exampleVietnamese: word.translation,
        ),
        revision: data.revision,
        operationId: const Uuid().v4(),
      );
    }
    await storage.saveWord(
      id,
      true,
      revision: data.revision,
      operationId: const Uuid().v4(),
    );
    await onWordSaved?.call();
  }
}
