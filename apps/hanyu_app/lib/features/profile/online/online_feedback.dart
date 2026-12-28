import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/async_commit_button.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/unsaved_changes_guard.dart';
import '../../review/presentation/next_review_notice.dart';

const _answers = [
  (
    'Không nghe được phát âm?',
    'Vào Cá nhân, mở Sửa hồ sơ và âm thanh, bật Âm thanh bài học rồi bấm '
        'Nghe thử. Nếu app báo thiếu giọng đọc, hãy thêm giọng tiếng Trung '
        'trong phần cài đặt giọng nói của máy.',
  ),
  (
    'Ngày ôn từ được tính thế nào?',
    'Theo cách bạn chấm: Quên thì hôm sau gặp lại, Khó thì sớm, Nhớ thì lâu '
        'hơn và Dễ là lâu nhất. Số ngày hiện ngay trên từng nút, càng nhớ '
        'nhiều lần thì càng thưa.',
  ),
  (
    'Đổi mục tiêu HSK ở đâu?',
    'Vào Cá nhân, mở Sửa hồ sơ và âm thanh, chọn cấp HSK rồi bấm Lưu hồ sơ.',
  ),
  (
    'Từ nào được tính vào mục tiêu mỗi ngày?',
    'Những từ bạn lưu vào bộ ôn trong ngày. Từ đã lưu từ hôm trước không '
        'được tính lại.',
  ),
];

/// Help and feedback, or a report about one item when [targetId] is given.
class OnlineFeedback extends StatefulWidget {
  const OnlineFeedback({
    super.key,
    required this.api,
    this.targetKind,
    this.targetId,
    this.onSeen,
  });
  final LearnerApi api;

  /// Receives the newest reports once they are on screen.
  final ValueChanged<List<Json>>? onSeen;
  final String? targetKind;
  final String? targetId;
  @override
  State<OnlineFeedback> createState() => _OnlineFeedbackState();
}

class _OnlineFeedbackState extends State<OnlineFeedback> {
  static const _serverLimit = 4000;
  static const _topics = [
    ('Báo lỗi', 'Lỗi ở màn hình nào, bạn vừa bấm gì, app hiện gì?'),
    ('Góp ý', 'Bạn muốn app thêm hoặc đổi điều gì?'),
    ('Hỏi cách dùng', 'Bạn đang muốn làm gì trong app?'),
  ];

  final message = TextEditingController();
  late Future<Json> reports = _firstPage();
  List<Json> sent = [];
  String? cursor;
  (String, String)? topic;
  bool busy = false, thanked = false;

  bool get _general => widget.targetId == null;

  /// The topic travels at the start of the message, where admins see it first.
  String get _prefix => topic == null ? '' : '[${topic!.$1}] ';

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<Json> _firstPage() async {
    final page = await widget.api.get('/v1/feedback');
    _add(page);
    if (mounted) widget.onSeen?.call(jsonRows(page));
    return page;
  }

  void _add(Json page) {
    final known = {for (final row in sent) row['id']};
    sent = [
      ...sent,
      for (final row in jsonRows(page))
        if (!known.contains(row['id'])) row,
    ];
    cursor = page['next_cursor'] as String?;
  }

  Future<void> _more(String _) async {
    final page = await widget.api.get(
      '/v1/feedback',
      query: {'cursor': cursor!},
    );
    if (mounted) setState(() => _add(page));
  }

  Future<void> _send(String key) async {
    final report = await widget.api.write('/v1/feedback', key, {
      'kind': _general ? 'support' : 'content',
      if (!_general) ...{
        'target_kind': widget.targetKind,
        'target_id': widget.targetId,
      },
      'message': '$_prefix${message.text.trim()}',
    });
    if (!mounted) return;
    setState(() {
      message.clear();
      topic = null;
      thanked = true;
      sent = [report, ...sent];
    });
  }

