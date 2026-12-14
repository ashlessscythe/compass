import 'package:compass/features/assist/application/assist_backends.dart';
import 'package:compass/features/assist/application/assist_metrics.dart';
import 'package:compass/features/assist/application/assist_service.dart';
import 'package:compass/features/entitlements/application/entitlement_providers.dart';
import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

const _enabledKey = 'assist.enabled';
const _shareKey = 'assist.share_stats';
const _installKey = 'assist.install_id';

/// The same key Settings › Voice › Keep voice on this phone writes.
const _onDeviceOnlyKey = 'voice.on_device_only';

/// A bool setting stored in SharedPreferences.
class _PrefSwitch extends Notifier<bool> {
  _PrefSwitch(this.key, this.fallback);

  final String key;
  final bool fallback;

  @override
  bool build() {
    _load();
    return fallback;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getBool(key) ?? fallback;
  }

  Future<void> set(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }
}

/// Settings › Voice › Smart understanding (default on): sentences the
/// rules can't read go to a language model.
final assistEnabledProvider = NotifierProvider<_PrefSwitch, bool>(
  () => _PrefSwitch(_enabledKey, true),
);

/// Settings › Voice › Share voice stats (default off): counts and timings,
/// never words, sent every few hours.
final assistShareStatsProvider = NotifierProvider<_PrefSwitch, bool>(
  () => _PrefSwitch(_shareKey, false),
);

Future<String> _installId() async {
  final prefs = await SharedPreferences.getInstance();
  var id = prefs.getString(_installKey);
  if (id == null || id.length < 16) {
    id = const Uuid().v4();
    await prefs.setString(_installKey, id);
  }
  return id;
}

Future<String?> _revenueCatId() async {
  if (kIsWeb || revenueCatApiKey.isEmpty) {
    return null;
  }
  try {
    return await Purchases.appUserID;
  } on Object {
    return null;
  }
}

final Provider<OnDeviceAssist> onDeviceAssistProvider = Provider((ref) => OnDeviceAssist());

final Provider<CloudAssist> cloudAssistProvider = Provider(
  (ref) => CloudAssist(installId: _installId, revenueCatId: _revenueCatId),
);

final Provider<AssistMetrics> assistMetricsProvider = Provider((ref) => AssistMetrics());

/// Read fresh from storage each time, so a switch flipped a moment ago
/// counts.
Future<AssistAvailability> readAssistAvailability(
  OnDeviceAssist onDevice,
) async {
  final prefs = await SharedPreferences.getInstance();
  return AssistAvailability(
    enabled: prefs.getBool(_enabledKey) ?? true,
    onDeviceOnly: prefs.getBool(_onDeviceOnlyKey) ?? true,
    onDevice: await onDevice.status(),
  );
}

final Provider<AssistService> assistServiceProvider = Provider((ref) {
  final onDevice = ref.watch(onDeviceAssistProvider);
  return AssistService(
    availability: () => readAssistAvailability(onDevice),
    onDevice: onDevice,
    cloud: ref.watch(cloudAssistProvider),
    metrics: ref.watch(assistMetricsProvider),
    shareStats: () async {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_shareKey) ?? false;
    },
  );
});

/// What Settings shows: which model this phone would use, and the cloud
/// allowance when the cloud is the one.
final AutoDisposeFutureProvider<({AssistAvailability availability, AssistQuota? quota})> assistStatusProvider =
    FutureProvider.autoDispose<
      ({AssistAvailability availability, AssistQuota? quota})
    >((ref) async {
      final onDevice = ref.watch(onDeviceAssistProvider);
      final availability = AssistAvailability(
        enabled: ref.watch(assistEnabledProvider),
        onDeviceOnly: ref.watch(voiceOnDeviceOnlyProvider),
        onDevice: await onDevice.status(),
      );
      AssistQuota? quota;
      if (availability.route == AssistRoute.cloud) {
        quota = await ref.read(cloudAssistProvider).refreshQuota();
      }
      return (availability: availability, quota: quota);
    });

/// Which model this phone would use right now, without asking the cloud
/// for the allowance (quick add shows its smart fill button from this).
final AutoDisposeFutureProvider<AssistRoute> assistRouteProvider = FutureProvider.autoDispose<AssistRoute>((
  ref,
) async {
  final onDevice = ref.watch(onDeviceAssistProvider);
  return AssistAvailability(
    enabled: ref.watch(assistEnabledProvider),
    onDeviceOnly: ref.watch(voiceOnDeviceOnlyProvider),
    onDevice: await onDevice.status(),
  ).route;
});
