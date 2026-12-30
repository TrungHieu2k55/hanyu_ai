import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/local/local_models.dart';
import '../../../core/media/practice_media.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/async_commit_button.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../../shared/widgets/unsaved_changes_guard.dart';
import '../../practice/domain/local_practice.dart';
import '../../settings/presentation/appearance_settings.dart';
import '../../vocabulary_path/presentation/daily_word_target.dart';
import 'feedback_replies.dart';
import 'online_feedback.dart';
import 'online_privacy.dart';

class OnlineProfile extends StatelessWidget {
  const OnlineProfile({
    super.key,
    required this.api,
    required this.profile,
    required this.onUpdated,
    this.avatarPicker,
    this.replies,
  });
  final LearnerApi api;
  final Json profile;
  final ValueChanged<Json> onUpdated;
  final PracticeImagePicker? avatarPicker;
  final FeedbackReplies? replies;

  @override
  Widget build(BuildContext context) {
    final name = (profile['display_name'] as String).trim();
    final theme = Theme.of(context).textTheme;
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
        LearnerHero(
          glyph: '人',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ProfileAvatar(
                    api: api,
                    mediaId: mediaId,
                    diameter: 72,
                    allowPreview: true,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'Hồ sơ của bạn' : name,
                          style: theme.headlineSmall?.copyWith(
                            color: onBrand,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: onBrand,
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
              const SizedBox(height: 14),
              _ProfileGoal('Mục tiêu', "HSK ${profile['hsk_target']}"),
            ],
          ),
        ),
        const SizedBox(height: 20),
        LearnerSplit(
          main: _ProfileGroup(
            title: 'Học tập & cài đặt',
            entries: [
              (
                const ToneIcon(Icons.tune_rounded, tone: HanyuTone.teal),
                'Sửa hồ sơ và âm thanh',
                'Đổi tên, mục tiêu HSK và âm thanh',
                _ProfileForm(api: api, onUpdated: onUpdated),
              ),
              (
                const ToneIcon(Icons.flag_rounded, tone: HanyuTone.rose),
                'Mục tiêu từ mới',
                'Chọn số từ muốn lưu mỗi ngày',
                DailyWordTarget(api: api),
              ),
              (
                const ToneIcon(Icons.palette_rounded, tone: HanyuTone.indigo),
                'Giao diện',
                'Chọn chế độ sáng hoặc tối',
                const AppearanceSettings(),
              ),
            ],
          ),
          aside: _ProfileGroup(
            title: 'Quyền riêng tư & hỗ trợ',
            highlighted: replies?.value == true ? 'Trợ giúp và phản hồi' : null,
            entries: [
              (
                const ToneIcon(Icons.shield_rounded, tone: HanyuTone.green),
                'Quyền riêng tư',
                'Quản lý dữ liệu trên tài khoản',
                OnlinePrivacy(api: api),
              ),
              (
                const ToneIcon(Icons.help_rounded, tone: HanyuTone.amber),
                'Trợ giúp và phản hồi',
                replies?.value == true
                    ? 'Phản hồi của bạn đã có trả lời'
                    : 'Câu hỏi hay gặp, gửi góp ý và xem trả lời',
                OnlineFeedback(api: api, onSeen: replies?.markSeen),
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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.bodyMedium?.copyWith(color: onBrandMuted)),
            const SizedBox(height: 2),
            Text(
              value,
              style: theme.titleMedium?.copyWith(
                color: onBrand,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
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
                  ProfileAvatar(
                    api: widget.api,
                    mediaId: profile['avatar_media_id'] as String?,
                    diameter: 88,
                    allowPreview: true,
                  )
                else
                  _AvatarPhoto(
                    image: MemoryImage(preview.bytes),
                    diameter: 88,
                    allowPreview: true,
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

/// The account's photo, or a person icon when there is none.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.api,
    required this.mediaId,
    required this.diameter,
    this.allowPreview = false,
  });

  final LearnerApi api;
  final String? mediaId;
  final double diameter;
  final bool allowPreview;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(Icons.person_outline, size: diameter * 0.4);
    final id = mediaId;
    return CircleAvatar(
      radius: diameter / 2,
      backgroundColor: context.hanyu.surface,
      foregroundColor: context.hanyu.interactive,
      child: id == null
          ? fallback
          : _RemoteAvatar(
              key: ValueKey(id),
              api: api,
              mediaId: id,
              diameter: diameter,
              allowPreview: allowPreview,
            ),
    );
  }
}

class _RemoteAvatar extends StatefulWidget {
  const _RemoteAvatar({
    super.key,
    required this.api,
    required this.mediaId,
    required this.diameter,
    required this.allowPreview,
  });

  final LearnerApi api;
  final String mediaId;
  final double diameter;
  final bool allowPreview;

  @override
  State<_RemoteAvatar> createState() => _RemoteAvatarState();
}

class _RemoteAvatarState extends State<_RemoteAvatar> {
  late final image = widget.api.get('/v1/media/${widget.mediaId}/url');

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: image,
    builder: (context, snapshot) {
      final fallback = Icon(Icons.person_outline, size: widget.diameter * 0.4);
      final url = snapshot.data?['url'];
      if (url is! String) return fallback;
      return _AvatarPhoto(
        image: NetworkImage(url),
        diameter: widget.diameter,
        allowPreview: widget.allowPreview,
      );
    },
  );
}

class _AvatarPhoto extends StatelessWidget {
  const _AvatarPhoto({
    required this.image,
    required this.diameter,
    required this.allowPreview,
  });

  final ImageProvider image;
  final double diameter;
  final bool allowPreview;

  @override
  Widget build(BuildContext context) {
    return Image(
      image: image,
      width: diameter,
      height: diameter,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) =>
          Icon(Icons.person_outline, size: diameter * 0.4),
      frameBuilder: (context, child, frame, _) {
        final photo = ClipOval(child: child);
        if (!allowPreview || frame == null) return photo;
        return IconButton(
          tooltip: 'Xem ảnh đại diện',
          padding: EdgeInsets.zero,
          iconSize: diameter,
          icon: Stack(
            children: [
              photo,
              PositionedDirectional(
                end: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.hanyu.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.open_in_full_rounded,
                      size: 15,
                      color: context.hanyu.interactive,
                    ),
                  ),
                ),
              ),
            ],
          ),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => _AvatarViewer(image: image),
          ),
        );
      },
    );
  }
}

