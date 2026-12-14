import 'dart:io';

import 'package:compass/features/assist/application/assist_backends.dart';
import 'package:compass/features/assist/application/assist_providers.dart';
import 'package:compass/features/settings/presentation/voice_picker_page.dart';
import 'package:compass/features/voice/application/cloud_speaker.dart';
import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:compass/features/voice/application/voice_voices.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const tts = MethodChannel('flutter_tts');
  late List<MethodCall> ttsCalls;
  late List<String> cloudCalls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ttsCalls = [];
    cloudCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tts, (call) async {
          ttsCalls.add(call);
          return 1;
        });
  });

  Future<ProviderContainer> pump(
    WidgetTester tester,
    List<SystemVoice> voices,
  ) async {
    final container = ProviderContainer(
      overrides: [
        systemVoicesProvider.overrideWith((ref) async => voices),
        // No files or audio plugin in widget tests: fetch only.
        cloudSpeakerFactoryProvider.overrideWith(
          (ref) =>
              (voice) => CloudSpeaker(
                voice: voice,
                fetch: ref.read(cloudAssistProvider).speak,
                player: _NoPlayer(),
                cacheDir: () async => throw const FileSystemException(),
              ),
        ),
        cloudAssistProvider.overrideWithValue(
          CloudAssist(
            installId: () async => 'install-1234567890',
            revenueCatId: () async => null,
            baseUrl: 'https://assist.test',
            client: MockClient((request) async {
              cloudCalls.add(request.url.path);
              if (request.url.path == '/v1/session') {
                return http.Response(
                  '{"token":"t","tier":"free",'
                  '"expiresAt":"2099-01-01T00:00:00Z"}',
                  200,
                );
              }
              if (request.url.path == '/v1/quota') {
                return http.Response(
                  '{"tier":"free","speechQuota":{"perDay":2500,'
                  '"remaining":2400,"resetAt":"2026-12-15T00:00:00Z"}}',
                  200,
                );
              }
              return http.Response('{"error":"speech_unavailable"}', 503);
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    // Tall enough to show the cloud and phone sections together.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: VoicePickerPage()),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  const ava = SystemVoice(
    id: 'com.apple.voice.premium.en-US.Ava',
    name: 'Ava',
    locale: 'en-US',
    quality: SystemVoiceQuality.premium,
  );
  const samantha = SystemVoice(
    id: 'com.apple.voice.compact.en-US.Samantha',
    name: 'Samantha',
    locale: 'en-US',
  );

  testWidgets('explains how to get a better voice when none is installed', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(tester, [samantha]);
    expect(find.byKey(const Key('voice_get_better')), findsOneWidget);
    expect(find.textContaining('Read & Speak'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('picking a voice saves it and plays a sample', (tester) async {
    final container = await pump(tester, [ava, samantha]);
    expect(find.byKey(const Key('voice_get_better')), findsNothing);
    expect(find.text('PREMIUM'), findsOneWidget);
    await tester.tap(find.text('Samantha'));
    await tester.pumpAndSettle();
    expect(container.read(voiceVoiceIdProvider), samantha.id);
    expect(
      ttsCalls.where((c) => c.method == 'setVoice').last.arguments,
      containsPair('identifier', samantha.id),
    );
    expect(ttsCalls.map((c) => c.method), contains('speak'));
  });

  testWidgets('cloud voices are off while voice stays on the phone', (
    tester,
  ) async {
    await pump(tester, [ava]);
    expect(find.text('Thalia'), findsOneWidget);
    expect(find.textContaining('Cloud voices are off'), findsOneWidget);
    await tester.tap(find.text('Thalia'));
    await tester.pumpAndSettle();
    expect(cloudCalls, isEmpty);
  });

  testWidgets('picking a cloud voice saves it; offline says so', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'voice.on_device_only': false});
    final container = await pump(tester, [ava]);
    expect(find.textContaining('2400 characters left today'), findsOneWidget);
    await tester.tap(find.text('Helena'));
    await tester.pumpAndSettle();
    expect(container.read(voiceCloudVoiceProvider), 'helena');
    expect(cloudCalls, contains('/v1/speak'));
    expect(find.textContaining('Couldn’t reach the cloud voices'), findsOne);
    expect(find.text('Speaks when Helena can’t.'), findsOneWidget);
    // Picking a phone voice turns the cloud voice off.
    await tester.tap(find.text('Ava'));
    await tester.pumpAndSettle();
    expect(container.read(voiceCloudVoiceProvider), isNull);
  });
}

class _NoPlayer implements SpeechPlayer {
  @override
  Future<void> play(String path) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}
