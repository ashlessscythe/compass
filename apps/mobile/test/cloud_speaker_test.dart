import 'dart:io';
import 'dart:typed_data';

import 'package:compass/features/assist/application/assist_backends.dart';
import 'package:compass/features/settings/presentation/voice_picker_page.dart';
import 'package:compass/features/voice/application/cloud_speaker.dart';
import 'package:compass/features/voice/domain/cloud_voices.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakePlayer implements SpeechPlayer {
  final played = <String>[];
  bool fail = false;

  @override
  Future<void> play(String path) async {
    if (fail) {
      throw StateError('no audio');
    }
    played.add(path);
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

final _mp3 = Uint8List.fromList(List.filled(200, 7));

void main() {
  late Directory dir;
  late _FakePlayer player;
  late List<String> asked;
  late CloudSpeech Function(String text) answer;
  var now = DateTime.utc(2026, 12, 14, 12);

  CloudSpeaker speaker() => CloudSpeaker(
    voice: 'thalia',
    fetch: (text, voice) async {
      asked.add('$voice:$text');
      return answer(text);
    },
    player: player,
    cacheDir: () async => dir,
    clock: () => now,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cloud_speech');
    player = _FakePlayer();
    asked = [];
    answer = (_) => SpeechGot(_mp3);
    now = DateTime.utc(2026, 12, 14, 12);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('speaks in the cloud voice and keeps short replies', () async {
    final s = speaker();
    expect(await s.speak('Of what?'), isTrue);
    expect(await s.speak('of   what?'), isTrue);
    expect(asked, ['thalia:Of what?'], reason: 'second time from the phone');
    expect(player.played, hasLength(2));
    expect(File(player.played.first).existsSync(), isTrue);
  });

  test('long replies are played once and not kept', () async {
    final s = speaker();
    final long = 'The black case has ${'seven red pieces, ' * 10}done.';
    expect(long.length, greaterThan(cloudSpeechCacheChars));
    expect(await s.speak(long), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await s.speak(long), isTrue);
    expect(asked, hasLength(2));
    final kept = dir.listSync().whereType<File>();
    expect(kept, isEmpty);
  });

  test('over the allowance: phone voice until it resets', () async {
    answer = (_) => const SpeechLimited(
      reason: 'daily_quota',
      retryAfter: Duration(hours: 5),
    );
    final s = speaker();
    expect(await s.speak('Got it.'), isFalse);
    expect(s.lastFallback, 'limited_daily_quota');
    answer = (_) => SpeechGot(_mp3);
    expect(await s.speak('Which one?'), isFalse, reason: 'still resting');
    expect(asked, hasLength(1));
    now = now.add(const Duration(hours: 6));
    expect(await s.speak('Which one?'), isTrue);
  });

  test('offline: phone voice, and a cached reply still plays', () async {
    final s = speaker();
    expect(await s.speak('Okay?'), isTrue);
    answer = (_) => const SpeechFailed('network');
    expect(await s.speak('Something new'), isFalse);
    expect(s.lastFallback, 'network');
    expect(await s.speak('Okay?'), isTrue, reason: 'kept on the phone');
    expect(await s.speak('Another new one'), isFalse);
    expect(asked, hasLength(2), reason: 'resting after the failure');
  });

  test('a player error falls back to the phone voice', () async {
    player.fail = true;
    expect(await speaker().speak('Got it.'), isFalse);
  });

  test('cache keys differ by voice and match ignoring case', () {
    expect(
      cloudSpeechCacheKey('thalia', 'Of what?'),
      cloudSpeechCacheKey('thalia', 'of what?'),
    );
    expect(
      cloudSpeechCacheKey('thalia', 'Of what?'),
      isNot(cloudSpeechCacheKey('apollo', 'Of what?')),
    );
  });

  test('allowance reads in replies', () {
    expect(cloudVoiceAllowance(), contains('Free: about 50 replies a day'));
    expect(cloudVoiceAllowance(), contains('Pro: about 500'));
    expect(cloudVoiceAllowance(remaining: 1200), contains('1200 characters'));
  });

  group('CloudAssist.speak', () {
    CloudAssist cloud(http.Response Function(http.Request) speak) =>
        CloudAssist(
          installId: () async => 'install-1234567890',
          revenueCatId: () async => null,
          baseUrl: 'https://assist.test',
          client: MockClient((request) async {
            if (request.url.path == '/v1/session') {
              return http.Response(
                '{"token":"t","tier":"free",'
                '"expiresAt":"2099-01-01T00:00:00Z",'
                '"speechQuota":{"perDay":2500,"remaining":2500,'
                '"resetAt":"2026-12-15T00:00:00Z"}}',
                200,
              );
            }
            return speak(request);
          }),
        );

    test('returns audio and tracks characters left', () async {
      final c = cloud((request) {
        expect(request.headers['Authorization'], 'Bearer t');
        return http.Response.bytes(
          _mp3,
          200,
          headers: {'x-compass-speech-remaining': '2490'},
        );
      });
      final got = await c.speak('Got it.', 'thalia');
      expect(got, isA<SpeechGot>());
      expect(c.speechQuota!.remaining, 2490);
    });

    test('a 429 says why', () async {
      final c = cloud(
        (_) => http.Response(
          '{"error":"limited","reason":"daily_quota","retryAfterSeconds":600}',
          429,
        ),
      );
      final got = await c.speak('Got it.', 'thalia');
      expect(got, isA<SpeechLimited>());
      expect((got as SpeechLimited).reason, 'daily_quota');
    });
  });
}
