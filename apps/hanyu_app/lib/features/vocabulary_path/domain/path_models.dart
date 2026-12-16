typedef PathJson = Map<String, dynamic>;

class PathDraft {
  const PathDraft(this.stage, this.index, [this.answers = const []]);

  factory PathDraft.fromJson(PathJson json) => PathDraft(
    json['stage'] as String,
    json['index'] as int,
    List<int>.from(json['answers'] as List),
  );

  final String stage;
  final int index;
  final List<int> answers;
  bool get inQuiz => stage == 'quiz';

  PathJson toJson() => {'stage': stage, 'index': index, 'answers': answers};
}

class PathProgress {
  const PathProgress({this.version = 0, this.draft, this.score});

  factory PathProgress.fromJson(PathJson json) => PathProgress(
    version: json['version'] as int? ?? 0,
    draft: json['draft'] is PathJson
        ? PathDraft.fromJson(json['draft'] as PathJson)
        : null,
    score: json['score'] as int?,
  );

  final int version;
  final PathDraft? draft;
  final int? score;
}

class PathWord {
  const PathWord(
    this.id,
    this.hanzi,
    this.pinyin,
    this.meaning,
    this.example,
    this.translation, {
    this.illustration,
  });

  factory PathWord.fromJson(PathJson v) => PathWord(
    v['entry_id'] as String,
    v['hanzi'] as String,
    v['pinyin'] as String,
    v['vietnamese'] as String,
    v['example_hanzi'] as String,
    v['example_vietnamese'] as String,
    illustration: v['illustration'] as PathJson?,
  );

  final String id, hanzi, pinyin, meaning, example, translation;
  final PathJson? illustration;
}

class PathQuestion {
  const PathQuestion(this.hanzi, this.options);

  factory PathQuestion.fromJson(PathJson v) => PathQuestion(
    v['hanzi'] as String,
    List<String>.from(v['options'] as List),
  );

  final String hanzi;
  final List<String> options;
}

class PathLesson {
  const PathLesson({
    required this.id,
    required this.revision,
    required this.level,
    required this.title,
    required this.wordCount,
    required this.progress,
    this.words = const [],
    this.questions = const [],
    this.sample = false,
  });

  factory PathLesson.fromJson(PathJson v) {
    final words = (v['words'] as List? ?? const [])
        .cast<PathJson>()
        .map(PathWord.fromJson)
        .toList();
    return PathLesson(
      id: v['id'] as String,
      revision: v['revision'] as int,
      level: v['hsk_level'] as int,
      title: v['title'] as String,
      wordCount: v['word_count'] as int? ?? words.length,
      words: words,
      questions: (v['questions'] as List? ?? const [])
          .cast<PathJson>()
          .map(PathQuestion.fromJson)
          .toList(),
      progress: PathProgress.fromJson(v),
    );
  }

  final String id, title;
  final int revision, level, wordCount;
  final List<PathWord> words;
  final List<PathQuestion> questions;
  final PathProgress progress;
  final bool sample;
}

class PathCatalog {
  const PathCatalog(
    this.lessons, {
    this.resume,
    this.history = const [],
    this.pendingLessonIds = const [],
  });
  final List<PathLesson> lessons;
  final String? resume;
  final List<PathJson> history;
  final List<String> pendingLessonIds;

  PathLesson? resumeForLevel(int level) {
    final candidates = {
      for (final lesson in lessons)
        if (lesson.level == level) lesson.id: lesson,
    };
    return candidates[resume] ??
        pendingLessonIds.map((id) => candidates[id]).nonNulls.firstOrNull ??
        candidates.values
            .where((lesson) => lesson.progress.draft != null)
            .firstOrNull;
  }
}

class PathPending {
  const PathPending(this.key, this.body, {required this.submission});

  final String key;
  final PathJson body;
  final bool submission;
  PathDraft? get draft => submission ? null : PathDraft.fromJson(body);
  int get revision => body['revision'] as int;
}

abstract interface class PathRepository {
  Future<PathCatalog> catalog();
  Future<PathLesson> lesson(String id);
  Future<PathPending?> pending(String id);
  Future<PathProgress> retryPending(String id, PathPending operation);
  Future<void> discardPending(String id, String key);
  Future<PathProgress> save(
    PathLesson lesson,
    int version,
    PathDraft draft,
    String key,
  );
  Future<PathProgress> submit(
    PathLesson lesson,
    int version,
    List<int> answers,
    String key,
  );
  Future<void> saveWord(PathLesson lesson, PathWord word);
}

class PathError implements Exception {
  const PathError(this.message, {this.reload = false});
  final String message;
  final bool reload;
  @override
  String toString() => message;
}
