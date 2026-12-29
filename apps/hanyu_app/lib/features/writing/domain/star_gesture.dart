import 'dart:math' as math;
import 'dart:ui';

/// Recognize a single pen gesture that traces five crossing chords. Keep the
/// time order: a Hanzi made from several overlapping strokes is not this gesture.
///
/// Arms may bend and tips may be uneven. What marks a star is the order: five
/// sharp turns the same way, with the arms crossing each other.
bool isStarGesture(List<Offset> points) {
  if (points.length < 6) return false;
  var bounds = Rect.fromPoints(points.first, points.last);
  for (final p in points) {
    bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
  }
  final span = bounds.longestSide;
  if (span < .12 ||
      bounds.shortestSide < span * .50 ||
      (points.first - points.last).distance > span * .35) {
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
    if (largest < span * .12) return false;
    tips.add(index);
    tips.sort();
  }

  var turn = 0.0;
  for (var i = 0; i < 5; i++) {
    final a = points[tips[i]];
    final b = points[tips[i + 1]];
    final c = points[tips[(i + 2) % 5]];
    if ((b - a).distance < span * .38) return false;
    for (var j = tips[i] + 1; j < tips[i + 1]; j++) {
      if (_distance(points[j], a, b) > span * .2) return false;
    }
    final angle = (c - b).direction - (b - a).direction;
    final bend = math.atan2(math.sin(angle), math.cos(angle));
    if (bend.abs() < 1.6) return false;
    turn += bend;
  }
  // A pentagram winds twice. An ordinary polygon winds once.
  if (turn.abs() <= 3.6 * math.pi) return false;

  final corners = [for (final tip in tips.take(5)) points[tip]];
  var crossings = 0;
  for (var i = 0; i < 5; i++) {
    for (var j = i + 2; j < 5; j++) {
      if (_cross(
        corners[i],
        corners[i + 1],
        corners[j],
        corners[(j + 1) % 5],
      )) {
        crossings++;
      }
    }
  }
  return crossings >= 4;
}

bool _cross(Offset a, Offset b, Offset c, Offset d) {
  double side(Offset p, Offset q, Offset r) =>
      (q.dx - p.dx) * (r.dy - p.dy) - (q.dy - p.dy) * (r.dx - p.dx);
  return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0;
}

double _distance(Offset p, Offset a, Offset b) {
  final v = b - a;
  if (v.distanceSquared == 0) return (p - a).distance;
  final u = p - a;
  final t = ((u.dx * v.dx + u.dy * v.dy) / v.distanceSquared).clamp(0.0, 1.0);
  return (u - v * t).distance;
}
