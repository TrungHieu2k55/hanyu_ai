import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:doanchuyennganh2/features/exam/hsk3/exam_screen.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';

void main() {
  for (final full in [false, true]) {
    testWidgets('mobile exam flow full=$full', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      Future<void> boot() async {
        await t.pumpWidget(
          MaterialApp(theme: AppTheme.light, home: const ExamScreen()),
        );
        await t.pumpAndSettle();
      }

      Future<void> press(String name) async {
        final target = find.text(name).last;
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await boot();
      await press('HSK 6');
      if (full) await press('Thi mô phỏng');
      await press('Bắt đầu làm bài');
      await press('A');
      await press('Câu tiếp');
      await t.pumpWidget(const SizedBox());
      await boot();
      await press('Tiếp tục làm bài');
      expect(find.text(full ? 'Câu 2 / 82' : 'Câu 2 / 20'), findsOneWidget);
      await press('Câu trước');
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      if (full) {
        for (final s in ['Nghe', 'Đọc']) {
          await press('Kết thúc phần $s');
          await press('Chuyển phần');
        }
        await t.enterText(find.byType(TextFormField), '大家好');
        await t.pump();
        expect(find.textContaining('3 chữ Hán'), findsOneWidget);
      }
      await press('Nộp bài');
      await press('Nộp bài');
      expect(find.text('Kết quả'), findsOneWidget);
      if (full) expect(find.text('Chờ chấm viết'), findsOneWidget);
      await press('Câu 1 · Nghe');
      expect(find.text('Đáp án'), findsOneWidget);
      await press('Về kết quả');
      await press('Về phòng thi');
      await t.drag(find.byType(ListView), const Offset(0, -760));
      await t.pumpAndSettle();
      expect(find.text('Lịch sử thi'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
}