class _AvatarViewer extends StatefulWidget {
  const _AvatarViewer({required this.image});

  final ImageProvider image;

  @override
  State<_AvatarViewer> createState() => _AvatarViewerState();
}

class _AvatarViewerState extends State<_AvatarViewer> {
  final _transform = TransformationController();
  Offset _tap = Offset.zero;

  bool get _zoomed => _transform.value.getMaxScaleOnAxis() > 1.001;

  void _toggleZoom(Offset point) {
    const scale = 2.5;
    _transform.value = _zoomed
        ? Matrix4.identity()
        : (Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(
            point.dx * (1 - scale),
            point.dy * (1 - scale),
            0,
          ));
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final buttonStyle = IconButton.styleFrom(
      backgroundColor: Colors.black54,
      foregroundColor: Colors.white,
      minimumSize: const Size.square(48),
    );
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) => Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onDoubleTapDown: (details) => _tap = details.localPosition,
                onDoubleTap: () => _toggleZoom(_tap),
                child: InteractiveViewer(
                  transformationController: _transform,
                  maxScale: 5,
                  child: Image(
                    image: widget.image,
                    fit: BoxFit.contain,
                    semanticLabel: 'Ảnh đại diện',
                    errorBuilder: (_, _, _) => const Center(
                      child: Text(
                        'Chưa tải được ảnh đại diện.',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filled(
                  tooltip: 'Đóng ảnh',
                  onPressed: () => Navigator.pop(context),
                  style: buttonStyle,
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
              Positioned(
                bottom: 12,
                right: 12,
                child: ValueListenableBuilder<Matrix4>(
                  valueListenable: _transform,
                  builder: (context, _, _) => IconButton.filled(
                    tooltip: _zoomed ? 'Xem toàn ảnh' : 'Phóng to ảnh',
                    onPressed: () =>
                        _toggleZoom(bounds.biggest.center(Offset.zero)),
                    style: buttonStyle,
                    icon: Icon(
                      _zoomed ? Icons.zoom_out_rounded : Icons.zoom_in_rounded,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileGroup extends StatelessWidget {
  const _ProfileGroup({
    required this.title,
    required this.entries,
    this.highlighted,
  });

  final String title;

  /// Label of the entry with something new behind it.
  final String? highlighted;
  final List<(ToneIcon, String, String, Widget)> entries;

  @override
  Widget build(BuildContext context) => LearnerGroup(
    title: title,
    children: [
      for (final (icon, label, summary, screen) in entries)
        ListTile(
          leading: icon,
          minTileHeight: 68,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 4,
          ),
          title: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            summary,
            style: label == highlighted
                ? TextStyle(
                    color: context.hanyu.interactive,
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
          trailing: Badge(
            isLabelVisible: label == highlighted,
            child: const Icon(Icons.chevron_right),
          ),
          onTap: () => openOnlinePage(context, label, screen),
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
  static const _nameLimit = 80;

  late Json data = widget.data;
  late final name = TextEditingController(text: data['display_name'] as String);
  late int level = data['hsk_target'] as int;
  late bool sound = data['sound_enabled'] as bool;
  String? notice;
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  /// Only what differs from the account, so other devices' edits survive.
  Json get changes => {
    if (name.text.trim() != data['display_name'])
      'display_name': name.text.trim(),
    if (level != data['hsk_target']) 'hsk_target': level,
    if (sound != data['sound_enabled']) 'sound_enabled': sound,
  };

  void edit(VoidCallback change) => setState(() {
    change();
    notice = null;
  });

  Future<void> save(String key) async {
    final edited = changes;
    try {
      final saved = await widget.api.write('/v1/me', key, {
        'expected_version': data['version'],
        ...edited,
      }, method: 'PATCH');
      if (!mounted) return;
      widget.onUpdated(saved);
      setState(() {
        data = saved;
        notice = 'Đã lưu trên tài khoản.';
      });
    } on LearnerApiError catch (error) {
      if (error.code != 'STALE_VERSION') rethrow;
      final latest = await widget.api.get('/v1/me');
      if (!mounted) return;
      widget.onUpdated(latest);
      setState(() {
        // Keep this screen's edits and take everything else from the account.
        final mine = changes;
        data = latest;
        if (!mine.containsKey('display_name')) {
          name.text = latest['display_name'] as String;
        }
        if (!mine.containsKey('hsk_target')) {
          level = latest['hsk_target'] as int;
        }
        if (!mine.containsKey('sound_enabled')) {
          sound = latest['sound_enabled'] as bool;
        }
        notice = changes.isEmpty
            ? 'Hồ sơ đã được cập nhật từ thiết bị khác.'
            : 'Hồ sơ vừa đổi ở nơi khác. Kiểm tra rồi bấm Lưu hồ sơ lần nữa.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final hint = theme.bodyMedium?.copyWith(color: context.hanyu.muted);
    final edited = changes;
    final validName = name.text.trim().isNotEmpty;
    return UnsavedChangesGuard(
      dirty: edited.isNotEmpty,
      busy: saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Hồ sơ'),
                const SizedBox(height: 14),
                TextField(
                  controller: name,
                  maxLength: _nameLimit,
                  textInputAction: TextInputAction.done,
                  buildCounter:
                      (
                        _, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) => currentLength < _nameLimit - 10
                      ? null
                      : Text('$currentLength/$maxLength'),
                  decoration: InputDecoration(
                    labelText: 'Tên hiển thị',
                    errorText: validName ? null : 'Nhập tên hiển thị.',
                  ),
                  onChanged: (_) => edit(() {}),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Học tập'),
                const SizedBox(height: 14),
                Text('Mục tiêu HSK', style: theme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  'Dùng để chọn từ mỗi ngày, bài học và độ khó hội thoại.',
                  style: hint,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (var hsk = 1; hsk <= 6; hsk++)
                      ChoiceChip(
                        label: Text('HSK $hsk'),
                        selected: level == hsk,
                        onSelected: (_) => edit(() => level = hsk),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: context.hanyu.border),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const FigmaIcon(FigmaGlyph.speaker),
                  title: const Text('Âm thanh bài học'),
                  value: sound,
                  onChanged: (enabled) => edit(() => sound = enabled),
                ),
                if (sound)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Kiểm tra máy đã có giọng tiếng Trung chưa.',
                          style: hint,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const PronunciationButton(
                        hanzi: '你好',
                        soundEnabled: true,
                        showLabel: true,
                        label: 'Nghe thử',
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AsyncCommitButton(
            label: 'Lưu hồ sơ',
            intentKey: "profile:${data['version']}:$edited",
            enabled: edited.isNotEmpty && validName,
            onCommit: save,
            onBusyChanged: (value) => setState(() => saving = value),
            describeError: onlineError,
          ),
          if (notice case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(message, textAlign: TextAlign.center),
              ),
            ),
        ],
      ),
    );
  }
}
