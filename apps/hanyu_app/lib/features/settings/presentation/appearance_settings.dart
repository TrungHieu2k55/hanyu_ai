import 'package:flutter/material.dart';

import '../../../core/theme/app_appearance.dart';
import '../../../shared/ui_tokens.dart';

class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  bool saving = false;
  String? error;

  Future<void> select(AppearanceController controller, ThemeMode mode) async {
    if (saving || mode == controller.value) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await controller.select(mode);
    } catch (_) {
      if (mounted) error = 'Chưa lưu được giao diện. Hãy thử lại.';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppAppearance.of(context);
    final selected = controller?.value ?? ThemeMode.system;
    final colors = context.hanyu;
    final rows = [
      (
        ThemeMode.system,
        'Theo hệ thống',
        'Theo cài đặt sáng hoặc tối của thiết bị',
      ),
      (ThemeMode.light, 'Sáng', 'Nền sáng và điểm nhấn ngọc lam'),
      (ThemeMode.dark, 'Tối', 'Nền tối và điểm nhấn ngọc lam'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Chọn chế độ hiển thị trên thiết bị này.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: colors.muted),
        ),
        const SizedBox(height: 16),
        for (final (mode, label, description) in rows) ...[
          Semantics(
            selected: mode == selected,
            inMutuallyExclusiveGroup: true,
            child: ListTile(
              leading: Icon(
                mode == selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                color: mode == selected ? colors.interactive : colors.control,
              ),
              title: Text(label),
              subtitle: Text(description),
              selected: mode == selected,
              selectedColor: colors.ink,
              selectedTileColor: colors.soft,
              tileColor: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: mode == selected ? colors.interactive : colors.border,
                ),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              onTap: saving || controller == null
                  ? null
                  : () => select(controller, mode),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (error case final String message)
          Semantics(
            liveRegion: true,
            child: Text(message, style: TextStyle(color: colors.danger)),
          ),
      ],
    );
  }
}
