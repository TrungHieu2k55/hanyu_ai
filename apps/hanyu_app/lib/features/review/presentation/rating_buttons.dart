import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';

/// Four ratings that save on tap. Each says when the word would come back.
class RatingButtons extends StatefulWidget {
  const RatingButtons({required this.days, required this.onRate, super.key});

  /// Days until the next review by rating. Older servers do not send them.
  final Json? days;
  final Future<void> Function(int quality, String key) onRate;

  @override
  State<RatingButtons> createState() => _RatingButtonsState();
}

class _RatingButtonsState extends State<RatingButtons> {
  static const _ratings = [(0, 'Quên'), (3, 'Khó'), (4, 'Nhớ'), (5, 'Dễ')];

  // A retry of the same rating must reuse its key so it is counted once.
  final keys = <int, String>{};
  int? saving;
  String? error;

  Future<void> rate(int quality) async {
    if (saving != null) return;
    setState(() {
      saving = quality;
      error = null;
    });
    try {
      await widget.onRate(
        quality,
        keys.putIfAbsent(quality, () => const Uuid().v4()),
      );
    } catch (problem) {
      if (mounted) setState(() => error = onlineError(problem));
    } finally {
      if (mounted) setState(() => saving = null);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = constraints.maxWidth / scale < 280 ? 2 : 4;
      final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Bạn nhớ từ này thế nào?',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (quality, label) in _ratings)
                SizedBox(
                  width: width,
                  child: _button(quality, label, widget.days?['$quality']),
                ),
            ],
          ),
          if (error case final message?) ...[
            const SizedBox(height: 12),
            Semantics(liveRegion: true, child: Text(message)),
          ],
        ],
      );
    },
  );

  Widget _button(int quality, String label, Object? days) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
      minimumSize: const Size(48, 60),
    ),
    onPressed: saving != null ? null : () => rate(quality),
    child: saving == quality
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: 'Đang lưu',
            ),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label),
              if (days is int)
                Text(
                  _wait(days),
                  semanticsLabel: 'ôn lại sau ${_wait(days)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
  );
}

String _wait(int days) => switch (days) {
  < 60 => '$days ngày',
  < 730 => '${(days / 30).round()} tháng',
  _ => '${(days / 365).round()} năm',
};
