import 'dart:async';
import 'dart:convert';

import 'package:compass/features/assist/domain/assist_command.dart';
import 'package:compass/features/assist/domain/assist_prompt.dart';
import 'package:compass/features/assist/domain/assist_request.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// A model answer, or why there isn't one.
sealed class AssistAnswer {
  const AssistAnswer();
}

class AssistGot extends AssistAnswer {
  const AssistGot(this.command, {this.quota});

  final AssistCommand command;
  final AssistQuota? quota;
}

/// Free or Pro daily allowance ran out, or too many too fast.
class AssistLimited extends AssistAnswer {
  const AssistLimited({
    required this.reason,
    required this.retryAfter,
    this.quota,
  });

  /// `rate`, `daily_quota`, `ip` or `busy`.
  final String reason;
  final Duration retryAfter;
  final AssistQuota? quota;

  bool get daily => reason == 'daily_quota';
}

class AssistFailed extends AssistAnswer {
  const AssistFailed(this.reason);

  final String reason;
}

class AssistQuota {
  const AssistQuota({
    required this.tier,
    required this.perDay,
    required this.remaining,
    required this.resetAt,
  });

  static AssistQuota? fromJson(String tier, Object? json) {
    if (json is! Map) {
      return null;
    }
    return AssistQuota(
      tier: tier,
      perDay: (json['perDay'] as num?)?.toInt() ?? 0,
      remaining: (json['remaining'] as num?)?.toInt() ?? 0,
      resetAt:
          DateTime.tryParse(json['resetAt'] as String? ?? '') ??
          DateTime.now().toUtc(),
    );
  }

  /// `free` or `pro`.
  final String tier;
  final int perDay;
  final int remaining;
  final DateTime resetAt;

  bool get pro => tier == 'pro';
}

// ----------------------------------------------------------------- on device

/// Why the on-device model can or can't run, as iOS reports it.
class OnDeviceStatus {
  const OnDeviceStatus({required this.available, this.reason});

  static const unsupported = OnDeviceStatus(
    available: false,
    reason: 'unsupported',
  );

  final bool available;

  /// `deviceNotEligible`, `appleIntelligenceNotEnabled`, `modelNotReady`,
  /// `unsupported` (not iOS 26 / not Apple), or null when available.
  final String? reason;

  /// One line for Settings.
  String get explanation => switch (reason) {
    null => 'Apple Intelligence on this phone',
    'deviceNotEligible' =>
      'This phone can’t run Apple Intelligence (it needs an iPhone 15 Pro '
          'or newer)',
    'appleIntelligenceNotEnabled' =>
      'Apple Intelligence is turned off in iOS Settings',
    'modelNotReady' => 'Apple Intelligence is still downloading',
    _ => 'Needs iOS 26 with Apple Intelligence',
  };
}

