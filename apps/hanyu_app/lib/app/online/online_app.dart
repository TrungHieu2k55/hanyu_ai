import '../../features/home/presentation/learn_review_card.dart';
import '../../features/vocabulary_path/data/lesson_mistake_store.dart';
import '../../features/vocabulary_path/presentation/lesson_mistake_scope.dart';
import '../../features/vocabulary_path/data/path_repositories.dart';
import '../../features/vocabulary_path/presentation/path_screens.dart';
import '../../features/vocabulary_path/presentation/study_level_button.dart';
import '../../features/vocabulary_path/presentation/learning_plan_screen.dart';
import '../../features/guided_greeting/online/online_guided_greeting.dart';

import 'dart:async';

import '../../shared/widgets/async_commit_button.dart';
import '../../shared/widgets/brand_mark.dart';
import '../../shared/widgets/figma_icon.dart';
import '../../shared/widgets/learner_web_navigation.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/widgets/learner_navigation_bar.dart';
import '../../shared/widgets/learner_surface.dart';
import '../../core/network/learner_api.dart';
import '../../core/theme/app_appearance.dart';
import '../../features/auth/online/online_auth.dart';
import '../../features/auth/online/online_credentials_screen.dart';
import '../../features/admin/online/online_admin.dart';
import '../../features/exam/online/online_exams.dart';
import '../../shared/online/online_navigation.dart';
import '../../features/practice/online/online_practice_home.dart';
import '../../features/profile/online/online_profile.dart';
import '../../features/roleplay/online/online_roleplay.dart';
import '../../features/extended_learning/online/online_study.dart';
import '../../features/vocabulary/online/online_vocabulary.dart';
import '../../features/review/online/online_review.dart';
import '../../features/progress/online/online_progress.dart';
import '../../features/content/online/online_library.dart';
import '../../shared/online/online_widgets.dart';
import '../../features/writing/online/online_writing.dart';

class OnlineApp extends StatefulWidget {
  const OnlineApp({super.key, required this.configuration, required this.auth});

  final OnlineConfiguration configuration;
  final OnlineAuth auth;

  @override
  State<OnlineApp> createState() => _OnlineAppState();
}

class _OnlineAppState extends State<OnlineApp> {
  final practiceClient = http.Client();
  late final StreamSubscription<AuthState> subscription;
  late Session? session = widget.auth.auth.currentSession;
  bool recovering = false;
  String? authNotice;

  @override
  void initState() {
    super.initState();
    subscription = widget.auth.auth.onAuthStateChange.listen(
      (state) {
        if (!mounted) return;
        final before = session?.user.id;
        final after = state.session?.user.id;
        if (state.event != AuthChangeEvent.passwordRecovery &&
            before == after) {
          return;
        }
        setState(() {
          session = state.session;
          if (state.event == AuthChangeEvent.passwordRecovery) {
            recovering = true;
          } else if (before != after) {
            recovering = false;
          }
          authNotice = null;
        });
      },
      onError: (Object _) {
        if (mounted) {
          setState(
            () => authNotice = 'Kết nối xác thực bị gián đoạn. Hãy thử lại.',
          );
        }
      },
    );
  }

  @override
  void dispose() {
    unawaited(subscription.cancel());
    practiceClient.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userId = session?.user.id;
    return ProviderScope(
      child: MaterialApp(
        key: ValueKey('account:$userId:$recovering'),
        title: 'Hanyu AI',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.learner,
        darkTheme: AppTheme.learnerDark,
        themeAnimationDuration: Duration.zero,
        themeMode: AppAppearance.modeOf(context),
        builder: userId == null
            ? null
            : (_, child) => LessonMistakeScope(
                store: LessonMistakeStore(
                  'account:$userId',
                  api: LearnerApi(
                    origin: widget.configuration.api,
                    client: practiceClient,
                    accessToken: () => widget.auth.tokenFor(userId),
                    refreshToken: (rejected) =>
                        widget.auth.refreshFor(userId, rejected),
                  ),
                ),
                child: child!,
              ),
        home: recovering || userId == null
            ? OnlineCredentialsScreen(
                auth: widget.auth,
                recovering: recovering,
                authNotice: authNotice,
                onRecovered: () => setState(() => recovering = false),
              )
            : _ConnectedAccount(
                key: ValueKey(userId),
                configuration: widget.configuration,
                auth: widget.auth,
                userId: userId,
              ),
      ),
    );
  }
}