  @override
  Widget build(BuildContext context) => UnsavedChangesGuard(
    dirty: message.text.trim().isNotEmpty,
    busy: busy,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_general) ...[
          LearnerGroup(
            title: 'Câu hỏi hay gặp',
            children: [
              for (final (question, answer) in _answers)
                ExpansionTile(
                  shape: const Border(),
                  title: Text(
                    question,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                  childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [Text(answer)],
                ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        LearnerSurface(child: _form(context)),
        const SizedBox(height: 20),
        const SectionTitle('Phản hồi đã gửi'),
        const SizedBox(height: 10),
        OnlineData(
          future: reports,
          retry: () => setState(() {
            reports = _firstPage();
          }),
          content: (_) => _history(),
        ),
      ],
    ),
  );

  Widget _form(BuildContext context) {
    final limit = _serverLimit - _prefix.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(_general ? 'Gửi phản hồi' : 'Báo lỗi mục từ này'),
        const SizedBox(height: 12),
        if (_general) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final option in _topics)
                ChoiceChip(
                  label: Text(option.$1),
                  selected: topic == option,
                  onSelected: busy
                      ? null
                      : (on) => setState(() => topic = on ? option : null),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: message,
          enabled: !busy,
          minLines: 4,
          maxLines: 8,
          maxLength: limit,
          buildCounter:
              (
                _, {
                required currentLength,
                required isFocused,
                required maxLength,
              }) => currentLength < limit - 200
              ? null
              : Text('$currentLength/$maxLength'),
          decoration: InputDecoration(
            labelText: 'Nội dung phản hồi',
            alignLabelWithHint: true,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintMaxLines: 3,
            hintText: _general
                ? topic?.$2 ?? 'Viết điều bạn muốn nói với chúng tôi.'
                : 'Sai chữ, pinyin, nghĩa hay câu ví dụ? Sửa thế nào?',
          ),
          onChanged: (_) => setState(() => thanked = false),
        ),
        const SizedBox(height: 12),
        AsyncCommitButton(
          label: 'Gửi phản hồi',
          busyLabel: 'Đang gửi…',
          intentKey: 'feedback:$_prefix${message.text}',
          enabled:
              message.text.trim().isNotEmpty &&
              message.text.characters.length <= limit,
          onCommit: _send,
          onBusyChanged: (value) => setState(() => busy = value),
          describeError: onlineError,
        ),
        if (thanked)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                'Đã gửi, cảm ơn bạn. Câu trả lời sẽ hiện ở dưới.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.hanyu.success),
              ),
            ),
          ),
      ],
    );
  }

  Widget _history() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (sent.isEmpty)
        Text(
          'Bạn chưa gửi phản hồi nào.',
          style: TextStyle(color: context.hanyu.muted),
        ),
      for (final row in sent) ...[
        _SentFeedback(row),
        const SizedBox(height: 10),
      ],
      if (cursor != null)
        AsyncCommitButton(
          label: 'Xem phản hồi cũ hơn',
          busyLabel: 'Đang tải…',
          intentKey: 'older:$cursor',
          secondary: true,
          onCommit: _more,
          describeError: onlineError,
        ),
    ],
  );
}

class _SentFeedback extends StatelessWidget {
  const _SentFeedback(this.row);
  final Json row;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final type = Theme.of(context).textTheme;
    final muted = type.bodyMedium?.copyWith(color: colors.muted);
    final (icon, label, color) = switch (row['status']) {
      'reviewing' => (Icons.visibility_outlined, 'Đang xem', colors.warm),
      'resolved' => (Icons.check_circle_outline, 'Đã xử lý', colors.success),
      'no_change' => (Icons.task_alt, 'Đã xem, giữ nguyên', colors.muted),
      _ => (Icons.send_outlined, 'Đã gửi', colors.interactive),
    };
    final date = DateTime.tryParse(row['created_at'] as String? ?? '');
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: type.labelLarge?.copyWith(color: color),
                ),
              ),
              if (date != null) Text(reviewDate(date), style: muted),
            ],
          ),
          const SizedBox(height: 8),
          Text(row['message'] as String),
          if (row['resolution_note'] case final String reply) ...[
            const SizedBox(height: 10),
            LearnerSurface(
              color: colors.soft,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Trả lời', style: type.labelLarge),
                  const SizedBox(height: 2),
                  Text(reply),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
