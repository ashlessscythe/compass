import 'package:compass/features/voice/application/voice_io.dart';
import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Keep voice on this phone', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('is on by default; iOS holds listening to the device', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(voiceOnDeviceOnlyProvider), isTrue);
      final io = container.read(voiceIOProvider);
      expect(io, isA<PlatformVoiceIO>());
      expect(io.onDeviceOnly, isTrue);
    });

    test('Android types only until the setting is turned off', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final sub = container.listen(voiceIOProvider, (_, _) {});
      expect(sub.read(), isA<SilentVoiceIO>());
      expect(
        sub.read().unavailableReason,
        contains('Keep voice on this phone'),
      );

      await container
          .read(voiceOnDeviceOnlyProvider.notifier)
          .setOnDeviceOnly(false);
      final io = container.read(voiceIOProvider);
      expect(io, isA<PlatformVoiceIO>());
      expect(io.onDeviceOnly, isFalse);
      expect(
        (await SharedPreferences.getInstance()).getBool('voice.on_device_only'),
        isFalse,
      );
    });
  });

  group('Saved voice settings from the first frame', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'voice.on_device_only': false,
        'voice.cloud_voice': 'helena',
      });
    });
    tearDown(() {
      resetVoicePrefsPreload();
      debugDefaultTargetPlatformOverride = null;
    });

    test('the first voice session already has the cloud voice', () async {
      // Two sessions (the phone's Ava, then Helena) talked over each other
      // when settings loaded after voice mode opened.
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await preloadVoicePrefs();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final built = <VoiceIO>[];
      container.listen(
        voiceIOProvider,
        (_, io) => built.add(io),
        fireImmediately: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(built, hasLength(1), reason: 'no second session');
      final io = built.single as PlatformVoiceIO;
      expect(io.onDeviceOnly, isFalse);
      expect(io.cloudSpeaker?.voice, 'helena');
    });
  });

  group('TranscriptJoiner', () {
    test('words still being heard are not doubled', () {
      String last(List<String> partials) {
        final j = TranscriptJoiner();
        var out = '';
        for (final p in partials) {
          out = j.add(p);
        }
        return out;
      }

      expect(last(['Un', 'Unk', 'Unknown']), 'Unknown');
      expect(last(['No', 'Non-', 'Non-foil']), 'Non-foil');
      expect(last(['Mode', 'Moderate']), 'Moderate');
      expect(last(['Bra', 'Bras', 'Brass']), 'Brass');
      expect(last(['10 and a', '10 1/2']), '10 1/2');
      expect(
        last([
          'There is',
          'There a',
          "There's a little scuff on the top left corner",
        ]),
        "There's a little scuff on the top left corner",
      );
    });

    test('revisions of the same words replace each other', () {
      final j = TranscriptJoiner();
      expect(j.add('add three'), 'add three');
      expect(j.add('add three rings'), 'add three rings');
      expect(j.add('Add three rings, a diamond'), 'Add three rings, a diamond');
    });

    test(
      'a transcript that starts over after a pause keeps the first part',
      () {
        final j = TranscriptJoiner();
        j
          ..add("Let's add three rings")
          ..add("Let's add three rings,");
        expect(
          j.add('a diamond a gemstone'),
          "Let's add three rings, a diamond a gemstone",
        );
        expect(
          j.add('a diamond, a gemstone and a pearl.'),
          "Let's add three rings, a diamond, a gemstone and a pearl.",
        );
      },
    );

    test('an empty update keeps what was heard', () {
      final j = TranscriptJoiner()..add('go to the bedroom');
      expect(j.add(''), 'go to the bedroom');
    });
  });
}