class _ConnectedAccount extends StatefulWidget {
  const _ConnectedAccount({
    super.key,
    required this.configuration,
    required this.auth,
    required this.userId,
  });
  final OnlineConfiguration configuration;
  final OnlineAuth auth;
  final String userId;

  @override
  State<_ConnectedAccount> createState() => _ConnectedAccountState();
}

class _ConnectedAccountState extends State<_ConnectedAccount> {
  final client = http.Client();
  late final api = LearnerApi(
    origin: widget.configuration.api,
    client: client,
    accessToken: () => widget.auth.tokenFor(widget.userId),
    refreshToken: (rejected) => widget.auth.refreshFor(widget.userId, rejected),
  );

  @override
  void dispose() {
    client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnlineAccount(
    api: api,
    signOut: widget.auth.signOut,
    userId: widget.userId,
  );
}

class OnlineAccount extends StatefulWidget {
  const OnlineAccount({
    super.key,
    required this.api,
    required this.signOut,
    this.userId,
  });
  final String? userId;
  final LearnerApi api;
  final Future<void> Function() signOut;

  @override
  State<OnlineAccount> createState() => _OnlineAccountState();
}

class _OnlineAccountState extends State<OnlineAccount> {
  late Future<Json> profile = _profile();

  Future<Json> _profile() async {
    try {
      final data = await widget.api.get('/v1/me');
      if ((widget.userId, data['sound_enabled']) case (
        final String owner,
        final bool enabled,
      )) {
        // The profile already contains the authoritative preference.
        // Persist the offline copy without delaying the learner's first screen.
        unawaited(rememberStudySound(owner, enabled));
      }
      return data;
    } on LearnerApiError catch (error) {
      if (error.code == 'PROFILE_NOT_READY') return {'needs_bootstrap': true};
      rethrow;
    }
  }

  void _reloadProfile() => setState(() {
    profile = _profile();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: profile,
    builder: (context, snapshot) {
      final data = snapshot.data;
      if (snapshot.connectionState == ConnectionState.done &&
          data != null &&
          data['needs_bootstrap'] != true &&
          data['terms_required'] != true) {
        if (kIsWeb && Uri.base.queryParameters['view'] == 'admin') {
          if (data['role'] == 'admin') {
            return OnlineAdminPage(api: widget.api, signOut: widget.signOut);
          }
          return Scaffold(
            appBar: AppBar(title: const Text('Quản trị học liệu')),
            body: _PageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Tài khoản này chưa có quyền quản trị.'),
                  const SizedBox(height: 16),
                  _SignOut(action: widget.signOut),
                ],
              ),
            ),
          );
        }
        return _Workspace(
          api: widget.api,
          profile: data,
          signOut: widget.signOut,
          userId: widget.userId,
        );
      }

      return Scaffold(
        appBar: AppBar(title: const Text('Hanyu AI')),
        body: _PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OnlineData(
                future: profile,
                retry: _reloadProfile,
                content: (data) => _Policies(
                  api: widget.api,
                  bootstrap: data['needs_bootstrap'] == true,
                  onComplete: _reloadProfile,
                ),
              ),
              if (widget.userId case final String owner)
                OnlineLink(
                  'Gói đã tải trên thiết bị',
                  OnlineOffline(api: widget.api, userId: owner),
                ),
              const SizedBox(height: 16),
              _SignOut(action: widget.signOut),
            ],
          ),
        ),
      );
    },
  );
}

