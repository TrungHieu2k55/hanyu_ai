import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:uuid/uuid.dart';

import '../../../core/media/mandarin_pronunciation.dart';
import '../../../shared/online/learning_illustration.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/status_panel.dart';
import '../../extended_learning/online/online_study.dart';
import '../../practice/domain/local_practice.dart';
import '../../practice/presentation/recording_controls.dart';
import '../../vocabulary/online/online_saved_words.dart';
import '../presentation/conversation_summary.dart';
import '../presentation/voice_conversation_layout.dart';

import 'online_roleplay_samples.dart';

Future<bool> openGuidedGreetingConversation(
  BuildContext context,
  LearnerApi api,
  String sessionId, {
  required bool soundEnabled,
}) async {
  await openOnlinePage(
    context,
    'Hội thoại',
    _Conversation(api: api, id: sessionId, soundEnabled: soundEnabled),
  );
  final session = await api.get('/v1/roleplay/sessions/$sessionId');
  return (session['completed_turns'] as int? ?? 0) > 0;
}

class OnlineRoleplay extends StatelessWidget {
  const OnlineRoleplay({
    super.key,
    required this.api,
    required this.level,
    this.soundEnabled = true,
  });
  final LearnerApi api;
  final int level;
  final bool soundEnabled;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton.icon(
        icon: const Icon(Icons.history_rounded),
        label: const Text('Lịch sử hội thoại'),
        onPressed: () => openOnlinePage(
          context,
          'Lịch sử hội thoại',
          _ConversationHistory(api: api, soundEnabled: soundEnabled),
        ),
      ),
      const SizedBox(height: 16),
      OnlineResource(() => api.get('/v1/roleplay/scenarios'), (data, _) {
        final scenarios = jsonRows(data);
        if (scenarios.isEmpty) {
          return StatusPanel(
            icon: Icons.chat_bubble_outline,
            highlighted: true,
            title: 'Chưa có tình huống AI',
            message:
                'Bạn có thể nghe và tập nói với bốn tình huống mẫu bên dưới.',
            actionLabel: 'Xem bài tập HSK',
            onAction: () => openOnlinePage(
              context,
              'Bài tập HSK',
              OnlineLessonCatalog(api: api, soundEnabled: soundEnabled),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StatusPanel(
              icon: Icons.forum_outlined,
              highlighted: true,
              title: 'Luyện giao tiếp theo tình huống',
              message: 'Chọn tình huống, xem vai của bạn rồi luyện bằng giọng nói hoặc nhập chữ.',
            ),
            const SizedBox(height: 16),
            for (final scenario in scenarios)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ScenarioCard(
                  scenario: scenario,
                  api: api,
                  level: level.clamp(1, 6),
                  soundEnabled: soundEnabled,
                ),
              ),
          ],
        );
      }),
      const SizedBox(height: 20),
      OnlineRoleplaySamples(soundEnabled: soundEnabled),
    ],
  );
}

class _ScenarioCard extends StatelessWidget {
  const _ScenarioCard({
    required this.scenario,
    required this.api,
    required this.level,
    required this.soundEnabled,
  });

