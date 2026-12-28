import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/learner_api.dart';

/// Whether an admin has answered feedback since the learner last looked.
class FeedbackReplies extends ValueNotifier<bool> {
  FeedbackReplies(this._api, String? account)
    : _key = 'hanyu.feedback.seen.v1:${account ?? ''}',
      super(false);

  final LearnerApi _api;
  final String _key;
  final _storage = SharedPreferencesAsync();
  bool _disposed = false;

  static DateTime? _latest(List<Json> reports) {
    DateTime? latest;
    for (final report in reports) {
      final closed = DateTime.tryParse(report['closed_at'] as String? ?? '');
      if (closed != null && (latest == null || closed.isAfter(latest))) {
        latest = closed;
      }
    }
    return latest;
  }

  Future<void> check() async {
    try {
      final page = await _api.get('/v1/feedback');
      final latest = _latest(jsonRows(page));
      if (latest == null) return;
      final seen = DateTime.tryParse(await _storage.getString(_key) ?? '');
      if (!_disposed) value = seen == null || latest.isAfter(seen);
    } catch (_) {
      // Only a hint. The help page still lists every reply.
    }
  }

  /// Called with the reports the learner has just been shown.
  Future<void> markSeen(List<Json> reports) async {
    if (!_disposed) value = false;
    final latest = _latest(reports);
    if (latest == null) return;
    try {
      await _storage.setString(_key, latest.toIso8601String());
    } catch (_) {
      // The hint returns next time if this device cannot remember it.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
