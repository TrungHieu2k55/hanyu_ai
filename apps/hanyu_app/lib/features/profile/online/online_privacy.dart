import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';

const _rowTitle = TextStyle(fontWeight: FontWeight.w600);

/// Policies, the handwriting sample choice and account deletion.
class OnlinePrivacy extends StatelessWidget {
  const OnlinePrivacy({super.key, required this.api});
  final LearnerApi api;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OnlineResource(
          () => api.get('/v1/policies/current'),
          statusPadding: const EdgeInsets.symmetric(vertical: 24),
          (policies, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LearnerGroup(
                title: 'Chính sách',
                children: [
                  _PolicyTile(
                    icon: Icons.description_rounded,
                    tone: HanyuTone.indigo,
                    title: 'Điều khoản sử dụng',
                    text: policies['terms_markdown'] as String,
                  ),
                  _PolicyTile(
                    icon: Icons.shield_rounded,
                    tone: HanyuTone.green,
                    title: 'Quyền riêng tư',
                    text: policies['privacy_markdown'] as String,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              LearnerGroup(
                title: 'Dữ liệu bạn chia sẻ',
                children: [
                  OnlineResource(
                    () => api.get('/v1/me/consents'),
                    statusPadding: const EdgeInsets.all(16),
                    (consents, _) => _TrainingSwitch(
                      api: api,
                      version: policies['training_policy_version'] as String,
                      consents: jsonRows(consents),
                    ),
                  ),
                  _PolicyTile(
                    icon: Icons.info_rounded,
                    tone: HanyuTone.amber,
                    title: 'Tìm hiểu việc góp mẫu',
                    text: policies['training_markdown'] as String,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        LearnerGroup(
          title: 'Xóa tài khoản',
          children: [
            ListTile(
              leading: const ToneIcon(Icons.receipt_long_rounded),
              title: const Text('Tra cứu biên nhận xóa', style: _rowTitle),
              subtitle: const Text('Xem yêu cầu xóa đã xử lý đến đâu'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openOnlinePage(
                context,
                'Tra cứu biên nhận xóa',
                OnlineDeletionLookup(api: api),
              ),
            ),
            ListTile(
              leading: const ToneIcon(
                Icons.delete_rounded,
                tone: HanyuTone.rose,
              ),
              title: Text(
                'Yêu cầu xóa tài khoản',
                style: _rowTitle.copyWith(color: colors.danger),
              ),
              subtitle: const Text('Xóa tài khoản và dữ liệu học cá nhân'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openOnlinePage(
                context,
                'Yêu cầu xóa tài khoản',
                _Deletion(api: api),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PolicyTile extends StatelessWidget {
  const _PolicyTile({
    required this.icon,
    required this.title,
    required this.text,
    this.tone = HanyuTone.teal,
  });
  final HanyuTone tone;
  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final body = Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5);
    final lines = text.trim().split('\n');
    return ExpansionTile(
      leading: ToneIcon(icon, tone: tone),
      iconColor: colors.interactive,
      collapsedIconColor: colors.interactive,
      title: Text(title, style: _rowTitle),
      // The group already draws the lines between rows.
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText.rich(
          TextSpan(
            style: body,
            children: [
              for (final (index, line) in lines.indexed)
                TextSpan(
                  text:
                      line.replaceFirst(RegExp(r'^#+\s+'), '') +
                      (index < lines.length - 1 ? '\n' : ''),
                  style: line.startsWith('#')
                      ? const TextStyle(fontWeight: FontWeight.w700)
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TrainingSwitch extends StatefulWidget {
  const _TrainingSwitch({
    required this.api,
    required this.version,
    required this.consents,
  });
  final LearnerApi api;
  final String version;
  final List<Json> consents;

  @override
  State<_TrainingSwitch> createState() => _TrainingSwitchState();
}

class _TrainingSwitchState extends State<_TrainingSwitch> {
  // Consent to an older policy does not count for the current one.
  late bool granted = widget.consents.any(
    (row) =>
        row['purpose'] == 'training_handwriting' &&
        row['granted'] == true &&
        row['policy_version'] == widget.version,
  );
  bool saving = false;
  String? error;

  /// Kept after a failure so that trying again cannot save the choice twice.
  String? operationId;

  Future<void> save(bool value) async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.write(
        '/v1/me/consents',
        operationId ??= const Uuid().v4(),
        {
          'purpose': 'training_handwriting',
          'policy_version': widget.version,
          'granted': value,
        },
      );
      operationId = null;
      if (mounted) setState(() => granted = value);
    } catch (problem) {
      if (mounted) setState(() => error = onlineError(problem));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          secondary: const ToneIcon(Icons.draw_rounded),
          title: const Text('Góp mẫu luyện viết', style: _rowTitle),
          subtitle: Text(
            saving
                ? 'Đang lưu…'
                : granted
                ? 'Đang bật. Bạn có thể tắt bất cứ lúc nào.'
                : 'Đang tắt. Bạn vẫn dùng app bình thường.',
          ),
          value: granted,
          onChanged: saving ? null : save,
        ),
        if (error case final message?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Semantics(
              liveRegion: true,
              child: Text(message, style: TextStyle(color: colors.danger)),
            ),
          ),
      ],
    );
  }
}

class _Deletion extends StatefulWidget {
  const _Deletion({required this.api});
  final LearnerApi api;
  @override
  State<_Deletion> createState() => _DeletionState();
}

class _DeletionState extends State<_Deletion> {
  bool confirmed = false;
  Json? receipt;

  String day(String value) {
    final date = DateTime.parse(value).toLocal();
    String two(int number) => '$number'.padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year}';
  }

  Widget done(BuildContext context, Json result) {
    final token = result['receipt_token'] as String;
    final colors = context.hanyu;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          color: colors.successSurface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Đã tiếp nhận yêu cầu',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: colors.success,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text('Lưu biên nhận để tra cứu sau khi đăng xuất.'),
              const SizedBox(height: 12),
              SelectableText(token, style: _rowTitle),
              const SizedBox(height: 4),
              Text(
                "Hết hạn: ${day(result['receipt_expires_at'] as String)}",
                style: TextStyle(color: colors.muted),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: token));
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Đã sao chép biên nhận.')),
                  );
                },
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: const Text('Sao chép biên nhận'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        OnlineDeletionLookup(api: widget.api, initial: token),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (receipt case final Json result) return done(context, result);
    final theme = Theme.of(context);
    final colors = context.hanyu;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          color: colors.dangerSurface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Trước khi gửi yêu cầu',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Yêu cầu này áp dụng cho tài khoản và dữ liệu học cá nhân của bạn.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Để xác nhận là bạn, hãy đăng xuất, đăng nhập lại rồi gửi yêu cầu trong vòng 5 phút.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: confirmed,
          title: const Text('Tôi xác nhận yêu cầu xóa tài khoản'),
          onChanged: (value) => setState(() => confirmed = value ?? false),
        ),
        const SizedBox(height: 12),
        Theme(
          data: theme.copyWith(
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: colors.danger,
                foregroundColor: colors.dangerSurface,
              ).merge(theme.filledButtonTheme.style),
            ),
          ),
          child: OnlineAction(
            label: 'Gửi yêu cầu xóa',
            busyLabel: 'Đang gửi…',
            intent: 'delete-account',
            enabled: confirmed,
            submit: (key) async {
              final value = await widget.api.write(
                '/v1/account-deletions',
                key,
                {'confirm': true},
              );
              if (mounted) setState(() => receipt = value);
            },
          ),
        ),
      ],
    );
  }
}

class OnlineDeletionLookup extends StatefulWidget {
  const OnlineDeletionLookup({super.key, required this.api, this.initial});
  final LearnerApi api;
  final String? initial;
  @override
  State<OnlineDeletionLookup> createState() => _OnlineDeletionLookupState();
}

class _OnlineDeletionLookupState extends State<OnlineDeletionLookup> {
  late final input = TextEditingController(text: widget.initial);
  Future<Json>? status;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void read() => setState(() {
    status = widget.api.deletionStatus(input.text.trim());
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: input,
        obscureText: true,
        decoration: const InputDecoration(
          labelText: 'Biên nhận xóa',
          helperText: 'Dán mã bạn nhận được khi gửi yêu cầu xóa.',
          helperMaxLines: 2,
        ),
        onChanged: (_) => setState(() => status = null),
      ),
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: input.text.trim().isEmpty ? null : read,
        child: const Text('Xem trạng thái'),
      ),
      if (status case final Future<Json> request) ...[
        const SizedBox(height: 16),
        LearnerSurface(
          child: OnlineData(
            future: request,
            retry: read,
            content: (data) => Text(switch (data['status']) {
              'completed' => 'Đã hoàn tất xóa tài khoản.',
              'processing' => 'Đang xử lý.',
              'failed' =>
                'Chưa hoàn tất. Dùng biên nhận để hỏi bộ phận hỗ trợ.',
              _ => 'Đã tiếp nhận yêu cầu.',
            }),
          ),
        ),
      ],
    ],
  );
}
