import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import 'exam.dart';

/// Keeps an account-scoped offline copy. Edits made during a request remain queued.
class HskProgress {
  HskProgress(
    this.prefs,
    this.api,
    this.account,
    this.currentAccount,
    this.notify,
  );
  final SharedPreferences prefs;
  final LearnerApi? api;
  final String account;
  final String? Function() currentAccount;
  final void Function() notify;
  String get key => 'hanyu.hsk3.v2.$account';
  static const path = '/v1/hsk-progress';
  final rows = <String, Json>{};
  final dirty = <String>{};
  bool syncing = false, offline = false, failed = false;
  bool get enabled => api != null && account != 'guest';
  bool get valid => !enabled || currentAccount() == account;
  Timer? timer;
  static String id(Attempt a) => a.ticket ?? '${a.start}-${a.seed}';

  void load() {
    final cache = prefs.getString(key);
    if (cache == null) {
      final legacy =
          jsonDecode(prefs.getString('hanyu.hsk3.v1.$account') ?? '[]') as List;
      for (final m in legacy) {
        final a = Attempt.read(m);
        record(a, stamp: a.end ?? a.start);
      }
    } else {
      final saved = jsonDecode(cache);
      for (final r in saved['rows']) {
        rows[r['attempt_id']] = r;
      }
      dirty.addAll(List<String>.from(saved['dirty']));
    }
  }

  List<Attempt> attempts() {
    final result = <Attempt>[];
    for (final row in rows.values) {
      if (row['state']['discarded'] == true) continue;
      result.add(Attempt.read(row['state']));
    }
    result.sort((a, b) {
      if ((a.end == null) != (b.end == null)) return a.end == null ? -1 : 1;
      return b.start.compareTo(a.start);
    });
    return result;
  }

  void record(Attempt a, {bool discard = false, int? stamp}) {
    final aid = id(a);
    final previous = rows[aid]?['changed_ms'] as int? ?? 0;
    final state = discard ? <String, dynamic>{'discarded': true} : a.json();
    if (!discard) {
      state['answers'] = List<String>.of(a.answers);
      state['marks'] = Map<String, int>.of(a.marks);
      state['feedback'] = Map<String, String>.of(a.feedback);
      state['score'] = a.total;
    }
    rows[aid] = {
      'attempt_id': aid,
      'changed_ms':
          stamp ?? max(previous + 1, DateTime.now().millisecondsSinceEpoch),
      'state': state,
    };
    if (enabled) dirty.add(aid);
  }

  Future<void> persist() async {
    try {
      final stored = await prefs.setString(
        key,
        jsonEncode({'rows': rows.values.toList(), 'dirty': dirty.toList()}),
      );
      failed = !stored;
    } catch (_) {
      failed = true;
    }
    notify();
  }

  Future<void> save(Attempt a, {bool discard = false}) async {
    record(a, discard: discard);
    if (enabled) {
      timer?.cancel();
      timer = Timer(const Duration(milliseconds: 550), () => sync());
    }
    await persist();
  }

  void flush() {
    timer?.cancel();
    if (dirty.isNotEmpty) unawaited(sync());
  }

  Future<void> sync({bool pull = false}) async {
    if (syncing || !enabled || !valid) return;
    syncing = true;
    notify();
    try {
      if (pull) {
        final data = await api!.get(path);
        if (!valid) return;
        for (final remote in data['attempts']) {
          final String aid = remote['attempt_id'];
          final local = rows[aid];
          if (local == null ||
              remote['changed_ms'] > local['changed_ms'] ||
              remote['state']['discarded'] == true ||
              (remote['state']['end'] != null &&
                  local['state']['end'] == null &&
                  local['state']['discarded'] != true)) {
            rows[aid] = remote;
            dirty.remove(aid);
          }
        }
      }
      while (dirty.isNotEmpty && valid) {
        final aid = dirty.first;
        final sent = rows[aid]!;
        final result = await api!.write(path, const Uuid().v4(), sent);
        if (!valid) return;
        if (identical(rows[aid], sent)) {
          rows[aid] = result;
          dirty.remove(aid);
        }
      }
      offline = false;
    } catch (_) {
      offline = true;
    } finally {
      syncing = false;
      if (valid) await persist();
    }
  }
}
