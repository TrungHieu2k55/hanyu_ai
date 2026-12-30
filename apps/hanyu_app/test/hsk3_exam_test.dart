import 'package:flutter_test/flutter_test.dart';
import 'package:doanchuyennganh2/features/exam/hsk3/exam.dart';

void main() {
  for (var l = 1; l <= 6; l++) {
    test('HSK $l full and quick', () {
      final a = Attempt(l, false, 0, 73);
      expect(a.items.length, [40, 60, 70, 70, 72, 82][l - 1]);
      expect(a.format.total, [35, 55, 78, 80, 105, 120][l - 1]);
      expect(a.items.map((x) => x.text).toSet().length, a.items.length);
      for (var s = 0; s < a.format.parts.length; s++) {
        expect(a.indices(s).length, a.format.count(s));
      }
      for (var i = 0; i < a.items.length; i++) {
        final q = a.items[i];
        if (q.skill == 0) expect(q.passage, isNotEmpty);
        if (q.skill < 2) {
          expect(q.options.toSet().length, q.options.length);
          expect(q.options, contains(q.key));
        }
        a.answers[i] = q.key;
        if (q.open) a.marks['$i'] = 100;
      }
      expect(a.total, a.maxScore);
      expect(a.advance(a.format.total * 60000), true);
      expect(a.end, isNotNull);
      final b = Attempt(l, true, 0, 12);
      expect(b.items.length, 20);
      expect(b.indices(0).length, 10);
      expect(b.indices(1).length, 10);
      for (int i = 0; i < 20; i++) {
        b.answers[i] = b.items[i].key;
      }
      expect(Attempt.read(b.json()).total, 100);
      expect(b.advance(900000), true);
      expect(b.end, 900000);
    });
  }
  test('time bounds after resume and early submission', () {
    final a = Attempt(3, false, 0, 1);
    expect(a.transfer(23 * 60000), true);
    a.advance(25 * 60000, early: true);
    expect(a.stage, 1);
    expect(a.index, 30);
    expect(a.left(25 * 60000), 1800);
    final restored = Attempt.read(a.json());
    restored.advance(56 * 60000);
    expect(restored.index, 60);
    expect(restored.left(56 * 60000), 19 * 60);
    restored.answers[65] = '我喜欢游泳。';
    expect(restored.total, isNull);
  });
}
