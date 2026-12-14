import 'dart:async';

import 'package:compass/features/assist/application/assist_backends.dart';
import 'package:compass/features/assist/application/assist_metrics.dart';
import 'package:compass/features/assist/domain/assist_command.dart';
import 'package:compass/features/assist/domain/assist_fallback.dart';
import 'package:compass/features/assist/domain/assist_request.dart';

/// Which model a sentence the rules couldn't read goes to.
enum AssistRoute {
  /// Apple Intelligence on this phone.
  onDevice,

  /// Compass's Worker on Cloudflare.
  cloud,

  /// Nothing: smart understanding is off, or the only option left would
  /// send words off the phone while "Keep voice on this phone" is on.
  none,
}

class AssistAvailability {
  const AssistAvailability({
    required this.enabled,
    required this.onDeviceOnly,
    required this.onDevice,
  });

  /// Settings › Voice › Smart understanding.
  final bool enabled;

  /// Settings › Voice › Keep voice on this phone.
  final bool onDeviceOnly;
  final OnDeviceStatus onDevice;

  bool get cloudAllowed => enabled && !onDeviceOnly;

  /// On-device when the phone has it, else the cloud when allowed.
  AssistRoute get route {
    if (!enabled) {
      return AssistRoute.none;
    }
    if (onDevice.available) {
      return AssistRoute.onDevice;
    }
    return cloudAllowed ? AssistRoute.cloud : AssistRoute.none;
  }
}

/// Routes a sentence to the on-device model or the cloud and keeps the
/// counts. Voice mode and quick add both use it.
class AssistService implements AssistFallback {
  AssistService({
    required this.availability,
    required this.onDevice,
    required this.cloud,
    required this.metrics,
    this.shareStats,
  });

  final Future<AssistAvailability> Function() availability;
  final OnDeviceAssist onDevice;
  final CloudAssist cloud;
  final AssistMetrics metrics;

  /// Whether counts may be sent (Settings › Voice › Share voice stats).
  final Future<bool> Function()? shareStats;

  Future<AssistRoute> route() async => (await availability()).route;

  @override
  void noteTurn({required bool handled}) =>
      unawaited(metrics.turn(handled: handled));

  @override
  void noteGated() => unawaited(metrics.gated());

  @override
  void noteConfirm({required bool yes}) =>
      unawaited(metrics.confirmed(yes: yes));

  @override
  Future<AssistResult> interpret(AssistRequest request) async {
    final a = await availability();
    var route = a.route;
    if (route == AssistRoute.none) {
      unawaited(metrics.unavailable());
      return AssistResult.nothing;
    }
    if (route == AssistRoute.onDevice) {
      final started = DateTime.now();
      final answer = await onDevice.interpret(request);
      final latency = DateTime.now().difference(started);
      if (answer is AssistGot) {
        unawaited(
          metrics.call(
            AssistBackendKind.onDevice,
            latency: latency,
            command: !answer.command.isNone,
          ),
        );
        _maybeReport();
        return AssistResult(answer.command);
      }
      unawaited(
        metrics.call(AssistBackendKind.onDevice, latency: latency, error: true),
      );
      // Apple's model refused or failed (guardrails, context too long):
      // the cloud may try when it's allowed.
      if (!a.cloudAllowed) {
        return AssistResult.nothing;
      }
      route = AssistRoute.cloud;
    }
    final started = DateTime.now();
    final answer = await cloud.interpret(request);
    final latency = DateTime.now().difference(started);
    switch (answer) {
      case AssistGot(:final command):
        unawaited(
          metrics.call(
            AssistBackendKind.cloud,
            latency: latency,
            command: !command.isNone,
          ),
        );
        _maybeReport();
        return AssistResult(command);
      case AssistLimited():
        unawaited(
          metrics.call(
            AssistBackendKind.cloud,
            latency: latency,
            limited: true,
          ),
        );
        return AssistResult(
          AssistCommand.none,
          limit: AssistLimitNotice(
            daily: answer.daily,
            pro: answer.quota?.pro ?? false,
            perDay: answer.quota?.perDay,
          ),
        );
      case AssistFailed():
        unawaited(
          metrics.call(AssistBackendKind.cloud, latency: latency, error: true),
        );
        return AssistResult.nothing;
    }
  }

  bool _reporting = false;

  /// Sends summed counts at most every 6 hours, only when sharing is on.
  void _maybeReport() {
    if (_reporting || shareStats == null) {
      return;
    }
    _reporting = true;
    unawaited(() async {
      try {
        if (!await shareStats!()) {
          return;
        }
        final due = await metrics.dueReport();
        if (due != null && await cloud.report(due.toReport())) {
          await metrics.reported();
        }
      } on Object {
        // Try again after the next call.
      } finally {
        _reporting = false;
      }
    }());
  }
}
