import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/online/learning_illustration.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/hanzi_focus.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../extended_learning/online/online_study.dart';
import '../../vocabulary/online/online_saved_words.dart';
import '../../vocabulary/online/online_vocabulary.dart';
import '../presentation/next_review_notice.dart';
import '../presentation/review_landing_layout.dart';

class OnlineReview extends StatefulWidget {
  const OnlineReview({
    super.key,
    required this.api,
    required this.soundEnabled,
    this.initialQueue,
    this.onQueueChanged,
  });

  final LearnerApi api;
  final Future<Json>? initialQueue;
  final bool soundEnabled;
  final VoidCallback? onQueueChanged;

  @override
  State<OnlineReview> createState() => _OnlineReviewState();
}

class _OnlineReviewState extends State<OnlineReview> {
  late Future<Json> queue;
  Json? session;
  Json? revealedCard;
  int? quality;
  ({String hanzi, DateTime dueAt})? lastRating;

  @override
  void initState() {
    super.initState();
    queue = widget.initialQueue ?? widget.api.get('/v1/reviews/queue');
  }

  void _apply(Json data) {
    session = data;
    revealedCard = null;
    quality = null;
  }

  void _refreshQueue() => setState(() {
    lastRating = null;
    session = null;
    revealedCard = null;
    quality = null;
    queue = widget.api.get('/v1/reviews/queue');
  });

  Future<void> _start(String key) async {
    final data = await widget.api.write('/v1/reviews/sessions', key, {
      'limit': 20,
    });
    if (mounted) setState(() => _apply(data));
  }

