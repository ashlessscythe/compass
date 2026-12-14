import 'dart:convert';
import 'dart:io';

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/container.dart';
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/voice/application/voice_voices.dart';
import 'package:compass/features/voice/domain/voice_vocabulary.dart';
import 'package:compass/features/voice/domain/voice_world.dart';
import 'package:flutter_test/flutter_test.dart';

DomainPack _pack(String id) => DomainPack.fromJson(
  jsonDecode(File('assets/domains/$id/v1.json').readAsStringSync())
      as Map<String, dynamic>,
);

void main() {
  group('voiceHints', () {
    VoiceWorld world({int items = 3, DomainPack? pack}) {
      final t = DateTime.utc(2026);
      final garage = Location(
        id: 'l1',
        name: 'Garage',
        createdAt: t,
        updatedAt: t,
        path: 'Garage',
      );
      final armoire = Container(
        id: 'c1',
        name: 'Jewelry armoire',
        createdAt: t,
        updatedAt: t,
        locationId: garage.id,
      );
      return VoiceWorld(
        locations: [garage],
        containers: [armoire],
        assets: [
          for (var i = 0; i < items; i++)
            Asset(
              id: 'a$i',
              name: 'Thing $i',
              assetTypeId: pack?.defaultAssetTypeId ?? 'x',
              createdAt: t,
              updatedAt: t.add(Duration(minutes: i)),
              containerId: armoire.id,
            ),
        ],
        pack: pack,
      );
    }

    test('puts your places and containers first, then pack words', () {
      final hints = voiceHints(world(pack: _pack('mtg')));
      expect(hints.take(2), ['Jewelry armoire', 'Garage']);
      expect(hints, contains('Near Mint'));
      expect(hints, contains('card'));
    });

    test('names the newest things first and stays within the cap', () {
      final hints = voiceHints(world(items: 300, pack: _pack('jewelry')));
      expect(hints.length, 100);
      expect(hints, contains('Thing 299'));
      expect(hints, isNot(contains('Thing 0')));
    });

    test('has no duplicates, even across case', () {
      final hints = voiceHints(world(items: 0));
      expect(
        hints.map((h) => h.toLowerCase()).toSet().length,
        hints.length,
      );
    });

    test('works for every bundled pack', () {
      for (final id in ['mtg', 'jewelry', 'clothing', 'electronics', 'tools']) {
        final hints = voiceHints(world(pack: _pack(id)));
        expect(hints, isNotEmpty, reason: id);
        expect(hints.every((h) => h.length >= 2 && h.length <= 60), isTrue);
      }
    });
  });

  group('system voices', () {
    final raw = [
      {
        'name': 'Samantha',
        'locale': 'en-US',
        'quality': 'default',
        'identifier': 'com.apple.voice.compact.en-US.Samantha',
      },
      {
        'name': 'Ava',
        'locale': 'en-US',
        'quality': 'premium',
        'identifier': 'com.apple.voice.premium.en-US.Ava',
      },
      {
        'name': 'Serena',
        'locale': 'en-GB',
        'quality': 'premium',
        'identifier': 'com.apple.voice.premium.en-GB.Serena',
      },
      {
        'name': 'Evan',
        'locale': 'en-US',
        'quality': 'enhanced',
        'identifier': 'com.apple.voice.enhanced.en-US.Evan',
      },
      {
        'name': 'Bubbles',
        'locale': 'en-US',
        'quality': 'default',
        'identifier': 'com.apple.speech.synthesis.voice.Bubbles',
      },
      {
        'name': 'Eddy',
        'locale': 'en-US',
        'quality': 'default',
        'identifier': 'com.apple.eloquence.en-US.Eddy',
      },
      {
        'name': 'Thomas',
        'locale': 'fr-FR',
        'quality': 'enhanced',
        'identifier': 'com.apple.voice.enhanced.fr-FR.Thomas',
      },
    ];

    test('drops novelty and Eloquence voices', () {
      final names = parseSystemVoices(raw).map((v) => v.name);
      expect(names, isNot(contains('Bubbles')));
      expect(names, isNot(contains('Eddy')));
      expect(names, contains('Ava'));
    });

    test('lists the language best first, own region first', () {
      final list = voicesFor(parseSystemVoices(raw), 'en-US');
      expect(list.map((v) => v.name), ['Ava', 'Serena', 'Evan', 'Samantha']);
    });

    test('picks the best Enhanced or Premium voice by default', () {
      final voices = parseSystemVoices(raw);
      expect(pickVoice(voices, 'en-US')?.name, 'Ava');
      expect(pickVoice(voices, 'en-GB')?.name, 'Serena');
      expect(pickVoice(voices, 'fr-FR')?.name, 'Thomas');
    });

    test('keeps the default voice when nothing better is installed', () {
      final voices = parseSystemVoices(raw.take(1).toList());
      expect(pickVoice(voices, 'en-US'), isNull);
    });

    test('uses the voice picked in Settings while it is installed', () {
      final voices = parseSystemVoices(raw);
      expect(
        pickVoice(
          voices,
          'en-US',
          chosenId: 'com.apple.voice.compact.en-US.Samantha',
        )?.name,
        'Samantha',
      );
      expect(pickVoice(voices, 'en-US', chosenId: 'gone')?.name, 'Ava');
    });

    test('reads Android voices and skips ones that need the network', () {
      final voices = parseSystemVoices([
        {
          'name': 'en-us-x-iol-local',
          'locale': 'en-US',
          'quality': 'very high',
          'network_required': '0',
        },
        {
          'name': 'en-us-x-iol-network',
          'locale': 'en-US',
          'quality': 'very high',
          'network_required': '1',
        },
      ]);
      expect(voices.single.name, 'en-us-x-iol-local');
      expect(voices.single.quality, SystemVoiceQuality.premium);
      expect(voices.single.id, 'en-us-x-iol-local');
    });
  });
}
