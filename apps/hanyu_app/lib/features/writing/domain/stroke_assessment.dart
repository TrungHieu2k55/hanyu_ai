import 'dart:ui';

enum StrokeFeedback { accepted, tooShort, start, end, direction, shape }

/// Compares points at equal distances along the two paths, in drawing order.
StrokeFeedback assessStroke(List<Offset> ink, List<Offset> guide) {
  final drawn = _sample(ink);
  final expected = _sample(guide);
  if (drawn.$2.length < 2 || expected.$2.length < 2) {
    return StrokeFeedback.tooShort;
  }

  final tolerance = (expected.$1 * .30).clamp(.065, .12);
  final fromStart = (drawn.$2.first - expected.$2.first).distance;
  final fromEnd = (drawn.$2.last - expected.$2.last).distance;
  if (drawn.$1 < expected.$1 * .55) return StrokeFeedback.tooShort;
  if (fromStart > tolerance &&
      (drawn.$2.first - expected.$2.last).distance <= tolerance &&
      (drawn.$2.last - expected.$2.first).distance <= tolerance) {
    return StrokeFeedback.direction;
  }
  if (fromStart > tolerance) return StrokeFeedback.start;
  if (fromEnd > tolerance) return StrokeFeedback.end;

  if (drawn.$1 > expected.$1 * 1.65) return StrokeFeedback.shape;
  var totalError = 0.0;
  for (var i = 0; i < _sampleCount; i++) {
    final error = (drawn.$2[i] - expected.$2[i]).distance;
    if (error > tolerance * 1.4) return StrokeFeedback.shape;
    totalError += error;
  }
  return totalError / _sampleCount <= tolerance * .7
      ? StrokeFeedback.accepted
      : StrokeFeedback.shape;
}

const _sampleCount = 24;

/// Returns path length and evenly spaced points. Repeated events add no length.
(double, List<Offset>) _sample(List<Offset> points) {
  if (points.isEmpty) return (0, const []);
  final distances = [0.0];
  for (var i = 1; i < points.length; i++) {
    distances.add(distances.last + (points[i] - points[i - 1]).distance);
  }
  final length = distances.last;
  if (length < .000001) return (length, [points.first]);

  var segment = 1;
  final samples = [points.first];
  for (var i = 1; i < _sampleCount - 1; i++) {
    final target = length * i / (_sampleCount - 1);
    while (distances[segment] < target) {
      segment++;
    }
    final start = distances[segment - 1];
    final fraction = (target - start) / (distances[segment] - start);
    samples.add(Offset.lerp(points[segment - 1], points[segment], fraction)!);
  }
  samples.add(points.last);
  return (length, samples);
}