  @override
  Widget build(BuildContext context) {
    final current = session;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lastRating case final rating?) ...[
          NextReviewNotice(hanzi: rating.hanzi, dueAt: rating.dueAt),
          const SizedBox(height: 12),
        ],
        if (current == null)
          OnlineData(
            future: queue,
            retry: _refreshQueue,
            content: _queueContent,
          )
        else
          _sessionContent(current),
      ],
    );
  }

  Future<void> _openDictionary() async {
    await openOnlinePage(
      context,
      'Tra từ',
      OnlineVocabulary(
        api: widget.api,
        soundEnabled: widget.soundEnabled,
        showHeading: false,
        onReviewChanged: widget.onQueueChanged,
      ),
    );
    if (mounted) _refreshQueue();
  }

  void _openSavedWords() {
    openOnlinePage(
      context,
      'Từ đã lưu',
      OnlineSavedWords(
        api: widget.api,
        onSavedChanged: (_, _) {
          if (mounted) _refreshQueue();
          widget.onQueueChanged?.call();
        },
      ),
    );
  }

  void _openMistakes() {
    openOnlinePage(
      context,
      'Sổ lỗi cá nhân',
      OnlineStudyMistakes(api: widget.api, soundEnabled: widget.soundEnabled),
    );
  }

  Widget _queueContent(Json data) {
    final due = data['due_count'] as int;
    final active = data['active_session'] as Json?;
    return ReviewLandingLayout(
      title: active != null
          ? 'Phiên ôn đang dở'
          : due > 0
          ? '$due từ đến hạn'
          : 'Chưa có từ đến hạn',
      message: active != null
          ? '${active['reviewed_count']}/${active['total']} thẻ đã ôn.'
          : due > 0
          ? 'Lật thẻ, tự đánh giá mức nhớ và cập nhật lịch ôn.'
          : 'Mở bộ từ hoặc luyện lại câu sai trong lúc chờ lịch ôn.',
      primaryAction: active != null || due > 0
          ? OnlineAction(
              label: active != null ? 'Tiếp tục ôn' : 'Bắt đầu ôn',
              intent: 'start',
              submit: _start,
            )
          : FilledButton(
              onPressed: _openDictionary,
              child: const Text('Tra từ để lưu'),
            ),
      onSaved: _openSavedWords,
      onMistakes: _openMistakes,
      onDictionary: active != null || due > 0 ? _openDictionary : null,
    );
  }

  Widget _sessionContent(Json current) {
    final sessionId = current['id'] as String;
    final base = '/v1/reviews/sessions/$sessionId';
    final pending = jsonRows(
      current,
      'cards',
    ).where((card) => card['state'] == 'pending').firstOrNull;
    Widget changeStatus(String status, String label) => OnlineAction(
      label: label,
      intent: '$sessionId:$status:${current['version']}',
      submit: (key) async {
        final updated = await widget.api.write(base, key, {
          'expected_version': current['version'],
          'status': status,
        }, method: 'PATCH');
        if (mounted) setState(() => _apply(updated));
      },
    );

    if (current['status'] == 'paused') {
      return changeStatus('active', 'Tiếp tục phiên ôn');
    }
    if (pending == null || current['status'] != 'active') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Đã ôn ${current['reviewed_count']}/${current['total']} thẻ'),
          if (current['skipped_count'] != 0)
            Text('${current['skipped_count']} thẻ đã bỏ qua'),
          TextButton(onPressed: _refreshQueue, child: const Text('Về lịch ôn')),
        ],
      );
    }
    final card = revealedCard ?? pending;
    final cardId = card['session_item_id'] as String;
    final revealed = card['revealed_at'] != null;
    final cardBase = '/v1/reviews/session-items/$cardId';
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Thẻ ${card['position']}/${current['total']}'),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: (card['position'] as int) / (current['total'] as int),
          ),
          const SizedBox(height: 16),
          LearnerSurface(
            color: revealed ? context.hanyu.soft : context.hanyu.brandPanel,
            child: Column(
              children: [
                Text(
                  revealed ? 'Mặt đáp án' : 'Mặt trước',
                  style: TextStyle(
                    color: revealed ? context.hanyu.muted : onBrandMuted,
                  ),
                ),
                const SizedBox(height: 8),
                HanziFocus(card['hanzi'] as String, dark: !revealed),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (!revealed)
            OnlineAction(
              label: 'Lật thẻ',
              intent: 'reveal:$cardId',
              submit: (key) async {
                // The server refuses any body here, even an empty object.
                final data = await widget.api.change(
                  'POST',
                  '$cardBase/reveal',
                  key,
                );
                if (mounted) setState(() => revealedCard = data);
              },
            )
          else ...[
            Text('${card['pinyin']} · ${card['vietnamese']}'),
            if (card['illustration'] case final Json image) ...[
              const SizedBox(height: 12),
              LearningIllustration(api: widget.api, image: image),
            ],
            if (card['note'] case final String note) Text(note),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final (value, label) in [
                  (0, 'Quên'),
                  (3, 'Khó'),
                  (4, 'Nhớ'),
                  (5, 'Dễ'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: quality == value,
                    onSelected: (_) => setState(() => quality = value),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            OnlineAction(
              label: 'Lưu đánh giá',
              intent: 'rate:$cardId:$quality:${card['schedule_version']}',
              enabled: quality != null,
              submit: (key) async {
                final data = await widget.api.write('$cardBase/ratings', key, {
                  'quality': quality,
                  'expected_schedule_version': card['schedule_version'],
                });
                final schedule = data['schedule'];
                final rawDate = schedule is Json ? schedule['due_at'] : null;
                final date = rawDate is String
                    ? DateTime.tryParse(rawDate)
                    : null;
                widget.onQueueChanged?.call();
                if (mounted) {
                  setState(() {
                    _apply(data['session'] as Json);
                    lastRating = date == null
                        ? null
                        : (hanzi: card['hanzi'] as String, dueAt: date);
                  });
                }
              },
            ),
          ],
          const SizedBox(height: 16),
          changeStatus('paused', 'Tạm dừng'),
          TextButton(
            onPressed: _refreshQueue,
            child: const Text('Tải lại lịch ôn'),
          ),
        ],
      ),
    );
  }
}
