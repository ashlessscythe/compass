import 'package:compass/features/voice/application/voice_io.dart';
import 'package:compass/features/voice/presentation/voice_mode_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/compass_test_harness.dart';

/// Speech stand-in: records what was said, and hears what the test says.
class _FakeVoiceIO implements VoiceIO {
  _FakeVoiceIO({this.available = true});

  final bool available;
  final spoken = <String>[];
  void Function(VoiceHeard heard)? _onHeard;
  bool listening = false;

  void hear(String words) {
    final onHeard = _onHeard;
    _onHeard = null;
    listening = false;
    onHeard?.call(VoiceHeard(words, isFinal: true));
  }

  @override
  bool get onDeviceOnly => true;

  @override
  String? get unavailableReason =>
      available ? null : 'No on-device speech here.';

  @override
  Future<bool> init() async => available;

  @override
  Future<void> listen({
    required void Function(VoiceHeard heard) onHeard,
    required void Function() onEnd,
  }) async {
    listening = true;
    _onHeard = onHeard;
  }

  @override
  Future<void> stopListening() async => listening = false;

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stopSpeaking() async {}

  @override
  Future<void> dispose() async {}
}

/// The mic pulses while it listens, so pumpAndSettle would never settle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(setUpCompassWidgetTest);

  testWidgets('voice mode greets, adds by voice and captions both sides', (
    tester,
  ) async {
    final io = _FakeVoiceIO();
    final database = await pumpCompassAtDomainHome(
      tester,
      overrides: [voiceIOProvider.overrideWith((ref) => io)],
      displayName: CompassTestDomains.jewelryDisplayName,
      homeTitle: CompassTestDomains.jewelryDisplayName,
      homeTagline: 'Know where every piece is.',
    );

    await tester.tap(find.byKey(voiceModeButtonKey));
    await _settle(tester);
    expect(find.byKey(voiceModePageKey), findsOneWidget);
    expect(find.text('What are we adding?'), findsOneWidget);
    expect(io.spoken, ['What are we adding?']);
    expect(io.listening, isTrue);

    io.hear('make a black case in the bedroom');
    await _settle(tester);
    expect(
      find.text('I’ll make a bedroom, then a black case in it. Okay?'),
      findsOneWidget,
    );

    // Side-talk is captioned but ignored, and the question stays open.
    io.hear("yeah I'll be right there");
    await _settle(tester);
    expect(find.text('Not for me, so I let it go'), findsOneWidget);
    expect(
      io.spoken.last,
      'I’ll make a bedroom, then a black case in it. Okay?',
    );

    io.hear('yes');
    await _settle(tester);
    expect(io.spoken.last, startsWith('Done.'));

    io.hear('add three rings, a diamond a gemstone and a pearl');
    await _settle(tester);
    expect(io.spoken.last, 'Where do they go?');
    io.hear('the black case');
    await _settle(tester);
    expect(io.spoken.last, 'Added. 3 rings to the black case.');

    // A pause after "and" doesn't end the turn; the rest is added on.
    io.hear('add a watch and');
    await _settle(tester);
    expect(io.listening, isTrue);
    expect(io.spoken.last, 'Added. 3 rings to the black case.');
    io.hear('a bracelet to the black case');
    await _settle(tester);
    expect(io.spoken.last, 'Added. A watch and a bracelet to the black case.');

    io.hear("what's in the black case");
    await _settle(tester);
    expect(io.spoken.last, 'The black case has 5 pieces.');

    io.hear('stop');
    await _settle(tester);
    // Lands on the black case, where the conversation ended.
    expect(find.byKey(voiceModePageKey), findsNothing);
    expect(find.text('Black case'), findsWidgets);
    expect(find.text('Diamond ring'), findsOneWidget);

    await disposeCompassApp(tester, database);
  });

  testWidgets('without speech, typing works', (tester) async {
    final io = _FakeVoiceIO(available: false);
    final database = await pumpCompassAtDomainHome(
      tester,
      overrides: [voiceIOProvider.overrideWith((ref) => io)],
    );
    await tester.tap(find.byKey(voiceModeButtonKey));
    await _settle(tester);
    expect(
      find.text('Speech is off, so type instead'),
      findsOneWidget,
    );
    expect(find.text('No on-device speech here.'), findsOneWidget);
    await tester.enterText(find.byKey(voiceTypeFieldKey), 'what do you see');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await _settle(tester);
    expect(find.textContaining('Nothing here yet'), findsOneWidget);
    await disposeCompassApp(tester, database);
  });
}