class _Policies extends StatefulWidget {
  const _Policies({
    required this.api,
    required this.bootstrap,
    required this.onComplete,
  });
  final LearnerApi api;
  final bool bootstrap;
  final VoidCallback onComplete;

  @override
  State<_Policies> createState() => _PoliciesState();
}

class _PoliciesState extends State<_Policies> {
  final name = TextEditingController();
  late Future<Json> policies = widget.api.get('/v1/policies/current');
  bool consent = false;
  bool training = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _reload() => setState(() {
    consent = false;
    training = false;
    policies = widget.api.get('/v1/policies/current');
  });

  @override
  Widget build(BuildContext context) => OnlineData(
    future: policies,
    retry: _reload,
    content: (data) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.bootstrap ? 'Tạo hồ sơ học' : 'Điều khoản đã cập nhật',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 16),
        if (widget.bootstrap)
          TextField(
            controller: name,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Tên hiển thị'),
            onChanged: (_) => setState(() {}),
          ),
        for (final (title, field) in [
          ('Điều khoản sử dụng', 'terms_markdown'),
          ('Quyền riêng tư', 'privacy_markdown'),
          if (widget.bootstrap) ('Góp mẫu luyện viết', 'training_markdown'),
        ])
          ExpansionTile(
            title: Text(title),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(data[field] as String),
              ),
            ],
          ),
        CheckboxListTile(
          value: consent,
          onChanged: (value) => setState(() => consent = value ?? false),
          title: const Text('Tôi đã đọc và đồng ý điều khoản'),
        ),
        if (widget.bootstrap)
          CheckboxListTile(
            value: training,
            onChanged: (value) => setState(() => training = value ?? false),
            title: const Text('Tự nguyện góp mẫu luyện viết'),
          ),
        const SizedBox(height: 12),
        OnlineAction(
          label: widget.bootstrap ? 'Tạo hồ sơ' : 'Chấp nhận và tiếp tục',
          intent:
              'policies:${data['terms_version']}:${data['training_policy_version']}:${name.text.trim()}:$training',
          enabled:
              consent && (!widget.bootstrap || name.text.trim().isNotEmpty),
          submit: (key) async {
            try {
              if (widget.bootstrap) {
                await widget.api.write('/v1/me/bootstrap', key, {
                  'display_name': name.text.trim(),
                  'terms_version': data['terms_version'],
                  'training_policy_version': data['training_policy_version'],
                  'training_opt_in': training,
                });
              } else {
                await widget.api.write('/v1/me/consents', key, {
                  'purpose': 'terms',
                  'policy_version': data['terms_version'],
                  'granted': true,
                });
              }
            } on LearnerApiError catch (error) {
              if (error.code == 'POLICY_OUTDATED' && mounted) _reload();
              rethrow;
            }
            if (mounted) widget.onComplete();
          },
        ),
      ],
    ),
  );
}

class _Workspace extends StatefulWidget {
  const _Workspace({
    required this.api,
    required this.profile,
    required this.signOut,
    required this.userId,
  });
  final LearnerApi api;
  final Json profile;
  final String? userId;
  final Future<void> Function() signOut;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  int page = 0;
  String? shortcut;
  late Json profile = widget.profile;
  late Future<Json> reviewQueue = _fetchReviewQueue();

  Future<Json> _fetchReviewQueue() => widget.api.get('/v1/reviews/queue');

  void _refreshReviewQueue() {
    if (mounted) {
      setState(() {
        reviewQueue = _fetchReviewQueue();
      });
    }
  }

