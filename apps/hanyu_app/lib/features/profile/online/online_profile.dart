import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/local/local_models.dart';
import '../../../core/media/practice_media.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/async_commit_button.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../practice/domain/local_practice.dart';
import '../../settings/presentation/appearance_settings.dart';
import '../../vocabulary_path/presentation/learning_plan_screen.dart';

class OnlineProfile extends StatelessWidget {
  const OnlineProfile({
    super.key,
    required this.api,
    required this.profile,
    required this.onUpdated,
    this.avatarPicker,
  });
  final LearnerApi api;
  final Json profile;
  final ValueChanged<Json> onUpdated;
  final PracticeImagePicker? avatarPicker;

  @override
  Widget build(BuildContext context) {
    final name = (profile['display_name'] as String).trim();
    final theme = Theme.of(context).textTheme;
    final colors = context.hanyu;
    final mediaId = profile['avatar_media_id'] as String?;
    void editAvatar() => openOnlinePage(
      context,
      'Đổi ảnh đại diện',
      _AvatarEditor(
        api: api,
        profile: profile,
        picker: avatarPicker ?? DeviceImagePicker(),
        onSaved: (value) {
          if (!context.mounted) return;
          onUpdated(value);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Đã cập nhật ảnh đại diện.')),
          );
        },
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          color: colors.soft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _ProfileAvatar(api: api, mediaId: mediaId, diameter: 72),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'Hồ sơ của bạn' : name,
                          style: theme.headlineSmall?.copyWith(
                            color: colors.heading,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: editAvatar,
                          icon: const Icon(Icons.image_outlined, size: 18),
                          label: const Text('Đổi ảnh đại diện'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Divider(height: 20, color: colors.border),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _ProfileGoal(
                      'Mục tiêu',
                      "HSK ${profile['hsk_target']}",
                    ),
                  ),
                  Expanded(
                    child: _ProfileGoal(
                      'Mỗi ngày',
                      "${profile['daily_minutes']} phút",
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        LearnerSplit(
          main: _ProfileGroup(
            title: 'Học tập & cài đặt',
            entries: [
              (
                Icons.tune,
                'Sửa hồ sơ và âm thanh',
                'Đổi tên, mục tiêu HSK và âm thanh',
                _ProfileForm(api: api, onUpdated: onUpdated),
              ),
              (
                Icons.flag_outlined,
                'Mục tiêu từ mới',
                'Chọn số từ muốn lưu mỗi ngày',
                DailyWordTarget(api: api),
              ),
              (
                Icons.palette_outlined,
                'Giao diện',
                'Chọn chế độ sáng hoặc tối',
                const AppearanceSettings(),
              ),
            ],
          ),
          aside: _ProfileGroup(
            title: 'Quyền riêng tư & hỗ trợ',
            entries: [
              (
                Icons.shield_outlined,
                'Quyền riêng tư',
                'Quản lý dữ liệu trên tài khoản',
                _Privacy(api: api),
              ),
              (
                Icons.help_outline,
                'Trợ giúp và phản hồi',
                'Gửi góp ý và xem phản hồi trước đây',
                OnlineFeedback(api: api),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileGoal extends StatelessWidget {
  const _ProfileGoal(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.bodyMedium?.copyWith(color: context.hanyu.muted),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _AvatarEditor extends StatefulWidget {
  const _AvatarEditor({
    required this.api,
    required this.profile,
    required this.picker,
    required this.onSaved,
  });

  final LearnerApi api;
  final Json profile;
  final PracticeImagePicker picker;
  final ValueChanged<Json> onSaved;

  @override
  State<_AvatarEditor> createState() => _AvatarEditorState();
}

class _AvatarEditorState extends State<_AvatarEditor> {
  late Json profile = widget.profile;
  LocalMediaInput? chosen;
  String? notice;
  bool picking = false;
  bool saving = false;

  Future<void> chooseImage() async {
    setState(() {
      picking = true;
      notice = null;
    });
    try {
      final selected = await widget.picker.pick(camera: false);
      if (selected == null || !mounted) return;
      if (selected.bytes.length > 2 * 1024 * 1024) {
        setState(() => notice = 'Ảnh vượt 2 MB. Hãy chọn ảnh nhỏ hơn.');
        return;
      }
      setState(() => chosen = selected);
    } on LocalDataException catch (error) {
      if (mounted) setState(() => notice = error.message);
    } on PlatformException {
      if (mounted) {
        setState(() => notice = 'Chưa mở được thư viện ảnh. Hãy thử lại.');
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> saveImage(String key) async {
    final selected = chosen;
    if (selected == null) return;
    try {
      final updated = await widget.api.upload(
        '/v1/me/avatar',
        key,
        field: 'image',
        bytes: selected.bytes,
        mime: selected.mime,
        filename: selected.mime == 'image/png' ? 'avatar.png' : 'avatar.jpg',
        fields: {'expected_version': "${profile['version']}"},
      );
      if (!mounted) return;
      widget.onSaved(updated);
      Navigator.of(context).pop();
    } on LearnerApiError catch (error) {
      if (error.code != 'STALE_VERSION') rethrow;
      final latest = await widget.api.get('/v1/me');
      if (!mounted) return;
      setState(() {
        profile = latest;
        notice = 'Hồ sơ vừa thay đổi. Kiểm tra ảnh rồi bấm Lưu ảnh lần nữa.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = chosen;
    return PopScope(
      canPop: !saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LearnerSurface(
            child: Column(
              children: [
                if (preview == null)
                  _ProfileAvatar(
                    api: widget.api,
                    mediaId: profile['avatar_media_id'] as String?,
                    diameter: 88,
                  )
                else
                  ClipOval(
                    child: Image.memory(
                      preview.bytes,
                      width: 88,
                      height: 88,
                      fit: BoxFit.cover,
                      semanticLabel: 'Xem trước ảnh đại diện',
                    ),
                  ),
                const SizedBox(height: 14),
                Text(preview == null ? 'Ảnh hiện tại' : 'Ảnh đã chọn'),
                const SizedBox(height: 4),
                const Text('JPEG hoặc PNG, tối đa 2 MB.'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: picking || saving ? null : chooseImage,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(
              preview == null ? 'Chọn ảnh từ thư viện' : 'Chọn ảnh khác',
            ),
          ),
          const SizedBox(height: 8),
          AsyncCommitButton(
            label: 'Lưu ảnh',
            busyLabel: 'Đang lưu ảnh…',
            readableBusyLabel: true,
            intentKey: "avatar:${profile['version']}:${preview?.id}",
            enabled: preview != null && !picking,
            onCommit: saveImage,
            onBusyChanged: (value) => setState(() => saving = value),
            describeError: onlineError,
          ),
          if (notice case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(liveRegion: true, child: Text(message)),
            ),
        ],
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({
    required this.api,
    required this.mediaId,
    required this.diameter,
  });

  final LearnerApi api;
  final String? mediaId;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    const fallback = Icon(Icons.person_outline, size: 28);
    final id = mediaId;
    return CircleAvatar(
      radius: diameter / 2,
      backgroundColor: context.hanyu.surface,
      foregroundColor: context.hanyu.interactive,
      child: id == null
          ? fallback
          : _RemoteProfileAvatar(
              key: ValueKey(id),
              api: api,
              mediaId: id,
              diameter: diameter,
            ),
    );
  }
}

class _RemoteProfileAvatar extends StatefulWidget {
  const _RemoteProfileAvatar({
    super.key,
    required this.api,
    required this.mediaId,
    required this.diameter,
  });

  final LearnerApi api;
  final String mediaId;
  final double diameter;

  @override
  State<_RemoteProfileAvatar> createState() => _RemoteProfileAvatarState();
}

class _RemoteProfileAvatarState extends State<_RemoteProfileAvatar> {
  late final image = widget.api.get('/v1/media/${widget.mediaId}/url');

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: image,
    builder: (context, snapshot) {
      const fallback = Icon(Icons.person_outline, size: 28);
      final url = snapshot.data?['url'];
      if (url is! String) return fallback;
      return ClipOval(
        child: Image.network(
          url,
          width: widget.diameter,
          height: widget.diameter,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    },
  );
}

class _ProfileGroup extends StatelessWidget {
  const _ProfileGroup({required this.title, required this.entries});

  final String title;
  final List<(IconData, String, String, Widget)> entries;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: context.hanyu.interactive,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(height: 8),
      LearnerSurface(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (final (index, (icon, label, summary, screen))
                  in entries.indexed) ...[
                if (index > 0) Divider(height: 1, color: context.hanyu.border),
                ListTile(
                  leading: Icon(icon, color: context.hanyu.interactive),
                  title: Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(summary),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openOnlinePage(context, label, screen),
                ),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

class _ProfileForm extends StatelessWidget {
  const _ProfileForm({required this.api, required this.onUpdated});
  final LearnerApi api;
  final ValueChanged<Json> onUpdated;
  @override
  Widget build(BuildContext context) => OnlineResource(
    () => api.get('/v1/me'),
    (data, _) => _ProfileFields(api: api, data: data, onUpdated: onUpdated),
  );
}

class _ProfileFields extends StatefulWidget {
  const _ProfileFields({
    required this.api,
    required this.data,
    required this.onUpdated,
  });
  final LearnerApi api;
  final Json data;
  final ValueChanged<Json> onUpdated;
  @override
  State<_ProfileFields> createState() => _ProfileFieldsState();
}

class _ProfileFieldsState extends State<_ProfileFields> {
  late Json data = widget.data;
  late final name = TextEditingController(text: data['display_name'] as String);
  late final minutes = TextEditingController(text: '${data['daily_minutes']}');
  late int level = data['hsk_target'] as int;
  late bool sound = data['sound_enabled'] as bool;
  String? notice;
  @override
  void dispose() {
    name.dispose();
    minutes.dispose();
    super.dispose();
  }

  void update(Json value) {
    if (!mounted) return;
    widget.onUpdated(value);
    setState(() {
      data = value;
      notice = 'Đã lưu trên tài khoản.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final daily = int.tryParse(minutes.text.trim());
    final validDaily = daily != null && daily >= 5 && daily <= 120;
    final version = data['version'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: name,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Tên hiển thị'),
          onChanged: (_) => setState(() {}),
        ),
        TextField(
          controller: minutes,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Số phút học mỗi ngày',
            helperText: 'Từ 5 đến 120 phút.',
            errorText: validDaily ? null : 'Nhập số nguyên từ 5 đến 120.',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        Text('Mục tiêu HSK', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (var hsk = 1; hsk <= 6; hsk++)
              ChoiceChip(
                label: Text('HSK $hsk'),
                selected: level == hsk,
                onSelected: (_) => setState(() => level = hsk),
              ),
          ],
        ),
        SwitchListTile(
          secondary: const FigmaIcon(FigmaGlyph.speaker),
          title: const Text('Âm thanh bài học'),
          value: sound,
          onChanged: (enabled) => setState(() => sound = enabled),
        ),
        OnlineAction(
          label: 'Lưu hồ sơ',
          intent: 'profile:$version:${name.text}:$daily:$level:$sound',
          enabled: name.text.trim().isNotEmpty && validDaily,
          submit: (key) async => update(
            await widget.api.write('/v1/me', key, {
              'expected_version': version,
              'display_name': name.text.trim(),
              'hsk_target': level,
              'daily_minutes': daily,
              'sound_enabled': sound,
            }, method: 'PATCH'),
          ),
        ),
        if (notice != null) Text(notice!),
      ],
    );
  }
}

class _Privacy extends StatelessWidget {
  const _Privacy({required this.api});
  final LearnerApi api;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OnlineResource(
        () => api.get('/v1/policies/current'),
        (data, _) => Column(
          children: [
            for (final (title, key) in [
              ('Điều khoản', 'terms_markdown'),
              ('Quyền riêng tư', 'privacy_markdown'),
              ('Góp mẫu luyện viết', 'training_markdown'),
            ])
              ExpansionTile(
                title: Text(title),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(data[key] as String),
                  ),
                ],
              ),
            OnlineResource(() => api.get('/v1/me/consents'), (
              consents,
              reload,
            ) {
              final row = jsonRows(consents)
                  .where((value) => value['purpose'] == 'training_handwriting')
                  .firstOrNull;
              final granted =
                  row?['granted'] == true &&
                  row?['policy_version'] == data['training_policy_version'];
              return OnlineAction(
                label: granted
                    ? 'Ngừng góp mẫu luyện viết'
                    : 'Đồng ý góp mẫu luyện viết',
                intent: 'training:${data['training_policy_version']}:$granted',
                submit: (key) async {
                  await api.write('/v1/me/consents', key, {
                    'purpose': 'training_handwriting',
                    'policy_version': data['training_policy_version'],
                    'granted': !granted,
                  });
                  reload();
                },
              );
            }),
          ],
        ),
      ),
      OnlineLink('Yêu cầu xóa tài khoản', _Deletion(api: api)),
      OnlineLink('Tra cứu biên nhận xóa', OnlineDeletionLookup(api: api)),
    ],
  );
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
  @override
  Widget build(BuildContext context) {
    if (receipt case final Json result) {
      final token = result['receipt_token'] as String;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Đã tiếp nhận yêu cầu. Lưu biên nhận để tra cứu sau khi đăng xuất.',
          ),
          Text('Hết hạn: ${result['receipt_expires_at']}'),
          SelectableText(token),
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: token)),
            child: const Text('Sao chép biên nhận'),
          ),
          OnlineDeletionLookup(api: widget.api, initial: token),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Yêu cầu xóa áp dụng cho tài khoản và dữ liệu học cá nhân. Cần vừa xác thực bằng email hoặc Google.',
        ),
        CheckboxListTile(
          value: confirmed,
          title: const Text('Tôi xác nhận yêu cầu xóa tài khoản'),
          onChanged: (value) => setState(() => confirmed = value ?? false),
        ),
        OnlineAction(
          label: 'Gửi yêu cầu xóa',
          intent: 'delete-account',
          enabled: confirmed,
          submit: (key) async {
            final value = await widget.api.write('/v1/account-deletions', key, {
              'confirm': true,
            });
            if (mounted) setState(() => receipt = value);
          },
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
        decoration: const InputDecoration(labelText: 'Biên nhận xóa'),
        onChanged: (_) => setState(() => status = null),
      ),
      TextButton(
        onPressed: input.text.trim().isEmpty ? null : read,
        child: const Text('Xem trạng thái'),
      ),
      if (status case final Future<Json> request)
        OnlineData(
          future: request,
          retry: read,
          content: (data) => Text(switch (data['status']) {
            'completed' => 'Đã hoàn tất xóa tài khoản.',
            'processing' => 'Đang xử lý.',
            'failed' => 'Chưa hoàn tất. Dùng biên nhận để hỏi bộ phận hỗ trợ.',
            _ => 'Đã tiếp nhận yêu cầu.',
          }),
        ),
    ],
  );
}

class OnlineFeedback extends StatefulWidget {
  const OnlineFeedback({
    super.key,
    required this.api,
    this.targetKind,
    this.targetId,
  });
  final LearnerApi api;
  final String? targetKind;
  final String? targetId;
  @override
  State<OnlineFeedback> createState() => _OnlineFeedbackState();
}

class _OnlineFeedbackState extends State<OnlineFeedback> {
  final message = TextEditingController();
  late Future<Json> reports = widget.api.get('/v1/feedback');
  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  void reload() => setState(() {
    reports = widget.api.get('/v1/feedback');
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: message,
        maxLines: 4,
        maxLength: 4000,
        decoration: const InputDecoration(labelText: 'Nội dung phản hồi'),
        onChanged: (_) => setState(() {}),
      ),
      OnlineAction(
        label: 'Gửi phản hồi',
        intent: 'feedback:${message.text}',
        enabled: message.text.trim().isNotEmpty,
        submit: (key) async {
          await widget.api.write('/v1/feedback', key, {
            'kind': widget.targetId == null ? 'support' : 'content',
            if (widget.targetId != null) ...{
              'target_kind': widget.targetKind,
              'target_id': widget.targetId,
            },
            'message': message.text.trim(),
          });
          if (mounted) {
            message.clear();
            reload();
          }
        },
      ),
      const SizedBox(height: 16),
      OnlineData(
        future: reports,
        retry: reload,
        content: (data) => Column(
          children: [
            if (jsonRows(data).isEmpty) const Text('Chưa có phản hồi đã gửi.'),
            for (final row in jsonRows(data))
              ListTile(
                title: Text(row['message'] as String),
                subtitle: Text(
                  "${row['status']} · ${row['resolution_note'] ?? 'Đang chờ cập nhật'}",
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
