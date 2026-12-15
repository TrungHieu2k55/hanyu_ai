import '../../features/vocabulary_path/data/lesson_mistake_store.dart';
import '../../features/vocabulary_path/presentation/lesson_mistake_scope.dart';

import 'package:doanchuyennganh2/shared/widgets/learner_navigation_bar.dart';
import 'package:doanchuyennganh2/shared/widgets/learner_web_navigation.dart';
import 'package:doanchuyennganh2/shared/widgets/status_panel.dart';
import 'package:doanchuyennganh2/shared/widgets/figma_icon.dart';

import '../../features/auth/presentation/auth_screen.dart';
import '../../features/extended_learning/presentation/study_catalog_screen.dart';
import '../../features/extended_learning/presentation/study_collections_screen.dart';
import '../../features/extended_learning/domain/study_lesson.dart';
import '../../features/extended_learning/presentation/study_lesson_screen.dart';
import '../../features/extended_learning/presentation/study_progress_screen.dart';
import '../../features/extended_learning/presentation/study_settings_screen.dart';
import '../../features/practice/presentation/local_practice_home.dart';
import '../../features/practice/presentation/handwriting_lookup_screen.dart';
import '../../features/practice/presentation/local_photo_demo.dart';
import '../../features/writing/data/writing_samples.dart';
import '../../features/writing/presentation/stroke_guide_screen.dart';
import '../../features/writing/presentation/stroke_practice_screen.dart';
import '../../features/profile/presentation/local_profile_home.dart';
import '../../features/vocabulary/presentation/local_learning_home.dart';
import '../../features/content/presentation/local_catalog_screen.dart';
import '../../features/content/application/learning_catalog.dart';
import '../../features/exam/domain/local_exam.dart';
import '../../features/support/domain/local_feedback.dart';
import '../../features/support/presentation/local_feedback_screen.dart';
import '../../features/support/presentation/local_help_screen.dart';
import '../../features/practice/domain/local_practice.dart';
import '../../features/practice/presentation/practice_catalog.dart';
import '../../features/practice/presentation/local_writing.dart';
import '../../features/practice/presentation/local_photo.dart';
import '../../features/practice/presentation/local_conversation.dart';

import 'package:doanchuyennganh2/features/exam/presentation/local_exam_catalog.dart';
import 'package:doanchuyennganh2/features/exam/presentation/local_exam_instructions.dart';
import 'package:doanchuyennganh2/features/exam/presentation/local_exam_runner.dart';
import 'package:doanchuyennganh2/features/exam/presentation/local_exam_result.dart';
import 'package:doanchuyennganh2/features/progress/presentation/local_progress_screen.dart';
import 'package:doanchuyennganh2/features/review/presentation/local_review_screen.dart';
import 'package:flutter/material.dart';
import 'package:doanchuyennganh2/features/onboarding/presentation/guest_preview_screen.dart';
import 'package:doanchuyennganh2/features/settings/presentation/device_permission_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:doanchuyennganh2/app/learner_shell.dart';
import 'package:doanchuyennganh2/core/local/local_models.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/vocabulary/presentation/local_vocabulary_screen.dart';
import 'package:doanchuyennganh2/features/vocabulary/presentation/local_word_detail.dart';
import 'package:doanchuyennganh2/features/vocabulary/presentation/local_word_editor.dart';
import 'package:doanchuyennganh2/features/settings/presentation/local_settings_screen.dart';
import 'package:doanchuyennganh2/features/settings/presentation/appearance_settings.dart';
import 'package:doanchuyennganh2/core/theme/app_appearance.dart';
import 'package:doanchuyennganh2/features/settings/presentation/local_data_screen.dart';
import 'package:doanchuyennganh2/shared/widgets/brand_mark.dart';
import 'package:doanchuyennganh2/shared/widgets/detail_scaffold.dart';
import 'package:doanchuyennganh2/shared/ui_tokens.dart';

import 'local_drafts.dart';
import 'local_providers.dart';