  late final pathRepository = OnlinePathRepository(
    widget.api,
    owner: widget.userId ?? (widget.profile['id'] as String?),
  );

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 1024;
    final compact = width >= 760 && !wide;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    void select(int index) {
      if (index == page && shortcut == null) return;
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        page = index;
        shortcut = null;
        if (index == 0 || index == 1) {
          reviewQueue = widget.api.get('/v1/reviews/queue', reuseTab: true);
        }
      });
    }

    final soundEnabled = profile['sound_enabled'] == true;

    OnlineVocabulary dictionary({bool showHeading = true}) => OnlineVocabulary(
      api: widget.api,
      soundEnabled: soundEnabled,
      onReviewChanged: _refreshReviewQueue,
      showHeading: showHeading,
    );

    void openDictionary() {
      openOnlinePage(context, 'Tra từ', dictionary(showHeading: false));
    }

    final content = switch (page) {
      0 => const SizedBox.shrink(),
      1 => OnlineReview(
        api: widget.api,
        soundEnabled: profile['sound_enabled'] == true,
        initialQueue: reviewQueue,
        onQueueChanged: _refreshReviewQueue,
      ),
      2 => OnlinePracticeHome(
        api: widget.api,
        level: profile['hsk_target'] as int,
        soundEnabled: profile['sound_enabled'] == true,
        userId: widget.userId,
      ),
      3 => OnlineProgress(
        api: widget.api,
        soundEnabled: soundEnabled,
        onReview: () => select(1),
        onLookup: openDictionary,
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OnlineProfile(
            api: widget.api,
            profile: profile,
            onUpdated: (data) {
              if ((widget.userId, data['sound_enabled']) case (
                final String owner,
                final bool enabled,
              )) {
                unawaited(rememberStudySound(owner, enabled));
              }
              if (mounted) setState(() => profile = data);
            },
          ),
          if (profile['role'] == 'admin')
            ListTile(
              title: const Text('Quản trị học liệu'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => OnlineAdminPage(api: widget.api),
                ),
              ),
            ),
          const SizedBox(height: 16),
          _SignOut(action: widget.signOut),
        ],
      ),
    };
    final shortcutPage = switch (shortcut) {
      '/learn/words' => dictionary(),
      '/exams' => OnlineExams(api: widget.api, soundEnabled: soundEnabled),
      '/conversations' => OnlineRoleplay(
        api: widget.api,
        level: profile['hsk_target'] as int,
        soundEnabled: profile['sound_enabled'] == true,
      ),
      _ => null,
    };
    final navigation = LearnerWebNavigation(
      selectedIndex: page,
      path: shortcut ?? learnerPaths[page],
      compact: compact,
      navigate: (path) {
        final index = learnerPaths.indexOf(path);
        if (index >= 0) {
          select(index);
          return;
        }
        if (path == shortcut) return;
        FocusManager.instance.primaryFocus?.unfocus();
        setState(() {
          page = path == '/learn/words' ? 0 : 2;
          shortcut = path;
        });
      },
    );
    final workspace = IndexedStack(
      index: page == 0 && shortcut == null ? 0 : 1,
      sizing: StackFit.expand,
      children: [
        TickerMode(
          enabled: page == 0 && shortcut == null,
          child: ExcludeFocus(
            excluding: page != 0 || shortcut != null,
            child: _PageBody(
              maxWidth: 1040,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Học hôm nay',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  StudyLevelButton(
                    level: (profile['hsk_target'] as int?) ?? 1,
                    save: (level, key) async {
                      final data = await widget.api.write('/v1/me', key, {
                        'expected_version': profile['version'],
                        'hsk_target': level,
                      }, method: 'PATCH');
                      if (mounted) setState(() => profile = data);
                    },
                  ),
                  const SizedBox(height: 8),
                  Builder(
                    builder: (context) {
                      final homeActions = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FutureBuilder<Json>(
                            future: reviewQueue,
                            builder: (context, snapshot) {
                              final queue = snapshot.data;
                              final active = queue?['active_session'];
                              final hasActive = active is Json;
                              final review = LearnReviewCard(
                                dueCount: queue?['due_count'] as int?,
                                sessionProgress: hasActive
                                    ? '${active['reviewed_count']}/${active['total']} thẻ đã ôn'
                                    : null,
                                onPressed: () => select(1),
                              );
                              final path = VocabularyPathEntry(
                                repository: pathRepository,
                                key: ValueKey(widget.userId),
                                guided: switch (widget.userId) {
                                  final account? => onlineGuidedGreeting(
                                    widget.api,
                                    account: account,
                                    soundEnabled:
                                        profile['sound_enabled'] == true,
                                    onWordSaved: _refreshReviewQueue,
                                  ),
                                  null => null,
                                },
                                targetLevel:
                                    (profile['hsk_target'] as int?) ?? 1,
                                soundEnabled: profile['sound_enabled'] == true,
                              );
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (hasActive) review else path,
                                  const SizedBox(height: 12),
                                  if (hasActive) path else review,
                                  const SizedBox(height: 12),
                                  DailyVocabularyPlan(api: widget.api),
                                ],
                              );
                            },
                          ),

                          const SizedBox(height: 16),
                          Semantics(
                            header: true,
                            child: Text(
                              'Luyện thêm',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          const SizedBox(height: 8),
                          LearnerSurface(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                OnlineLink(
                                  'Bài tập theo cấp HSK',
                                  OnlineLessonCatalog(
                                    api: widget.api,
                                    soundEnabled:
                                        profile['sound_enabled'] == true,
                                  ),
                                ),
                                const Divider(
                                  height: 1,
                                  indent: 14,
                                  endIndent: 14,
                                ),
                                OnlineLink(
                                  'Luyện viết chữ',
                                  OnlineWriting(
                                    api: widget.api,
                                    soundEnabled:
                                        profile['sound_enabled'] == true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (!wide) ...[
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: openDictionary,
                              icon: const Icon(Icons.search),
                              label: const Text('Tra từ điển'),
                            ),
                          ],
                          OnlineLibraryEntry(
                            account: widget.userId,
                            onReview: () => select(1),
                            onSaved: _refreshReviewQueue,
                            api: widget.api,
                            soundEnabled: profile['sound_enabled'] == true,
                          ),
                        ],
                      );
                      return wide
                          ? LearnerSplit(main: homeActions, aside: dictionary())
                          : homeActions;
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        _PageBody(
          key: ValueKey(shortcut ?? page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if ((wide || compact) && shortcut == null && page != 0) ...[
                Semantics(
                  header: true,
                  child: Text(
                    learnerLabels[page],
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              shortcutPage ?? content,
            ],
          ),
        ),
      ],
    );
    return Scaffold(
      appBar: wide || compact
          ? null
          : AppBar(
              title: page == 0 && shortcut == null
                  ? const Row(
                      children: [
                        BrandMark(),
                        SizedBox(width: 10),
                        Expanded(child: Text('Hanyu AI')),
                      ],
                    )
                  : Text(learnerLabels[page]),
              actions: [
                if (page == 0 && shortcut == null)
                  IconButton(
                    tooltip: 'Mở trang cá nhân',
                    onPressed: () => select(4),
                    icon: const FigmaIcon(FigmaGlyph.person),
                  ),
              ],
            ),
      body: SafeArea(
        bottom: wide || compact || keyboard,
        child: wide
            ? Row(
                children: [
                  navigation,
                  Expanded(child: workspace),
                ],
              )
            : compact
            ? Column(
                children: [
                  navigation,
                  Expanded(child: workspace),
                ],
              )
            : workspace,
      ),
      bottomNavigationBar: wide || compact || keyboard
          ? null
          : LearnerNavigationBar(
              labels: learnerLabels,
              selectedIndex: page,
              onSelected: select,
            ),
    );
  }
}

class _SignOut extends StatelessWidget {
  const _SignOut({required this.action});
  final Future<void> Function() action;

  @override
  Widget build(BuildContext context) => AsyncCommitButton(
    label: 'Đăng xuất',
    intentKey: 'sign-out',
    onCommit: (_) => action(),
    compact: true,
    describeError: onlineError,
  );
}

class _PageBody extends StatelessWidget {
  final double maxWidth;
  const _PageBody({super.key, required this.child, this.maxWidth = 660});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    ),
  );
}
