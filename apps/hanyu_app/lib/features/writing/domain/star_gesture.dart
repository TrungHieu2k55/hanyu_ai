import 'dart:math' as math;
import 'dart:ui';

/// Recognize a single pen gesture that traces five crossing chords. Keep the
/// time order: a Hanzi made from several overlapping strokes is not this gesture.
bool isStarGesture(List<Offset> points) {
  if (points.length < 6) return false;
  var bounds = Rect.fromPoints(points.first, points.last);
  for (final p in points) {
    bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
  }
  final span = bounds.longestSide;
  if (span < .12 ||
      bounds.shortestSide < span * .50 ||
      (points.first - points.last).distance > span * .18) {
    return false;
  }

  // Split at the four largest bends. Small variations in finger sampling
  // should not turn one nearly straight arm into many short segments.
  final tips = [0, points.length - 1];
  for (var split = 0; split < 4; split++) {
    var largest = 0.0;
    var index = 0;
    for (var j = 1; j < tips.length; j++) {
      final a = tips[j - 1], b = tips[j];
      for (var i = a + 1; i < b; i++) {
        final d = _distance(points[i], points[a], points[b]);
        if (d > largest) {
          largest = d;
          index = i;
        }
      }
    }
    if (largest < span * .14) return false;
    tips.add(index);
    tips.sort();
  }

  var turn = 0.0;
  for (var i = 0; i < 5; i++) {
    final a = points[tips[i]];
    final b = points[tips[i + 1]];
    final c = points[tips[(i + 2) % 5]];
    if ((b - a).distance < span * .48) return false;
    for (var j = tips[i] + 1; j < tips[i + 1]; j++) {
      if (_distance(points[j], a, b) > span * .085) return false;
    }
    final angle = (c - b).direction - (b - a).direction;
    turn += math.atan2(math.sin(angle), math.cos(angle));
  }
  // A pentagram winds twice. An ordinary polygon winds once.
  return turn.abs() > 3.6 * math.pi;
}

double _distance(Offset p, Offset a, Offset b) {
  final v = b - a;
  if (v.distanceSquared == 0) return (p - a).distance;
  final u = p - a;
  final t = ((u.dx * v.dx + u.dy * v.dy) / v.distanceSquared).clamp(0.0, 1.0);
  return (u - v * t).distance;
}
