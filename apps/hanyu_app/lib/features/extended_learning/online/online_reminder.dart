import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import 'online_reminder_notifications.dart';

String _dayName(int day) => day == 7 ? 'Chủ nhật' : 'Thứ ${day + 1}';

class OnlineReminder extends StatefulWidget {
  const OnlineReminder({super.key, required this.api, required this.data});
  final LearnerApi api;
  final Json data;

  @override
  State<OnlineReminder> createState() => _OnlineReminderState();
}

class _OnlineReminderState extends State<OnlineReminder> {
  late bool enabled = widget.data['enabled'] as bool;
  late TimeOfDay time = _parseTime(widget.data['local_time'] as String);
  late final days = _weekdays(widget.data);
  late Json current = widget.data;
  String? notice;

  static TimeOfDay _parseTime(String value) {
    final parts = value.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  static Set<int> _weekdays(Json data) =>
      (data['weekdays'] as List).cast<int>().toSet();

  @override
  void initState() {
    super.initState();
    if (enabled) _checkPhone();
  }

  /// The plan can be on for the account while this phone stays silent.
  Future<void> _checkPhone() async {
    if (await LearnerReminderNotifications.blocked() && mounted) {
      setState(
        () => notice =
            'Điện thoại này chưa cho phép thông báo. Bấm Lưu lịch học để bật.',
      );
    }
  }

  void _edit(VoidCallback change) => setState(() {
    change();
    notice = null;
  });

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: time);
    if (mounted && picked != null) _edit(() => time = picked);
  }

  String _next(String value) {
    final at = DateTime.parse(value).toLocal();
    final clock = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(at), alwaysUse24HourFormat: true);
    return '${_dayName(at.weekday)}, ${at.day}/${at.month} lúc $clock';
  }

  Future<void> _save(String key) async {
    // The server wants at least one day, even for a plan that is off.
    final chosen = days.isEmpty ? _weekdays(current) : days;
    final saved = await widget.api.write('/v1/study/reminder', key, {
      'enabled': enabled,
      'local_time':
          '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
      'timezone': widget.data['timezone'] ?? 'Asia/Ho_Chi_Minh',
      'weekdays': chosen.toList()..sort(),
    }, method: 'PUT');
    final message = await LearnerReminderNotifications.apply(saved);
    if (mounted) {
      setState(() {
        current = saved;
        notice = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final muted = context.hanyu.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: SwitchListTile(
            title: const Text(
              'Nhắc tôi học',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              enabled
                  ? 'Điện thoại sẽ báo khi đến giờ.'
                  : 'Đang tắt. Bật lên để chọn giờ và ngày.',
            ),
            value: enabled,
            onChanged: (value) => _edit(() => enabled = value),
          ),
        ),
        if (enabled) ...[
          const SizedBox(height: 20),
          const SectionTitle('Giờ nhắc'),
          LearnerTile(
            leading: const ToneIcon(
              Icons.schedule_rounded,
              tone: HanyuTone.indigo,
            ),
            title: MaterialLocalizations.of(context)
                .formatTimeOfDay(time, alwaysUse24HourFormat: true),
            subtitle: 'Bấm để đổi giờ',
            onTap: _pickTime,
          ),
          const SizedBox(height: 16),
          const SectionTitle('Ngày nhắc'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var day = 1; day <= 7; day++)
                FilterChip(
                  label: Text(_dayName(day)),
                  selected: days.contains(day),
                  onSelected: (value) =>
                      _edit(() => value ? days.add(day) : days.remove(day)),
                ),
            ],
          ),
          if (days.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Chọn ít nhất một ngày.',
              style: theme.bodyMedium?.copyWith(color: muted),
            ),
          ],
        ],
        const SizedBox(height: 24),
        OnlineAction(
          label: 'Lưu lịch học',
          intent: '$enabled:$time:$days',
          enabled: !enabled || days.isNotEmpty,
          submit: _save,
        ),
        if (notice case final String message) ...[
          const SizedBox(height: 12),
          Semantics(liveRegion: true, child: Text(message)),
        ],
        if (current['next_at'] case final String next) ...[
          const SizedBox(height: 12),
          Text(
            'Lần nhắc tới theo lịch đã lưu: ${_next(next)}',
            style: theme.bodyMedium?.copyWith(color: muted),
          ),
        ],
      ],
    );
  }
}
