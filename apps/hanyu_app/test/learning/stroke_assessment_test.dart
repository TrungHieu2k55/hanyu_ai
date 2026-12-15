import 'package:doanchuyennganh2/features/writing/domain/stroke_assessment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const start = Offset(.2, .4);
  const corner = Offset(.7, .4);
  const end = Offset(.7, .7);
  const guide = [start, corner, end];

  test('accepts the shape regardless of uneven touch sampling', () {
    expect(
      assessStroke([start, start, const Offset(.4, .41), corner, end], guide),
      StrokeFeedback.accepted,
    );
  });

  test('distinguishes a reversed, short, shifted, and unfinished stroke', () {
    expect(assessStroke([end, corner, start], guide), StrokeFeedback.direction);
    expect(assessStroke([start, start], guide), StrokeFeedback.tooShort);
    expect(
      assessStroke([const Offset(.05, .4), corner, end], guide),
      StrokeFeedback.start,
    );
    expect(
      assessStroke([start, corner, const Offset(.7, .5)], guide),
      StrokeFeedback.end,
    );
  });

  test('rejects an extra loop and a shortcut past the bend', () {
    expect(
      assessStroke([start, corner, const Offset(.9, .1), corner, end], guide),
      StrokeFeedback.shape,
    );
    expect(assessStroke([start, end], guide), StrokeFeedback.shape);
  });

  test('accepts a short dot stroke with minor positional variation', () {
    expect(
      assessStroke(
        [const Offset(.51, .31), const Offset(.55, .35)],
        [const Offset(.5, .3), const Offset(.54, .34)],
      ),
      StrokeFeedback.accepted,
    );
  });
}
