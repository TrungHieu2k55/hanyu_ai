import 'dart:math' show max, min;

enum MemoryRating {
  forgot(0, 'Quên'),
  hard(3, 'Khó'),
  remembered(4, 'Nhớ'),
  easy(5, 'Dễ');

  const MemoryRating(this.quality, this.label);
  final int quality;
  final String label;
}

class ReviewSchedule {
  const ReviewSchedule({
    this.repetitions = 0,
    this.intervalDays = 0,
    this.ease = 2.5,
  });
  final int repetitions, intervalDays;
  final double ease;

  // Match PostgreSQL numeric(8,4) and Python Decimal, including half-day ties.
  static const _scale = 10000;
  static const _maxDays = 1000000; // Also enforced by local backup restore.

  int _interval(MemoryRating rating, int easeUnits) {
    if (rating == MemoryRating.forgot) return 1;
    if (repetitions == 0) {
      return switch (rating) {
        MemoryRating.easy => 4,
        MemoryRating.remembered => 2,
        _ => 1,
      };
    }
    if (repetitions == 1) {
      return max(intervalDays, switch (rating) {
        MemoryRating.easy => 9,
        MemoryRating.remembered => 6,
        _ => 3,
      });
    }

    int grown(int numerator, int denominator) =>
        (intervalDays * numerator + denominator ~/ 2) ~/ denominator;
    final hard = max(intervalDays + 1, grown(12, 10));
    if (rating == MemoryRating.hard) return hard;
    final good = max(hard + 1, grown(easeUnits, _scale));
    if (rating == MemoryRating.remembered) return good;
    return max(good + 1, grown(easeUnits * 13, _scale * 10));
  }

  ReviewSchedule next(MemoryRating rating) {
    final easeUnits = (ease * _scale).round();
    final difference = 5 - rating.quality;
    final delta = 1000 - difference * (800 + difference * 200);
    return ReviewSchedule(
      repetitions: rating == MemoryRating.forgot ? 0 : repetitions + 1,
      intervalDays: min(_maxDays, _interval(rating, easeUnits)),
      ease: max(13000, easeUnits + delta) / _scale,
    );
  }
}
