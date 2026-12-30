import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/admin_sheet.dart';
import 'package:doanchuyennganh2/features/admin/online/hsk_manager.dart';
import 'package:doanchuyennganh2/features/admin/online/hsk_sheet.dart';
import 'package:doanchuyennganh2/features/exam/hsk3/exam.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (int l = 1; l <= 6; l++) {
    for (final quick in [true, false]) {
      test('XLSX HSK $l quick=$quick and saved attempt', () {
        final bank = makePaper(l, quick, 100).map((q) => q.toJson()).toList();
        final empty = hskTemplate(l, quick);
        final filled = hskTemplate(l, quick, filled: bank);
        expect(
          () => readHskSheet(empty, 'test.xlsx', l, quick),
          throwsA(isA<AdminSheetException>()),
        );
        final parsed = readHskSheet(filled, 'paper.xlsx', l, quick);
        expect(parsed, bank);
        expect(
          () => readHskSheet(filled, 'paper.xlsx', l, !quick),
          throwsA(isA<AdminSheetException>()),
        );
        expect(
          () => readHskSheet(filled, 'paper.xlsx', l == 1 ? 2 : 1, quick),
          throwsA(isA<AdminSheetException>()),
        );
        final a = Attempt(
          l,
          quick,
          0,
          0,
          ticket: 'id',
          submitKey: 'save',
          paperTitle: 'Test',
          snapshot: parsed
              .map((q) => Item.fromJson({...q, 'key': ''}))
              .toList(),
        );
        a.answers[0] = bank[0]['key'];
        a.advance(a.format.total * 60000);
        final b = Attempt.read(jsonDecode(jsonEncode(a.json())));
        expect(b.pending, true);
        expect(b.total, isNull);
        b.applyKeys(bank.map((q) => q['key'] as String).toList());
        expect(b.pending, false);
        expect(b.credit(0), 1);
        expect(Attempt.read(jsonDecode(jsonEncode(b.json()))).credit(0), 1);
        const out = String.fromEnvironment('HSK_TEMPLATE_DIR');
        if (out.isNotEmpty) {
          final name = 'HSK-$l-${quick ? "nhanh" : "mo-phong"}';
          File('$out/$name-mau.xlsx').writeAsBytesSync(empty);
          File('$out/$name-vi-du.xlsx').writeAsBytesSync(filled);
        }
      });
    }
  }
  test('reject duplicate choices and missing transcript', () {
    final items = makePaper(1, true, 10).map((e) => e.toJson()).toList();
    items.first['passage'] = '';
    items.first['options'] = ['x', 'x'];
    items.first['key'] = 'x';
    expect(
      () =>
          readHskSheet(hskTemplate(1, true, filled: items), 'a.xlsx', 1, true),
      throwsA(isA<AdminSheetException>()),
    );
  });
  test('CSV from HSK 2 template', () {
    final items = makePaper(2, true, 44).map((e) => e.toJson()).toList();
    final rows = readAdminSheet(
      hskTemplate(2, true, filled: items),
      'a.xlsx',
      maxRows: 25,
    );
    final data = rows
        .map(
          (r) => r.cells.map((c) => '"${c.replaceAll('"', '""')}"').join(','),
        )
        .join('\r\n');
    expect(
      readHskSheet(Uint8List.fromList(utf8.encode(data)), 'a.csv', 2, true),
      items,
    );
  });
  for (final width in [360.0, 1366.0]) {
    testWidgets('HSK admin $width', (t) async {
      final api = LearnerApi(
        origin: Uri.parse('https://example.test'),
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
        client: MockClient(
          (r) async => http.Response(
            jsonEncode({
              'papers': [
                {
                  'title': 'Demo',
                  'id': '1',
                  'revision': 1,
                  'status': 'draft',
                  'level': 6,
                  'quick': false,
                },
              ],
            }),
            200,
          ),
        ),
      );
      await t.binding.setSurfaceSize(Size(width, 880));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: HskManager(api: api)),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('HSK 6'));
      await t.pumpAndSettle();
      await t.tap(find.text('Thi mô phỏng'));
      await t.pumpAndSettle();
      expect(find.text('82 câu · 120 phút'), findsOneWidget);
      expect(find.text('Công bố'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
