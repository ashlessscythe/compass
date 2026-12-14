import 'package:compass/features/settings/presentation/voice_picker_page.dart';
import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:compass/features/voice/application/voice_voices.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const tts = MethodChannel('flutter_tts');
  late List<MethodCall> ttsCalls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ttsCalls = [];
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
      overrides: [systemVoicesProvider.overrideWith((ref) async => voices)],
    );
    addTearDown(container.dispose);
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
}
