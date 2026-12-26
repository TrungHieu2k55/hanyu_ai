import 'package:flutter_test/flutter_test.dart';
import 'package:doanchuyennganh2/features/writing/domain/star_gesture.dart';

void main() {
  test('rough trace from a 312dp Android writing grid and its mirror', () {
    final points = [
      (145, 183),
      (153, 196),
      (156, 213),
      (175, 252),
      (222, 351),
      (250, 378),
      (259, 393),
      (251, 379),
      (205, 338),
      (174, 309),
      (123, 263),
      (88, 232),
      (109, 229),
      (180, 229),
      (249, 228),
      (261, 224),
      (246, 245),
      (211, 266),
      (179, 278),
      (148, 303),
      (124, 337),
      (126, 310),
      (134, 258),
      (152, 215),
      (154, 198),
      (165, 181),
    ].map((pt) => Offset((pt.$1 - 34) / 312, (pt.$2 - 99) / 313)).toList();
    expect(isStarGesture(points), isTrue);
    expect(
      isStarGesture(
        points.reversed.map((p) => Offset(1 - p.dx, p.dy)).toList(),
      ),
      isTrue,
    );
    expect(isStarGesture(points.take(16).toList()), isFalse);
  });
  test('polygons, angled and ordinary handwriting gestures are allowed', () {
    for (final line in [
      [(.5, .1), (.85, .45), (.74, .9), (.28, .9), (.11, .45), (.5, .1)],
      [
        (.4, .2),
        (.36, .4),
        (.25, .5),
        (.4, .54),
        (.32, .62),
        (.16, .72),
        (.58, .67),
      ],
      [
        (.3, .2),
        (.5, .21),
        (.8, .2),
        (.7, .59),
        (.5, .78),
        (.22, .8),
        (.3, .2),
      ],
      [(.5, .15), (.5, .21), (.49, .32), (.46, .5), (.32, .76), (.25, .81)],
    ]) {
      expect(
        isStarGesture([for (final p in line) Offset(p.$1, p.$2)]),
        isFalse,
      );
    }
  });
}