final Provider<GoRouter> localRouterProvider = Provider<GoRouter>((ref) {
  Widget reviewWorkspace(Widget child, double width) => Align(
    alignment: Alignment.topLeft,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: child,
    ),
  );
  Widget page(Widget Function(LocalSnapshot data) build) =>
      _LocalDataPage(builder: build);
  GoRoute route(
    String path,
    Widget Function(BuildContext, GoRouterState) build,
  ) => GoRoute(
    path: path,
    onExit: (context, state) => ref.read(localDraftsProvider).mayLeave(context),
    // Each route scrolls independently. Keep the nested Navigator bounded.
    builder: (context, state) => ListView(
      key: ValueKey(state.uri.path),
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: MediaQuery.sizeOf(context).width >= 1024
          ? const EdgeInsets.fromLTRB(28, 32, 28, 32)
          : const EdgeInsets.fromLTRB(20, 12, 20, 16),
      children: [build(context, state)],
    ),
  );
  late final GoRouter router;
  router = GoRouter(
    initialLocation: '/learn',
    routes: [
      GoRoute(path: '/', redirect: (_, _) => '/learn'),
      ShellRoute(
        builder: (context, state, child) =>
            _LocalShell(path: state.uri.path, child: child),
        routes: [
          route(
            '/learn',
            (_, _) => page(
              (d) => LocalLearningHome(
                data: d,
                now: ref.read(localClockProvider)(),
              ),
            ),
          ),
          route('/learn/words', (_, state) {
            final query = state.uri.queryParameters['q'] ?? '';
            return page(
              (d) => LocalVocabularyScreen(
                data: d,
                initialQuery: query,
                key: ValueKey(query),
              ),
            );
          }),
          route(
            '/review',
            (_, _) =>
                page((d) => reviewWorkspace(LocalReviewLanding(data: d), 620)),
          ),
          route(
            '/saved',
            (_, _) =>
                page((d) => LocalVocabularyScreen(data: d, savedOnly: true)),
          ),
          route(
            '/review/session/:id',
            (_, state) => page((d) {
              final session = d.review.find(state.pathParameters['id']!);
              return session == null
                  ? const Text('Không tìm thấy phiên ôn.')
                  : reviewWorkspace(
                      LocalReviewScreen(
                        key: ValueKey(session.id),
                        session: session,
                        dueDates: d.review.dueDates,
                        revision: d.revision,
                        soundEnabled: d.preferences.sound,
                      ),
                      420,
                    );
            }),
          ),
          route('/practice', (_, _) => const LocalPracticeHome()),
          route(
            '/practice/handwriting',
            (_, _) => const HandwritingLookupScreen(),
          ),
          route('/practice/strokes', (_, _) => const LocalStrokePicker()),
          route('/practice/strokes/:character', (context, state) {
            final sample = writingSamples
                .where((row) => row.$1 == state.pathParameters['character'])
                .firstOrNull;
            if (sample == null) {
              return const StatusPanel(
                icon: Icons.edit_off_outlined,
                title: 'Chưa có mẫu nét',
                message: 'Quay lại để chọn chữ đang có trong danh sách.',
              );
            }
            return StrokeGuideScreen(
              hanzi: sample.$1,
              pinyin: sample.$2,
              meaning: sample.$3,
              onPractice: () =>
                  GoRouter.of(context)
                      .push('/practice/strokes/person/practice'),
              onFreeWriting: () =>
                  GoRouter.of(context).push('/practice/handwriting'),
            );
          }),
          route(
            '/practice/strokes/person/practice',
            (context, _) => StrokePracticeScreen(
              onBackToGuide: () => context.canPop()
                  ? context.pop()
                  : context.go('/practice/strokes/${Uri.encodeComponent('人')}'),
            ),
          ),

          route('/practice/lessons', (_, _) => const StudyCatalogScreen()),
          route(
            '/practice/lessons/:id',
            (_, state) => page((d) {
              final id = state.pathParameters['id'];
              final lesson = studyLessons
                  .where((item) => item.id == id)
                  .firstOrNull;
              if (lesson == null) {
                return const StatusPanel(
                  icon: Icons.search_off,
                  title: 'Không tìm thấy bài',
                  message: 'Quay lại danh mục để chọn bài khác.',
                );
              }
              return StudyLessonScreen(
                key: ValueKey(lesson.id),
                lesson: lesson,
                soundEnabled: d.preferences.sound,
              );
            }),
          ),
          route(
            '/learn/decks',
            (_, _) => page((d) => StudyCollectionsScreen(snapshot: d)),
          ),
          route(
            '/learn/decks/:id',
            (_, state) => page(
              (d) => StudyCollectionsScreen(
                snapshot: d,
                deckId: state.pathParameters['id'],
              ),
            ),
          ),
          route(
            '/learn/history',
            (_, _) => page((d) => StudyLookupHistoryScreen(snapshot: d)),
          ),
          route(
            '/progress/goals',
            (_, _) => page(
              (d) => StudyGoalsScreen(
                snapshot: d,
                now: ref.read(localClockProvider)(),
              ),
            ),
          ),
          route(
            '/progress/mistakes',
            (_, _) => page((d) => StudyMistakesScreen(snapshot: d)),
          ),
          route('/profile/reminder', (_, _) => const StudyReminderScreen()),
          route('/profile/offline', (_, _) => const StudyOfflineScreen()),
          route(
            '/profile/offline/:level',
            (_, state) => StudyOfflinePackScreen(
              level: int.tryParse(state.pathParameters['level']!),
            ),
          ),

          for (final kind in PracticeKind.values) ...[
            route(
              practicePathForRoute(kind),
              (_, _) => page((d) => PracticeCatalog(kind: kind, data: d)),
            ),
            route(
              '${practicePathForRoute(kind)}/new',
              (_, state) => page((d) {
                if (kind == PracticeKind.writing) {
                  return const LocalWritingEditor(key: ValueKey('new-writing'));
                }
                if (kind == PracticeKind.photo) {
                  return const LocalPhotoEditor(key: ValueKey('new-photo'));
                }
                final matches = catalogScenarios(
                  d.catalog,
                ).where((s) => s.id == state.uri.queryParameters['scenario']);
                if (matches.isEmpty) {
                  return const Text(
                    'Tình huống không tồn tại. Quay lại chọn tình huống.',
                  );
                }
                return LocalConversationEditor(
                  key: ValueKey('new-conversation:${matches.first.id}'),
                  scenario: matches.first,
                );
              }),
            ),
            route(
              '${practicePathForRoute(kind)}/:id',
              (_, state) => page((d) {
                final entry = d.practice
                    .where(
                      (e) =>
                          e.id == state.pathParameters['id'] && e.kind == kind,
                    )
                    .firstOrNull;
                if (entry == null) {
                  return const Text(
                    'Bản này không còn trên thiết bị. Quay lại lịch sử để chọn bản khác.',
                  );
                }
                return switch (kind) {
                  PracticeKind.writing => LocalWritingEditor(
                    key: ValueKey(entry.id),
                    entry: entry,
                  ),
                  PracticeKind.photo => LocalPhotoEditor(
                    key: ValueKey(entry.id),
                    entry: entry,
                  ),
                  PracticeKind.conversation => LocalConversationEditor(
                    key: ValueKey(entry.id),
                    entry: entry,
                  ),
                };
              }),
            ),
          ],
          route(
            '/learn/catalog',
            (_, _) => page((d) => LocalCatalogScreen(data: d)),
          ),
          route('/exams', (_, _) => page((d) => LocalExamCatalog(data: d))),
          route(
            '/exams/packages/:id/instructions',
            (_, state) => page((d) {
              final matches = catalogExams(d.catalog)
                  .where((p) => p.id == state.pathParameters['id']);
              return matches.isEmpty
                  ? const Text('Không tìm thấy bộ đề.')
                  : LocalExamInstructions(
                      pack: matches.first,
                      data: d,
                      mode: switch (state.uri.queryParameters['mode']) {
                        'listening' => LocalExamMode.listeningPractice,
                        'full' => LocalExamMode.fullExam,
                        _ => LocalExamMode.readingPractice,
                      },
                    );
            }),
          ),
          route(
            '/exams/packages/:id',
            (_, state) => page((d) {
              final matches = catalogExams(d.catalog)
                  .where((p) => p.id == state.pathParameters['id']);
              return matches.isEmpty
                  ? const Text('Không tìm thấy bộ đề.')
                  : LocalExamPackagePreview(pack: matches.first);
            }),
          ),
          route(
            '/exams/attempts/:id',
            (_, state) => page((d) {
              final attempt = d.exams.find(state.pathParameters['id']!);
              return attempt == null
                  ? const Text('Bài không còn tồn tại trên thiết bị.')
                  : attempt.done
                  ? LocalExamResult(
                      key: ValueKey('result:${attempt.id}'),
                      attempt: attempt,
                    )
                  : LocalExamRunner(
                      key: ValueKey(attempt.id),
                      attempt: attempt,
                      revision: d.revision,
                    );
            }),
          ),
          route(
            '/progress',
            (_, _) => page(
              (d) => LocalProgressScreen(
                data: d,
                now: ref.read(localClockProvider)(),
              ),
            ),
          ),
          route('/profile', (_, _) => page((d) => LocalProfileHome(data: d))),
          route(
            '/personal/new',
            (_, _) => page((d) => LocalWordEditor(data: d)),
          ),
          route(
            '/words/:id',
            (_, s) => page((d) {
              final word = d.find(s.pathParameters['id']!);
              return word == null
                  ? const Text(
                      'Từ không còn tồn tại. Quay lại danh sách để chọn từ khác.',
                    )
                  : LocalWordDetail(
                      key: ValueKey(word.entry.id),
                      word: word,
                      revision: d.revision,
                      soundEnabled: d.preferences.sound,
                    );
            }),
          ),
          route(
            '/words/:id/edit',
            (_, s) => page((d) {
              final word = d.find(s.pathParameters['id']!);
              return word == null || !word.entry.personal
                  ? const Text('Không tìm thấy từ riêng để sửa.')
                  : LocalWordEditor(
                      key: ValueKey('edit:${word.entry.id}'),
                      data: d,
                      word: word,
                    );
            }),
          ),
          route(
            '/profile/edit',
            (_, _) => page((d) => LocalProfileScreen(data: d)),
          ),
          route('/help', (_, _) => page((d) => LocalHelpScreen(data: d))),
          route('/privacy', (_, _) => const LocalPrivacyScreen()),
          route(
            '/permissions',
            (context, _) => DevicePermissionScreen(
              onPhoto: () => context.go('/photos/new'),
              onConversation: () => context.go('/conversations'),
            ),
          ),
          route(
            '/feedback',
            (_, _) => page((d) => LocalFeedbackListScreen(data: d)),
          ),
          route(
            '/feedback/new',
            (_, state) => page(
              (d) => LocalFeedbackScreen(
                data: d,
                source: state.extra is FeedbackContext
                    ? state.extra as FeedbackContext
                    : null,
              ),
            ),
          ),
          route(
            '/feedback/:id/:revision',
            (_, state) => page((d) {
              final report = d.feedback
                  .where(
                    (r) =>
                        r.id == state.pathParameters['id'] &&
                        r.revision.toString() ==
                            state.pathParameters['revision'],
                  )
                  .firstOrNull;
              return report == null
                  ? const Text('Không tìm thấy phiên bản báo lỗi.')
                  : LocalFeedbackScreen(
                      key: ValueKey('${report.id}:${report.revision}'),
                      data: d,
                      report: report,
                    );
            }),
          ),
          route(
            '/settings',
            (_, _) => page((d) => LocalSettingsScreen(data: d)),
          ),
          route('/settings/appearance', (_, _) => const AppearanceSettings()),
          route(
            '/data',
            (_, _) => page((d) => LocalDataScreen(revision: d.revision)),
          ),
        ],
      ),
      GoRoute(
        path: '/guest',
        builder: (context, state) =>
            GuestPreviewScreen(onExit: () => context.go('/profile')),
      ),
      GoRoute(path: '/profile/account', builder: (_, _) => const AuthScreen()),
      GoRoute(
        path: '/preview/handwriting',
        builder: (_, _) => const DetailScaffold(
          title: 'Viết tay · Khu xem mẫu',
          body: HandwritingLookupScreen(preview: true),
        ),
      ),
      GoRoute(
        path: '/preview/photos',
        builder: (_, _) => const DetailScaffold(
          title: 'Đọc ảnh · Khu xem mẫu',
          body: LocalPhotoDemo(),
        ),
      ),
      GoRoute(
        path: '/preview',
        builder: (context, state) => const _PreviewRoute(),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Không tìm thấy trang này.'),
              TextButton(
                onPressed: () => context.go('/learn'),
                child: const Text('Về học từ'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});

class LocalHanyuApp extends ConsumerWidget {
  const LocalHanyuApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    debugShowCheckedModeBanner: false,
    title: 'Hanyu AI',
    theme: AppTheme.learner,
    darkTheme: AppTheme.learnerDark,
    themeAnimationDuration: Duration.zero,
    themeMode: AppAppearance.modeOf(context),
    routerConfig: ref.watch(localRouterProvider),
    builder: (_, child) =>
        LessonMistakeScope(store: LessonMistakeStore('local'), child: child!),
  );
}

class _LocalDataPage extends ConsumerWidget {
  const _LocalDataPage({required this.builder});
  final Widget Function(LocalSnapshot) builder;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(localControllerProvider)
      .when(
        skipLoadingOnRefresh: false,
        data: builder,
        loading: () => const StatusPanel(
          icon: Icons.hourglass_empty,
          title: 'Đang mở dữ liệu',
          message: 'Đang đọc tiến độ và học liệu trên thiết bị.',
          loading: true,
        ),
        error: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StatusPanel(
              icon: Icons.storage_outlined,
              title: 'Kho dữ liệu chưa sẵn sàng',
              message: 'Chưa mở được dữ liệu trên thiết bị. Không tự chuyển sang lưu tạm hoặc xóa dữ liệu.',
              actionLabel: 'Thử mở lại',
              onAction: () => ref.invalidate(localControllerProvider),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.push('/preview'),
              child: const Text('Chỉ xem giao diện mẫu, không lưu'),
            ),
          ],
        ),
      );
}

class _LocalShell extends StatelessWidget {
  const _LocalShell({required this.path, required this.child});
  final String path;
  final Widget child;

  String get pageTitle => switch (path.split('/').skip(1).toList()) {
    ['learn'] => 'Học hôm nay',
    ['learn', 'words'] => 'Tra từ',
    ['learn', 'decks', ...] => 'Bộ từ tùy chỉnh',
    ['learn', 'history'] => 'Lịch sử tra cứu',
    ['practice', 'lessons', ...] => 'Bài luyện',
    ['progress', 'goals'] => 'Thử thách & huy hiệu',
    ['progress', 'mistakes'] => 'Sổ lỗi cá nhân',
    ['profile', 'reminder'] => 'Nhắc lịch học',
    ['profile', 'offline', ...] => 'Gói bài học offline',
    ['learn', 'catalog'] => 'Gói học liệu',
    ['words', _, 'edit'] => 'Sửa từ riêng',
    ['words', _] => 'Chi tiết từ',
    ['saved'] => 'Từ đã lưu',
    ['personal', 'new'] => 'Thêm từ riêng',
    ['review', ...] => 'Ôn tập',
    ['practice'] => 'Luyện tập',
    ['practice', 'handwriting'] => 'Viết tay để tra chữ',
    ['practice', 'strokes'] => 'Luyện theo nét',
    ['practice', 'strokes', 'person', 'practice'] => 'Tập theo nét',
    ['practice', 'strokes', ...] => 'Thứ tự nét viết',
    ['writing', ...] => 'Viết chữ',
    ['photos', 'new'] => 'Chụp ảnh để tra chữ',
    ['photos', ...] => 'Ảnh và văn bản',
    ['conversations', ...] => 'Hội thoại',
    ['exams', ...] => 'Thi thử',
    ['progress'] => 'Tiến độ',
    ['profile', 'edit'] => 'Sửa hồ sơ',
    ['profile'] => 'Cá nhân',
    ['settings'] => 'Cài đặt',
    ['settings', 'appearance'] => 'Giao diện',
    ['data'] => 'Dữ liệu',
    ['help'] => 'Hướng dẫn',
    ['privacy'] => 'Quyền riêng tư',
    ['permissions'] => 'Quyền thiết bị',
    ['feedback', ...] => 'Báo lỗi',
    _ => 'Học tiếng Trung',
  };

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 1024;
    final medium = width >= 760 && !wide;
    final selected =
        path.startsWith('/review') ||
            path == '/saved' ||
            path.startsWith('/personal')
        ? 1
        : (path.startsWith('/practice') ||
              path.startsWith('/exams') ||
              path.startsWith('/writing') ||
              path.startsWith('/photos') ||
              path.startsWith('/conversations'))
        ? 2
        : path.startsWith('/progress')
        ? 3
        : (path.startsWith('/profile') ||
              path.startsWith('/feedback') ||
              path.startsWith('/settings/') ||
              [
                '/settings',
                '/data',
                '/help',
                '/privacy',
                '/permissions',
              ].contains(path))
        ? 4
        : 0;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final isHome = path == '/learn';
    final isTab = learnerPaths.contains(path);
    final focusedTask =
        path.startsWith('/practice/') ||
        path.startsWith('/review/session/') ||
        path == '/photos/new';
    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(_backLocation(selected));
      }
    }

    final body = SafeArea(
      top: false,
      bottom: wide || medium || focusedTask || keyboardOpen,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            children: [
              if ((wide || medium) && !isTab && !focusedTask)
                Align(
                  alignment: Alignment.centerLeft,
                  child: BackButton(onPressed: back),
                ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
    void navigate(String target) => context.go(target);
    final browserNavigation = LearnerWebNavigation(
      selectedIndex: selected,
      path: path,
      navigate: navigate,
      compact: medium,
    );
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleMedium!.copyWith(
      fontWeight: FontWeight.w700,
    );
    final titleWidth =
        (width -
                (isHome
                    ? 117
                    : isTab
                    ? 40
                    : 80))
            .clamp(1.0, double.infinity);
    final painter = TextPainter(
      text: TextSpan(text: pageTitle, style: titleStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: isHome ? 1 : 2,
    )..layout(maxWidth: titleWidth);
    final toolbarHeight = (painter.height + 20)
        .clamp(64.0, double.infinity)
        .toDouble();
    painter.dispose();
    final title = Text(
      pageTitle,
      style: titleStyle,
      maxLines: isHome ? 1 : 2,
      overflow: TextOverflow.ellipsis,
    );
    return Scaffold(
      appBar: wide || medium
          ? null
          : AppBar(
              toolbarHeight: toolbarHeight,
              centerTitle: false,
              titleSpacing: isTab ? 20 : 4,
              leadingWidth: 64,
              leading: isTab ? null : BackButton(onPressed: back),
              title: isHome
                  ? Row(
                      children: [
                        const BrandMark(),
                        const SizedBox(width: 10),
                        const Expanded(child: Text('Hanyu AI')),
                      ],
                    )
                  : title,
              actions: [
                if (isHome)
                  IconButton(
                    tooltip: 'Mở trang cá nhân',
                    onPressed: () => navigate('/profile'),
                    icon: const FigmaIcon(FigmaGlyph.person),
                  ),
              ],
            ),
      body: wide
          ? SafeArea(
              bottom: false,
              child: FocusTraversalGroup(
                policy: WidgetOrderTraversalPolicy(),
                child: Row(
                  children: [
                    browserNavigation,
                    Expanded(child: body),
                  ],
                ),
              ),
            )
          : medium
          ? SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (!keyboardOpen) browserNavigation,
                  Expanded(child: body),
                ],
              ),
            )
          : body,
      bottomNavigationBar: wide || medium || focusedTask || keyboardOpen
          ? null
          : LearnerNavigationBar(
              labels: learnerLabels,
              selectedIndex: selected,
              onSelected: (i) => navigate(learnerPaths[i]),
            ),
    );
  }

  String _backLocation(int selected) {
    if (path == '/settings/appearance') return '/settings';
    if (path.startsWith('/practice/lessons/')) return '/practice/lessons';
    if (path == '/practice/strokes/person/practice') {
      return '/practice/strokes/${Uri.encodeComponent('人')}';
    }
    if (path.startsWith('/practice/strokes/')) return '/practice/strokes';
    return learnerPaths[selected];
  }
}

class _PreviewRoute extends StatelessWidget {
  const _PreviewRoute();
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Material(
        color: context.hanyu.soft,
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              TextButton.icon(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/learn');
                  }
                },
                icon: const Icon(Icons.arrow_back),
                label: const Text('Về bản lưu local'),
              ),
              const Expanded(
                child: Text(
                  'Khu mẫu · chỉ giữ RAM',
                  style: TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ),
      const Expanded(child: LearnerShell()),
    ],
  );
}

String practicePathForRoute(PracticeKind kind) => switch (kind) {
  PracticeKind.writing => '/writing',
  PracticeKind.photo => '/photos',
  PracticeKind.conversation => '/conversations',
};
