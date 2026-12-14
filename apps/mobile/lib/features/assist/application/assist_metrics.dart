import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Counts and timings for the smart fallback, never what was said. Kept on
/// the phone; sent (summed) only when Settings › Voice › Share voice stats
/// is on.
class AssistCounters {
  AssistCounters([Map<String, Object?>? json]) {
    if (json != null) {
      for (final e in json.entries) {
        final v = e.value;
        if (v is num) {
          values[e.key] = v.toInt();
        }
      }
    }
  }

  final Map<String, int> values = {};

  int operator [](String key) => values[key] ?? 0;

  void add(String key, [int by = 1]) => values[key] = this[key] + by;

  bool get isEmpty => values.values.every((v) => v == 0);

  Map<String, int> toJson() => Map.of(values);

  /// The Worker's report shape: `{utterances, onDevice: {calls, …}, …}`.
  Map<String, Object> toReport() {
    final out = <String, Object>{};
    final nested = <String, Map<String, int>>{};
    for (final MapEntry(:key, :value) in values.entries) {
      final dot = key.indexOf('.');
      if (dot < 0) {
        out[key] = value;
      } else {
        (nested[key.substring(0, dot)] ??= {})[key.substring(dot + 1)] = value;
      }
    }
    return {...out, ...nested};
  }
}

enum AssistBackendKind { onDevice, cloud }

class AssistMetrics {
  AssistMetrics({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefs;

  static const _pendingKey = 'assist.metrics.pending';
  static const _totalKey = 'assist.metrics.total';
  static const _sinceKey = 'assist.metrics.since';
  static const _sentAtKey = 'assist.metrics.sent_at';

  Future<void> _bump(Map<String, int> changes) async {
    final prefs = await _prefs();
    for (final key in [_pendingKey, _totalKey]) {
      final c = AssistCounters(_read(prefs, key));
      for (final e in changes.entries) {
        c.add(e.key, e.value);
      }
      await prefs.setString(key, jsonEncode(c.toJson()));
    }
    if (!prefs.containsKey(_sinceKey)) {
      await prefs.setString(
        _sinceKey,
        DateTime.now().toUtc().toIso8601String(),
      );
    }
  }

  Map<String, Object?>? _read(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key);
    if (raw == null) {
      return null;
    }
    try {
      return (jsonDecode(raw) as Map).cast<String, Object?>();
    } on Object {
      return null;
    }
  }

  /// One turn the rules read (or didn't).
  Future<void> turn({required bool handled}) => _bump({
    'utterances': 1,
    if (handled) 'rulesHandled': 1 else 'rulesMissed': 1,
  });

  /// An unread sentence that looked like chatter, so it wasn't sent.
  Future<void> gated() => _bump({'gated': 1});

  /// An unread sentence with no model to ask (off, or not on this phone).
  Future<void> unavailable() => _bump({'unavailable': 1});

  Future<void> call(
    AssistBackendKind backend, {
    required Duration latency,
    bool command = false,
    bool error = false,
    bool limited = false,
  }) {
    final side = backend.name;
    return _bump({
      '$side.calls': 1,
      if (limited)
        '$side.limited': 1
      else if (error)
        '$side.errors': 1
      else if (command)
        '$side.commands': 1
      else
        '$side.none': 1,
      '$side.latencyMsSum': latency.inMilliseconds,
    });
  }

  /// The person's answer to "I think you mean …, okay?".
  Future<void> confirmed({required bool yes}) =>
      _bump({if (yes) 'confirmed': 1 else 'declined': 1});

  Future<({AssistCounters total, DateTime? since})> totals() async {
    final prefs = await _prefs();
    return (
      total: AssistCounters(_read(prefs, _totalKey)),
      since: DateTime.tryParse(prefs.getString(_sinceKey) ?? ''),
    );
  }

  /// Counts since the last report, when one is due (every 6 hours).
  Future<AssistCounters?> dueReport({DateTime? now}) async {
    final prefs = await _prefs();
    final pending = AssistCounters(_read(prefs, _pendingKey));
    if (pending.isEmpty) {
      return null;
    }
    final sent = DateTime.tryParse(prefs.getString(_sentAtKey) ?? '');
    final at = now ?? DateTime.now().toUtc();
    if (sent != null && at.difference(sent) < const Duration(hours: 6)) {
      return null;
    }
    return pending;
  }

  Future<void> reported({DateTime? now}) async {
    final prefs = await _prefs();
    await prefs.remove(_pendingKey);
    await prefs.setString(
      _sentAtKey,
      (now ?? DateTime.now().toUtc()).toIso8601String(),
    );
  }

  Future<void> reset() async {
    final prefs = await _prefs();
    for (final k in [_pendingKey, _totalKey, _sinceKey]) {
      await prefs.remove(k);
    }
  }
}