  final Json scenario;
  final LearnerApi api;
  final int level;
  final bool soundEnabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.hanyu;
    final opening = scenario['opening'] as Json?;
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const ConversationMark(Icons.forum_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  scenario['title'] as String,
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(scenario['goal'] as String),
          if (scenario['illustration'] case final Json image) ...[
            const SizedBox(height: 12),
            LearningIllustration(api: api, image: image),
          ],
          if (scenario['learner_role'] case final String role) ...[
            const SizedBox(height: 6),
            Text(
              'Vai của bạn: $role',
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
          ],
          if (opening?['hanzi'] case final String hanzi)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: const Text('Xem câu mở đầu'),
              children: [
                Text(hanzi, style: theme.textTheme.titleMedium),
                if (opening?['pinyin'] case final String pinyin) Text(pinyin),
                if (opening?['vietnamese'] case final String vietnamese)
                  Text(vietnamese),
                const SizedBox(height: 8),
              ],
            ),
          const SizedBox(height: 8),
          OnlineAction(
            label: 'Bắt đầu tình huống',
            intent: "scenario:${scenario['id']}:$level",
            secondary: true,
            busyLabel: 'Đang mở tình huống…',
            submit: (key) async {
              final session = await api.write('/v1/roleplay/sessions', key, {
                'scenario_id': scenario['id'],
                'hsk_level': level,
              });
              if (context.mounted) {
                await openOnlinePage(
                  context,
                  'Hội thoại',
                  _Conversation(
                    api: api,
                    id: session['id'] as String,
                    soundEnabled: soundEnabled,
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

class _ConversationHistory extends StatefulWidget {
  const _ConversationHistory({required this.api, required this.soundEnabled});
  final bool soundEnabled;
  final LearnerApi api;

  @override
  State<_ConversationHistory> createState() => _ConversationHistoryState();
}

class _ConversationHistoryState extends State<_ConversationHistory> {
  final sessions = <String, Json>{};
  String? cursor;
  bool loading = false;
  Object? error;

  @override
  void initState() {
    super.initState();
    fetchPage();
  }

  Future<void> fetchPage() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final value = await widget.api.get(
        '/v1/roleplay/sessions',
        query: {'cursor': ?cursor},
      );
      if (!mounted) return;
      setState(() {
        for (final row in jsonRows(value)) {
          sessions[row['id'] as String] = row;
        }
        cursor = value['next_cursor'] as String?;
      });
    } catch (problem) {
      if (mounted) setState(() => error = problem);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> openSession(String id) async {
    await openOnlinePage(
      context,
      'Hội thoại',
      _Conversation(api: widget.api, id: id, soundEnabled: widget.soundEnabled),
    );
    if (!mounted) return;
    try {
      final updated = await widget.api.get('/v1/roleplay/sessions/$id');
      if (!mounted) return;
      setState(() {
        sessions[id] = {
          ...sessions[id]!,
          'completed_turns': updated['completed_turns'],
          'status': updated['status'],
        };
      });
    } on LearnerApiError {
      // Keep the last loaded row if its refresh fails.
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (sessions.isEmpty && !loading && error == null)
        const StatusPanel(
          icon: Icons.history_rounded,
          title: 'Chưa có lịch sử hội thoại',
          message:
              'Khi bắt đầu một tình huống, bạn có thể quay lại phiên đó ở đây.',
        ),
      for (final MapEntry(key: id, value: row) in sessions.entries)
        Padding(
          key: ValueKey(id),
          padding: const EdgeInsets.only(bottom: 12),
          child: _ConversationHistoryCard(
            row: row,
            onOpen: () => openSession(id),
          ),
        ),
      if (loading)
        const Center(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(
              semanticsLabel: 'Đang tải lịch sử',
            ),
          ),
        )
      else if (error case final Object problem) ...[
        Semantics(liveRegion: true, child: Text(onlineError(problem))),
        TextButton(onPressed: fetchPage, child: const Text('Thử lại')),
      ] else if (cursor != null)
        OutlinedButton(onPressed: fetchPage, child: const Text('Tải thêm')),
    ],
  );
}

class _ConversationHistoryCard extends StatelessWidget {
  const _ConversationHistoryCard({required this.row, required this.onOpen});

  final Json row;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final type = Theme.of(context).textTheme;
    final active = row['status'] == 'active';
    final started = DateTime.tryParse(row['created_at'] as String? ?? '')
        ?.toUtc()
        .add(const Duration(hours: 7));
    final details = [
      if (started != null)
        '${started.day}/${started.month}/${started.year} '
            '${started.hour.toString().padLeft(2, '0')}:${started.minute.toString().padLeft(2, '0')}',
      if (row['hsk_level'] case final int level) 'HSK $level',
      "${row['completed_turns']} lượt",
    ];

    return LearnerSurface(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    Text(row['title'] as String, style: type.titleMedium),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: active ? colors.soft : colors.page,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Text(
                          active ? 'Đang luyện' : 'Đã kết thúc',
                          style: type.labelMedium?.copyWith(
                            color: active ? colors.interactive : colors.muted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  details.join(' · '),
                  style: type.bodyMedium?.copyWith(color: colors.muted),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        active ? 'Tiếp tục hội thoại' : 'Xem lại hội thoại',
                        style: type.labelLarge?.copyWith(
                          color: colors.interactive,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: colors.interactive,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Conversation extends StatefulWidget {
  const _Conversation({
    required this.api,
    required this.id,
    required this.soundEnabled,
  });
  final bool soundEnabled;
  final LearnerApi api;
  final String id;
  @override
  State<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<_Conversation>
    with WidgetsBindingObserver {
  String get path => '/v1/roleplay/sessions/${widget.id}';
  late Future<Json> session = load();
  final input = TextEditingController();
  final editorAnchor = GlobalKey();
  final replyAnchor = GlobalKey();
  String typedDraft = '';
  String? revealTurnId;

  void openEditor([String? text]) {
    setState(() {
      input.text = text ?? typedDraft;
      showText = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = editorAnchor.currentContext;
      if (canRunInView && anchor != null) {
        unawaited(Scrollable.ensureVisible(anchor));
      }
    });
  }

  void useMicrophone() {
    FocusScope.of(context).unfocus();
    setState(() {
      typedDraft = input.text;
      input.clear();
      showText = false;
    });
  }

  Json? draft;
  String? jobId;
  String? handledJob;
  LocalMediaInput? audio;
  bool recording = false;
  bool startingDraft = false;
  bool loadingResult = false;
  Json? completedJob;
  Object? resultError;
  bool reviewBeforeSending = false, showText = false;
  bool foreground = true, voiceActive = false;
  String? localTranscriptionJob, localReplyJob;
  Timer? sendTimer;
  AudioPlayer? player;
  int playbackRequest = 0;
  String? voicingTurn, voiceJob;
  final voices = <String, String>{};
  final requestKeys = <String, String>{};

  String keyFor(String intent) =>
      requestKeys.putIfAbsent(intent, () => const Uuid().v4());

  bool get canRunInView =>
      mounted && foreground && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      sendTimer?.cancel();
      sendTimer = null;
      unawaited(stopVoice());
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    sendTimer?.cancel();
    playbackRequest++;
    unawaited(MandarinPronunciation.instance.stopFor(this));
    final audioPlayer = player;
    if (audioPlayer != null) unawaited(audioPlayer.dispose());
    input.dispose();
    super.dispose();
  }

  Future<void> stopVoice() async {
    final request = ++playbackRequest;
    try {
      await MandarinPronunciation.instance.stopFor(this);
      await player?.stop();
    } catch (_) {
      // A disposed player or an interrupted audio session is already stopped.
    } finally {
      if (mounted && voiceActive && request == playbackRequest) {
        setState(() => voiceActive = false);
      }
    }
  }

  Future<void> playDeviceVoice(String text) async {
    if (!widget.soundEnabled || !canRunInView || voiceActive || recording) {
      return;
    }
    final request = ++playbackRequest;
    setState(() => voiceActive = true);
    try {
      final result = await MandarinPronunciation.instance.speak(
        text,
        owner: this,
      );
      if (!mounted || !canRunInView || request != playbackRequest) return;
      if (result != PronunciationResult.played) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result == PronunciationResult.noVoice
                  ? 'Thiết bị chưa có giọng Quan thoại. Bạn vẫn có thể đọc câu trả lời.'
                  : 'Chưa phát được giọng trên máy. Bạn có thể thử lại.',
            ),
          ),
        );
      }
    } finally {
      if (mounted && request == playbackRequest) {
        setState(() => voiceActive = false);
      }
    }
  }

  /// Asks for the spoken reply after its text is already on screen. The page
  /// itself is not reloaded, so typing and recording carry on undisturbed.
  Future<void> voiceReply(Json turn) async {
    final turnId = turn['id'] as String;
    setState(() => voicingTurn = turnId);
    String? mediaId;
    try {
      final created = await widget.api.write(
        '$path/turns/$turnId/audio-jobs',
        keyFor('voice:$turnId'),
        {'text_version': turn['text_version']},
      );
      final id = voiceJob = created['job_id'] as String;
      var job = created;
      while (const {'queued', 'processing'}.contains(job['status'])) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        if (!mounted || voiceJob != id) return;
        job = await widget.api.get('/v1/jobs/$id');
      }
      if (!mounted || voiceJob != id || job['status'] == 'canceled') return;
      if (job['status'] == 'completed') {
        final updated = await widget.api.get(path);
        mediaId =
            jsonRows(updated, 'turns')
                    .where((row) => row['id'] == turnId)
                    .firstOrNull?['audio_media_id']
                as String?;
      }
    } catch (_) {
      // The voice on this device takes over below.
    } finally {
      if (mounted && voicingTurn == turnId) {
        setState(() {
          voicingTurn = voiceJob = null;
          if (mediaId != null) voices[turnId] = mediaId;
        });
      }
    }
    if (!mounted) return;
    if (mediaId case final id?) {
      await playVoice(() => signedAudio(widget.api, id));
    } else {
      await playDeviceVoice(turn['reply_hanzi'] as String);
    }
  }

  /// The server takes one job per conversation, so the learner's next turn
  /// stops a voice that is still being made.
  Future<void> dropPendingVoice() async {
    final id = voiceJob;
    if (id == null) return;
    setState(() => voicingTurn = voiceJob = null);
    try {
      await widget.api.change(
        'POST',
        '/v1/jobs/$id/cancel',
        keyFor('cancel:$id'),
      );
    } on LearnerApiError {
      // It has just finished, or sending reports what is wrong.
    }
  }

  Future<void> playVoice(Future<String> Function() loadUrl) async {
    if (!canRunInView || voiceActive || recording) return;
    final request = ++playbackRequest;
    setState(() => voiceActive = true);
    try {
      final url = Uri.parse(await loadUrl());
      if (url.scheme != 'https') {
        throw const LearnerApiError('INVALID_MEDIA_URL', 'Audio không hợp lệ.');
      }
      if (!canRunInView || request != playbackRequest) return;
      final audioPlayer = player ??= AudioPlayer();
      await audioPlayer.setUrl(url.toString());
      if (canRunInView && request == playbackRequest) await audioPlayer.play();
    } catch (_) {
      if (mounted && canRunInView && request == playbackRequest) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chưa phát được. Bấm Nghe lại để thử.')),
        );
      }
    } finally {
      if (mounted && request == playbackRequest) {
        setState(() => voiceActive = false);
      }
    }
  }

  Future<void> transcribe(LocalMediaInput take) async {
    if (!canRunInView || startingDraft) return;
    try {
      await createDraft(() async {
        await dropPendingVoice();
        final created = await widget.api.upload(
          '$path/transcription-jobs',
          keyFor('record:${take.id}'),
          field: 'audio',
          bytes: take.bytes,
          mime: take.mime,
          filename: 'speech.wav',
        );
        if (!mounted) return;
        localTranscriptionJob = created['job_id'] as String;
        startJob(created);
      });
    } catch (error) {
      if (mounted) setState(() => resultError = error);
    }
  }

  void pauseAutoSend() {
    sendTimer?.cancel();
    setState(() {
      sendTimer = null;
      showText = true;
    });
  }

  Future<void> sendDraft() async {
    final value = draft;
    final text = input.text.trim();
    if (!canRunInView ||
        startingDraft ||
        recording ||
        value == null ||
        text.isEmpty ||
        text.length > 500) {
      return;
    }
    sendTimer?.cancel();
    setState(() {
      sendTimer = null;
      startingDraft = true;
      resultError = null;
    });
    try {
      var confirmed = value;
      if (value['status'] == 'draft') {
        confirmed = await widget.api.write(
          '$path/drafts/${value['id']}/confirm',
          keyFor("confirm:${value['id']}:${value['version']}:$text"),
          {'expected_version': value['version'], 'text': text},
        );
        if (!mounted) return;
        setState(() => readDraft(confirmed));
      }
      if (!canRunInView) return;
      await dropPendingVoice();
      final created = await widget.api.write(
        '$path/turn-jobs',
        keyFor("turn:${confirmed['id']}:${confirmed['version']}"),
        {
          'draft_id': confirmed['id'],
          'expected_draft_version': confirmed['version'],
        },
      );
      if (!mounted) return;
      localReplyJob = created['job_id'] as String;
      startJob(created);
    } catch (error) {
      if (mounted) setState(() => resultError = error);
    } finally {
      if (mounted) setState(() => startingDraft = false);
    }
  }

  Future<Json> load() async {
    final value = await widget.api.get(path);
    if ((value['active_job_id'], value['pending_draft_id']) case (
      null,
      final String draftId,
    )) {
      final pending = await widget.api.get('$path/drafts/$draftId');
      if (mounted) readDraft(pending);
    } else if (mounted && value['active_job_id'] == null && draft != null) {
      draft = null;
      input.clear();
    }
    return value;
  }

  void reload() => setState(() {
    session = load();
  });
  void readDraft(Json value) {
    draft = value;
    input.text =
        (value['confirmed_text'] ??
                value['manual_text'] ??
                value['raw_transcript'] ??
                '')
            as String;
  }

  Future<void> createDraft(Future<void> Function() create) async {
    if (startingDraft) return;
    setState(() => startingDraft = true);
    try {
      await create();
    } on LearnerApiError catch (error) {
      if (error.code != 'DRAFT_IN_PROGRESS' || !mounted) rethrow;
      resultError = error;
      reload();
    } finally {
      if (mounted) setState(() => startingDraft = false);
    }
  }

  Future<void> finishJob(Json job) async {
    final id = job['job_id'] as String;
    final fromMic = id == localTranscriptionJob;
    final fromSend = id == localReplyJob;
    setState(() {
      handledJob = id;
      jobId = null;
      completedJob = job;
      resultError = null;
      loadingResult = true;
    });
    try {
      if (job['status'] != 'completed') {
        final error = job['error'] as Json?;
        if (job['kind'] == 'transcription') {
          if (fromMic && audio != null) {
            requestKeys.remove('record:${audio!.id}');
          }
          reload();
        }
        if (job['kind'] == 'turn' && fromSend && draft != null) {
          requestKeys.remove("turn:${draft!['id']}:${draft!['version']}");
        }
        throw LearnerApiError(
          error?['code'] as String? ?? 'JOB_STOPPED',
          error?['message'] as String? ?? 'Tác vụ hội thoại đã dừng.',
        );
      }
      final target = job['target'] as Json;
      final isTranscription = job['kind'] == 'transcription';
      final results = await Future.wait([
        widget.api.get(path),
        if (isTranscription && target['draft_id'] is String)
          widget.api.get('$path/drafts/${target['draft_id']}'),
      ]);
      final updated = results.first;
      final transcribed = results.elementAtOrNull(1);
      if (!mounted) return;
      setState(() {
        if (transcribed != null) {
          readDraft(transcribed);
          audio = null;
          showText = reviewBeforeSending || input.text.trim().isEmpty;
          if (fromMic &&
              !reviewBeforeSending &&
              canRunInView &&
              input.text.trim().isNotEmpty &&
              input.text.trim().length <= 500) {
            sendTimer?.cancel();
            sendTimer = Timer(const Duration(milliseconds: 1200), () {
              if (!canRunInView) {
                if (mounted) pauseAutoSend();
                return;
              }
              unawaited(sendDraft());
            });
          }
        }
        if (job['kind'] == 'turn') {
          draft = null;
          input.clear();
          showText = false;
          if (fromSend) revealTurnId = target['turn_id'] as String?;
        }
        session = Future.value(updated);
        completedJob = null;
      });
      if (fromSend && widget.soundEnabled) {
        final turnId = target['turn_id'];
        final turn = jsonRows(
          updated,
          'turns',
        ).where((turn) => turn['id'] == turnId).firstOrNull;
        if (turn?['audio_media_id'] case final String mediaId) {
          unawaited(playVoice(() => signedAudio(widget.api, mediaId)));
        } else if (turn != null) {
          unawaited(voiceReply(turn));
        }
      }
    } catch (error) {
      if (mounted) setState(() => resultError = error);
    } finally {
      if (mounted) setState(() => loadingResult = false);
    }
  }

  void startJob(Json value) => setState(() {
    jobId = value['job_id'] as String;
    completedJob = null;
    resultError = null;
  });

  @override
  Widget build(BuildContext context) => OnlineData(
    future: session,
    retry: reload,
    content: (data) {
      final scenario = data['scenario'] as Json;
      final opening = scenario['opening'] as Json;
      final activeJob =
          jobId ??
          ({handledJob, voiceJob}.contains(data['active_job_id'])
              ? null
              : data['active_job_id'] as String?);
      final currentDraft = draft;
      final repliesConfigured = data['reply_configured'] != false;
      final transcriptionConfigured = data['transcription_configured'] != false;
      final canRecord =
          currentDraft == null ||
          (currentDraft['status'] == 'draft' &&
              (currentDraft['raw_transcript'] as String? ?? '').isEmpty &&
              (currentDraft['confirmed_text'] as String? ?? '').isEmpty);
      final pending = activeJob != null || loadingResult;
      final recorded = audio;
      final turns = [
        for (final turn in jsonRows(data, 'turns'))
          {...turn, 'audio_media_id': ?voices[turn['id']]},
      ];
      final latestId = turns.lastOrNull?['id'];
      if (revealTurnId != null && latestId == revealTurnId) {
        revealTurnId = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final anchor = replyAnchor.currentContext;
          if (canRunInView && anchor != null) {
            unawaited(Scrollable.ensureVisible(anchor, alignment: 0.05));
          }
        });
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConversationContext(
            title: scenario['title'] as String,
            role: scenario['learner_role'] as String?,
            completed: data['completed_turns'] as int? ?? 0,
            maximum: scenario['max_turns'] as int? ?? 0,
          ),
          if (scenario['illustration'] case final Json image) ...[
            const SizedBox(height: 12),
            LearningIllustration(api: widget.api, image: image),
          ],
          const SizedBox(height: 20),
          ConversationBubble(
            label: 'Lời mở đầu',
            children: [
              ConversationLines(
                hanzi: Text(
                  opening['hanzi'] as String,
                  style: conversationHanzi(context),
                ),
                pinyin: opening['pinyin'] as String,
                vietnamese: opening['vietnamese'] as String,
              ),
              TextButton.icon(
                onPressed: recording || voiceActive
                    ? null
                    : () => playVoice(
                        () async =>
                            (await widget.api.write(
                                  '/v1/tts',
                                  keyFor("opening:${scenario['revision_id']}"),
                                  {
                                    'kind': 'scenario_opening',
                                    'revision_id': scenario['revision_id'],
                                  },
                                ))['url']
                                as String,
                      ),
                icon: const Icon(Icons.volume_up_outlined),
                label: const Text('Nghe lời mở đầu'),
              ),
            ],
          ),
          for (final turn in turns) ...[
            ConversationBubble(
              learner: true,
              children: [
                Text(
                  turn['transcript'] as String,
                  style: conversationHanzi(context),
                ),
              ],
            ),
            ConversationBubble(
              key: identical(turn, turns.last)
                  ? replyAnchor
                  : ValueKey(turn['id']),
              children: [
                _ReplyText(
                  key: ValueKey(turn['id']),
                  api: widget.api,
                  turn: turn,
                  playingOrRecording: recording || voiceActive,
                  replay: (id) => playVoice(() => signedAudio(widget.api, id)),
                ),
                if (turn['content_score'] case final int score)
                  Text('Độ khớp nội dung câu mẫu: $score/100'),
                if (voicingTurn == turn['id'])
                  const ConversationStatus(
                    icon: Icons.graphic_eq_rounded,
                    message: 'Đang tạo giọng đọc…',
                  )
                else if (turn['audio_media_id'] == null && widget.soundEnabled)
                  TextButton.icon(
                    onPressed:
                        recording || voiceActive || startingDraft || pending
                        ? null
                        : () => playDeviceVoice(turn['reply_hanzi'] as String),
                    icon: const Icon(Icons.record_voice_over_outlined),
                    label: const Text('Nghe bằng giọng trên máy'),
                  ),
                if (turn['audio_media_id'] == null &&
                    voicingTurn == null &&
                    data['status'] == 'active' &&
                    !recording &&
                    !voiceActive &&
                    !startingDraft &&
                    !pending)
                  OnlineAction(
                    secondary: true,
                    label: 'Tạo giọng đọc',
                    intent: 'voice:${turn['id']}:${turn['text_version']}',
                    submit: (key) async {
                      final created = await widget.api.write(
                        '$path/turns/${turn['id']}/audio-jobs',
                        key,
                        {'text_version': turn['text_version']},
                      );
                      if (mounted) startJob(created);
                    },
                  ),
                if (data['status'] == 'active' &&
                    currentDraft == null &&
                    !pending &&
                    !recording &&
                    !startingDraft &&
                    typedDraft.isEmpty &&
                    input.text.trim().isEmpty)
                  TextButton(
                    onPressed: () => openEditor(turn['transcript'] as String),
                    child: const Text('Sửa và gửi thành lượt mới'),
                  ),
                if (turn['feedback'] case final Json feedback)
                  ExpansionTile(
                    key: PageStorageKey('feedback-${turn['id']}'),
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: const Text('Góp ý câu vừa nói'),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      Text(feedback['summary_vi'] as String),
                      for (final issue in jsonRows(feedback, 'issues'))
                        Text(
                          "${issue['original']} → ${issue['suggestion']} · ${issue['explanation_vi']}",
                        ),
                    ],
                  ),
              ],
            ),
          ],
          if (activeJob != null)
            OnlineJob(
              key: ValueKey(activeJob),
              api: widget.api,
              id: activeJob,
              interval: const Duration(seconds: 1),
              onDone: finishJob,
            ),
          if (loadingResult) const LinearProgressIndicator(),
          if (voiceActive)
            ConversationStatus(
              icon: Icons.graphic_eq_rounded,
              message: 'Đang phát âm thanh…',
              trailing: TextButton(
                onPressed: stopVoice,
                child: const Text('Dừng phát'),
              ),
            ),
          if (startingDraft)
            const ConversationStatus(
              icon: Icons.upload_outlined,
              message: 'Đang gửi…',
            ),
          if (activeJob != null)
            ConversationStatus(
              icon: activeJob == localTranscriptionJob
                  ? Icons.short_text_rounded
                  : Icons.more_horiz_rounded,
              message: activeJob == localTranscriptionJob
                  ? 'Đang chép lời…'
                  : 'AI đang xử lý…',
            ),
          if (resultError != null) ...[
            Text(onlineError(resultError!)),
            if (completedJob?['status'] == 'completed')
              TextButton(
                onPressed: () => finishJob(completedJob!),
                child: const Text('Tải lại kết quả'),
              ),
          ],
          if (data['status'] == 'active' && !pending) ...[
            if ((scenario['practice_prompts']
                    as Json?)?['${(data['completed_turns'] as int) + 1}']
                case final String prompt) ...[
              Text(
                'Luyện câu mẫu: $prompt',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Text('Điểm dựa trên độ khớp bản chữ đã xác nhận.'),
            ],
            const SizedBox(height: 4),
            ConversationComposer(
              children: [
                if (!repliesConfigured)
                  const StatusPanel(
                    icon: Icons.chat_bubble_outline,
                    title: 'Hội thoại AI chưa sẵn sàng',
                    message:
                        'Bạn có thể xem lại các lượt đã lưu và thử lại sau.',
                  )
                else if (!transcriptionConfigured)
                  const StatusPanel(
                    icon: Icons.mic_off_outlined,
                    title: 'Mic hội thoại chưa sẵn sàng',
                    message: 'Bạn vẫn có thể nhập chữ để AI trả lời.',
                  )
                else if (canRecord && !showText)
                  RecordingControls(
                    voiceTurn: true,
                    enabled: !startingDraft && !voiceActive,
                    onRecording: (value) => setState(() {
                      recording = value;
                      if (value) {
                        audio = null;
                        resultError = null;
                      }
                    }),
                    onRecorded: (value) {
                      setState(() => audio = value);
                      unawaited(transcribe(value));
                    },
                  ),
                if (repliesConfigured &&
                    transcriptionConfigured &&
                    recorded != null &&
                    !recording &&
                    resultError != null)
                  OutlinedButton(
                    onPressed: startingDraft
                        ? null
                        : () => transcribe(recorded),
                    child: const Text('Thử chép lời lại'),
                  ),
                if (repliesConfigured && transcriptionConfigured && !showText)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Xem bản chép trước khi gửi'),
                    value: reviewBeforeSending,
                    onChanged: recording || startingDraft
                        ? null
                        : (value) {
                            setState(() => reviewBeforeSending = value);
                            if (value && sendTimer != null) pauseAutoSend();
                          },
                  ),
                if (repliesConfigured && currentDraft == null && !showText)
                  TextButton.icon(
                    onPressed: recording || startingDraft
                        ? null
                        : () => openEditor(),
                    icon: const Icon(Icons.keyboard_outlined),
                    label: Text(
                      typedDraft.isEmpty
                          ? 'Nhập chữ'
                          : 'Tiếp tục câu đang viết',
                    ),
                  ),
                if (repliesConfigured &&
                    transcriptionConfigured &&
                    currentDraft == null &&
                    showText)
                  TextButton.icon(
                    onPressed: startingDraft ? null : useMicrophone,
                    icon: const Icon(Icons.mic_none),
                    label: const Text('Chuyển sang nói'),
                  ),
                if (sendTimer != null) ...[
                  Semantics(liveRegion: true, child: Text(input.text)),
                  TextButton(
                    onPressed: pauseAutoSend,
                    child: const Text('Sửa trước khi gửi'),
                  ),
                ] else if (showText || currentDraft != null)
                  TextField(
                    key: editorAnchor,
                    controller: input,
                    autofocus: currentDraft == null,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 500,
                    decoration: InputDecoration(
                      labelText: currentDraft == null
                          ? 'Nhập câu trả lời'
                          : 'Kiểm tra và sửa bản chữ',
                    ),
                    readOnly:
                        !repliesConfigured ||
                        startingDraft ||
                        currentDraft?['status'] == 'confirmed',
                    onChanged: (_) => setState(() {}),
                  ),
                if (repliesConfigured && currentDraft == null && showText)
                  OnlineAction(
                    label: 'Gửi câu trả lời',
                    intent: 'draft:${input.text}',
                    enabled:
                        input.text.trim().isNotEmpty &&
                        !recording &&
                        !startingDraft,
                    submit: (key) async {
                      var created = false;
                      await createDraft(() async {
                        final value = await widget.api.write(
                          '$path/drafts',
                          key,
                          {'text': input.text.trim()},
                        );
                        if (!mounted) return;
                        setState(() {
                          typedDraft = '';
                          readDraft(value);
                        });
                        created = true;
                      });
                      if (created) await sendDraft();
                    },
                  )
                else if (repliesConfigured &&
                    currentDraft != null &&
                    sendTimer == null)
                  FilledButton(
                    onPressed:
                        input.text.trim().isEmpty || recording || startingDraft
                        ? null
                        : sendDraft,
                    child: const Text('Gửi để AI trả lời'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            OnlineAction(
              secondary: true,
              label: 'Kết thúc phiên',
              intent: 'end:${data['version']}',
              enabled: !recording && !startingDraft,
              submit: (key) async {
                if (!await confirmOnline(
                  context,
                  'Kết thúc hội thoại?',
                  'Các lượt đã lưu vẫn xem lại được trong lịch sử.',
                )) {
                  return;
                }
                final value = await widget.api.write('$path/end', key, {
                  'expected_version': data['version'],
                  'confirm': true,
                });
                if (mounted) {
                  setState(() {
                    session = Future.value(value);
                  });
                }
              },
            ),
          ],
          if (data['status'] != 'active' && !pending) ...[
            const SizedBox(height: 12),
            ConversationSummary(
              turns: turns,
              soundEnabled: widget.soundEnabled,
            ),
          ],
        ],
      );
    },
  );
}

class _ReplyText extends StatefulWidget {
  const _ReplyText({
    super.key,
    required this.api,
    required this.turn,
    required this.playingOrRecording,
    required this.replay,
  });
  final bool playingOrRecording;
  final ValueChanged<String> replay;
  final LearnerApi api;
  final Json turn;

  @override
  State<_ReplyText> createState() => _ReplyTextState();
}

class _ReplyTextState extends State<_ReplyText> {
  String? selectedWord;

  void save(BuildContext context, [String? selection]) {
    openOnlinePage(
      context,
      'Lưu từ trong câu trả lời',
      OnlinePersonalWord(
        api: widget.api,
        sourceTurnId: widget.turn['id'] as String,
        initialHanzi: selection,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final turn = widget.turn;
    final text = turn['reply_hanzi'] as String;
    String? wordFor(TextSelection selection) {
      if (!selection.isValid || selection.isCollapsed) return null;
      final word = selection.textInside(text).trim();
      return word.isNotEmpty && word.characters.length <= 100 ? word : null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConversationLines(
          pinyin: turn['reply_pinyin'] as String,
          vietnamese: turn['reply_vietnamese'] as String,
          hanzi: SelectableText(
            text,
            style: conversationHanzi(context),
            onSelectionChanged: (selection, _) {
              final word = wordFor(selection);
              if (word != selectedWord) setState(() => selectedWord = word);
            },
            contextMenuBuilder: (_, editable) {
              final word = wordFor(editable.textEditingValue.selection);
              return AdaptiveTextSelectionToolbar.buttonItems(
                anchors: editable.contextMenuAnchors,
                buttonItems: [
                  ...editable.contextMenuButtonItems,
                  if (word != null)
                    ContextMenuButtonItem(
                      label: 'Lưu vào bộ ôn',
                      onPressed: () {
                        ContextMenuController.removeAny();
                        save(context, word);
                      },
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            if (turn['audio_media_id'] case final String id)
              TextButton.icon(
                onPressed: widget.playingOrRecording
                    ? null
                    : () => widget.replay(id),
                icon: const Icon(Icons.volume_up_outlined, size: 20),
                label: const Text('Nghe lại'),
              ),
            TextButton.icon(
              onPressed: () => save(context, selectedWord),
              icon: const Icon(Icons.bookmark_add_outlined, size: 20),
              label: const Text('Lưu từ'),
            ),
          ],
        ),
      ],
    );
  }
}
