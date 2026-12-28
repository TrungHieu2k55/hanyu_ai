part of 'online_admin.dart';

class _ReportList extends StatelessWidget {
  const _ReportList({required this.api, this.initialStatus = ''});
  final LearnerApi api;
  final String initialStatus;
  @override
  Widget build(BuildContext context) => _AdminPages(
    load: (query) => api.get('/v1/admin/reports', query: query),
    reportFilters: true,
    initialStatus: initialStatus,
    content: (data, reload, _) => AdminList(
      columns: const [('Gửi lúc', 136), ('Trạng thái', 176)],
      empty: 'Không có báo lỗi phù hợp.',
      rows: [
        for (final report in jsonRows(data))
          AdminListRow(
            icon: Icons.flag_outlined,
            title: report['message'] as String,
            subtitle: switch ((report['context'] as Json?)?['target_kind']) {
              'vocabulary' => 'Từ vựng',
              'question' => 'Câu hỏi',
              'scenario' => 'Kịch bản hội thoại',
              'roleplay_turn' => 'Lượt hội thoại',
              _ =>
                report['kind'] == 'content'
                    ? 'Nội dung học liệu'
                    : 'Hỗ trợ chung',
            },
            cells: [
              Text(adminListDate(report['created_at'])),
              AdminStatusChip(status: report['status']),
            ],
            onTap: () async {
              await openOnlinePage(
                context,
                'Xử lý báo lỗi',
                _Report(api: api, reportId: report['id'] as String),
              );
              reload();
            },
          ),
      ],
    ),
  );
}

bool _sameQuestion(Json candidate, Json original) {
  if (!mapEquals(
        candidate['illustration'] as Json?,
        original['illustration'] as Json?,
      ) ||
      (candidate['illustration_required'] == true) !=
          (original['illustration_required'] == true)) {
    return false;
  }
  const fields = [
    'position',
    'kind',
    'prompt',
    'audio_media_id',
    'correct_index',
    'explanation',
  ];
  return fields.every((field) => candidate[field] == original[field]) &&
      listEquals(candidate['options'] as List?, original['options'] as List?);
}

class _AdminQuestionPage extends StatelessWidget {
  const _AdminQuestionPage({required this.api, required this.questionId});
  final LearnerApi api;
  final String questionId;

  @override
  Widget build(
    BuildContext context,
  ) => OnlineResource(() => api.get('/v1/admin/questions/$questionId'), (
    detail,
    _,
  ) {
    final question = detail['content'] as Json;
    final testPath = '/v1/admin/tests/${detail['test_id'] as String}';
    final audio = question['audio_media_id'] as String?;
    final answers = question['options'] as List;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Câu ${question['position']}${question['kind'] == 'listening' ? ' · Nghe' : ' · Đọc'}',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Text(
          question['prompt'] as String,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (question['kind'] == 'listening' && audio != null) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AdminAudioPreview(api: api, mediaId: audio),
          ),
        ],
        const SizedBox(height: 12),
        for (final (index, answer) in answers.indexed)
          ListTile(
            leading: Text('ABCD'[index]),
            title: Text(answer as String),
            trailing: index == question['correct_index']
                ? const Icon(Icons.check_rounded, semanticLabel: 'Đáp án đúng')
                : null,
          ),
        Text(question['explanation'] as String),
        const Divider(height: 28),
        OnlineLink(
          'Mở câu tương ứng trong bản mới nhất',
          OnlineResource(() => api.get(testPath), (data, _) {
            final matches = jsonRows(
              data['content'] as Json,
              'questions',
            ).where((candidate) => _sameQuestion(candidate, question)).toList();
            if (matches.length == 1 && data['archived'] != true) {
              return _RevisionForm(
                api: api,
                path: testPath,
                kind: 'tests',
                data: data,
                focusQuestion: matches.single,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  data['archived'] == true
                      ? 'Đề đang nằm trong Đã xóa. Khôi phục đề trước khi biên tập.'
                      : 'Câu đã thay đổi hoặc không còn ở vị trí cũ. Hãy đối chiếu và chọn câu trong bản mới nhất.',
                ),
                const SizedBox(height: 12),
                Text(
                  'Câu gốc · ${question['position']}. ${question['prompt'] as String}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final (index, answer) in answers.indexed)
                  Text('${'ABCD'[index]}. ${answer as String}'),
                if (question['kind'] == 'listening' && audio != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AdminAudioPreview(api: api, mediaId: audio),
                  ),
                const Divider(height: 28),
                _RevisionForm(
                  api: api,
                  path: testPath,
                  kind: 'tests',
                  data: data,
                ),
              ],
            );
          }),
        ),
      ],
    );
  });
}

class _Report extends StatelessWidget {
  const _Report({required this.api, required this.reportId});
  final LearnerApi api;
  final String reportId;
  @override
  Widget build(BuildContext context) => OnlineResource(
    () => api.get('/v1/admin/reports/$reportId'),
    (data, reload) => _Resolution(api: api, data: data, reload: reload),
  );
}

class _Resolution extends StatefulWidget {
  const _Resolution({
    required this.api,
    required this.data,
    required this.reload,
  });
  final LearnerApi api;
  final Json data;
  final VoidCallback reload;
  @override
  State<_Resolution> createState() => _ResolutionState();
}

class _ResolutionState extends State<_Resolution> {
  final note = TextEditingController();
  String? target;
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.data;
    final reported = report['context'] as Json?;
    final questionId = reported?['target_kind'] == 'question'
        ? (reported?['target_id'] as String?)
        : null;
    final targets = switch (report['status']) {
      'new' => [('reviewing', 'Bắt đầu xem xét')],
      'reviewing' => [
        ('resolved', 'Đã xử lý'),
        ('no_change', 'Đóng, giữ nội dung'),
      ],
      _ => <(String, String)>[],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(report['message'] as String),
        Text(adminStatus(report['status'])),
        if (report['resolution_note'] case final String value) Text(value),
        if (questionId != null)
          OnlineLink(
            'Mở đúng câu hỏi được báo',
            _AdminQuestionPage(api: widget.api, questionId: questionId),
          )
        else if (report['admin_target'] case final Json target)
          OnlineLink(
            'Mở học liệu được báo',
            OnlineResource(
              () =>
                  widget.api.get('/v1/admin/${target['kind']}/${target['id']}'),
              (data, _) => _RevisionForm(
                api: widget.api,
                path: '/v1/admin/${target['kind']}/${target['id']}',
                kind: target['kind'] as String,
                data: data,
              ),
            ),
          ),
        if (targets.isNotEmpty) ...[
          TextField(
            controller: note,
            maxLength: 4000,
            decoration: const InputDecoration(
              labelText: 'Ghi chú xử lý',
              helperText: 'Người gửi phản hồi sẽ đọc được ghi chú này.',
              helperMaxLines: 2,
            ),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final (value, label) in targets)
                ChoiceChip(
                  label: Text(label),
                  selected: target == value,
                  onSelected: (_) => setState(() => target = value),
                ),
            ],
          ),
          OnlineAction(
            label: 'Lưu xử lý',
            intent: '${report['state_token']}:$target:${note.text}',
            enabled: target != null && note.text.trim().isNotEmpty,
            submit: (key) async {
              await widget.api.write('/v1/admin/reports/${report['id']}', key, {
                'expected_state_token': report['state_token'],
                'status': target,
                'resolution_note': note.text.trim(),
              }, method: 'PATCH');
              widget.reload();
            },
          ),
        ],
      ],
    );
  }
}