/// Apple's Foundation Models framework (iOS 26), through the
/// `compass/on_device_llm` channel in ios/Runner/OnDeviceLanguageModel.swift.
class OnDeviceAssist {
  OnDeviceAssist({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('compass/on_device_llm');

  final MethodChannel _channel;

  static bool get _platformMayHaveIt =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<OnDeviceStatus> status() async {
    if (!_platformMayHaveIt) {
      return OnDeviceStatus.unsupported;
    }
    try {
      final result = await _channel.invokeMapMethod<String, Object?>('status');
      if (result == null) {
        return OnDeviceStatus.unsupported;
      }
      return OnDeviceStatus(
        available: result['available'] == true,
        reason: result['available'] == true
            ? null
            : result['reason'] as String? ?? 'unsupported',
      );
    } on MissingPluginException {
      return OnDeviceStatus.unsupported;
    } on PlatformException {
      return OnDeviceStatus.unsupported;
    }
  }

  Future<AssistAnswer> interpret(AssistRequest request) async {
    try {
      final reply = await _channel
          .invokeMethod<String>('interpret', {
            'instructions': assistSystemPrompt,
            'prompt': assistUserPrompt(request),
          })
          .timeout(const Duration(seconds: 12));
      if (reply == null) {
        return const AssistFailed('empty');
      }
      return AssistGot(
        AssistCommand.fromJson(
          jsonDecode(reply),
          itemIds: request.itemIds,
          fieldKeys: request.fieldKeys,
        ),
      );
    } on TimeoutException {
      return const AssistFailed('timeout');
    } on PlatformException catch (e) {
      return AssistFailed(e.code);
    } on FormatException {
      return const AssistFailed('bad_json');
    } on MissingPluginException {
      return const AssistFailed('unsupported');
    }
  }
}

// --------------------------------------------------------------------- cloud

/// Where the Worker lives; `--dart-define=COMPASS_ASSIST_URL=…` overrides.
const compassAssistUrl = String.fromEnvironment(
  'COMPASS_ASSIST_URL',
  defaultValue: 'https://assist.getcompass.space',
);

/// The Cloudflare Worker (workers/assist). Works the same on iOS, Android
/// and the web build. It needs a short-lived session token, made from this
/// install's id (and the RevenueCat id, which is how Pro gets more calls).
class CloudAssist {
  CloudAssist({
    required this.installId,
    required this.revenueCatId,
    this.baseUrl = compassAssistUrl,
    http.Client? client,
  }) : _http = client ?? http.Client();

  final Future<String> Function() installId;
  final Future<String?> Function() revenueCatId;
  final String baseUrl;
  final http.Client _http;

  String? _token;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  String _tier = 'free';
  AssistQuota? quota;

  /// Cloud speech allowance today, in characters.
  AssistQuota? speechQuota;

  Uri _uri(String path) =>
      Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}$path');

  static String get _platform {
    if (kIsWeb) {
      return 'web';
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      TargetPlatform.macOS => 'macos',
      _ => 'other',
    };
  }

  /// Signs in (again) when there's no token or it's about to expire.
  Future<String?> _session({bool force = false}) async {
    if (!force &&
        _token != null &&
        DateTime.now().isBefore(
          _expires.subtract(const Duration(minutes: 5)),
        )) {
      return _token;
    }
    final response = await _http
        .post(
          _uri('/v1/session'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'installId': await installId(),
            'rcAppUserId': await revenueCatId(),
            'platform': _platform,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      return null;
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    _token = body['token'] as String?;
    _tier = body['tier'] as String? ?? 'free';
    _expires =
        DateTime.tryParse(body['expiresAt'] as String? ?? '') ?? DateTime.now();
    quota = AssistQuota.fromJson(_tier, body['quota']);
    speechQuota =
        AssistQuota.fromJson(_tier, body['speechQuota']) ?? speechQuota;
    return _token;
  }

  /// Today's allowance, for Settings (signs in if needed).
  Future<AssistQuota?> refreshQuota() async {
    try {
      final token = await _session();
      if (token == null) {
        return null;
      }
      final response = await _http
          .get(_uri('/v1/quota'), headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        _tier = body['tier'] as String? ?? _tier;
        quota = AssistQuota.fromJson(_tier, body['quota']);
        speechQuota =
            AssistQuota.fromJson(_tier, body['speechQuota']) ?? speechQuota;
      }
    } on Object {
      // Offline: Settings shows the limits without "left today".
    }
    return quota;
  }

  Future<AssistAnswer> interpret(AssistRequest request) async {
    try {
      var response = await _post('/v1/interpret', request.toJson());
      if (response?.statusCode == 401) {
        response = await _post('/v1/interpret', request.toJson(), force: true);
      }
      if (response == null) {
        return const AssistFailed('no_session');
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 429) {
        final q = AssistQuota.fromJson(_tier, body['quota']);
        if (q != null) {
          quota = q;
        }
        return AssistLimited(
          reason: body['reason'] as String? ?? 'rate',
          retryAfter: Duration(
            seconds: (body['retryAfterSeconds'] as num?)?.toInt() ?? 60,
          ),
          quota: q,
        );
      }
      if (response.statusCode != 200) {
        return AssistFailed('http_${response.statusCode}');
      }
      quota = AssistQuota.fromJson(_tier, body['quota']) ?? quota;
      return AssistGot(
        AssistCommand.fromJson(
          body['command'],
          itemIds: request.itemIds,
          fieldKeys: request.fieldKeys,
        ),
        quota: quota,
      );
    } on TimeoutException {
      return const AssistFailed('timeout');
    } on Object {
      return const AssistFailed('network');
    }
  }

  /// Says [text] in the cloud [voice]: MP3 bytes back, or why not. Short
  /// replies are cached at Cloudflare's edge and don't count.
  Future<CloudSpeech> speak(String text, String voice) async {
    try {
      final payload = {'text': text, 'voice': voice};
      var response = await _post(
        '/v1/speak',
        payload,
        timeout: const Duration(seconds: 6),
      );
      if (response?.statusCode == 401) {
        response = await _post(
          '/v1/speak',
          payload,
          force: true,
          timeout: const Duration(seconds: 6),
        );
      }
      if (response == null) {
        return const SpeechFailed('no_session');
      }
      if (response.statusCode == 429) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final q = AssistQuota.fromJson(_tier, body['quota']);
        if (q != null) {
          speechQuota = q;
        }
        return SpeechLimited(
          reason: body['reason'] as String? ?? 'rate',
          retryAfter: Duration(
            seconds: (body['retryAfterSeconds'] as num?)?.toInt() ?? 60,
          ),
        );
      }
      if (response.statusCode != 200 || response.bodyBytes.length < 100) {
        return SpeechFailed('http_${response.statusCode}');
      }
      final left = int.tryParse(
        response.headers['x-compass-speech-remaining'] ?? '',
      );
      final q = speechQuota;
      if (left != null && q != null) {
        speechQuota = AssistQuota(
          tier: q.tier,
          perDay: q.perDay,
          remaining: left,
          resetAt: q.resetAt,
        );
      }
      return SpeechGot(response.bodyBytes);
    } on TimeoutException {
      return const SpeechFailed('timeout');
    } on Object {
      return const SpeechFailed('network');
    }
  }

  /// Sends summed counts (opt-in). True when the Worker took them.
  Future<bool> report(Map<String, Object> counters) async {
    try {
      final response = await _post('/v1/report', {'counters': counters});
      return response?.statusCode == 200;
    } on Object {
      return false;
    }
  }

  Future<http.Response?> _post(
    String path,
    Map<String, Object?> body, {
    bool force = false,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final token = await _session(force: force);
    if (token == null) {
      return null;
    }
    return _http
        .post(
          _uri(path),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);
  }
}

/// A cloud voice reply: the audio, or why the phone's voice should speak.
sealed class CloudSpeech {
  const CloudSpeech();
}

class SpeechGot extends CloudSpeech {
  const SpeechGot(this.mp3);

  final Uint8List mp3;
}

/// Over the daily character allowance (`daily_quota`), too fast (`rate`),
/// or the service is busy (`ip`, `busy`).
class SpeechLimited extends CloudSpeech {
  const SpeechLimited({required this.reason, required this.retryAfter});

  final String reason;
  final Duration retryAfter;
}

class SpeechFailed extends CloudSpeech {
  const SpeechFailed(this.reason);

  final String reason;
}
