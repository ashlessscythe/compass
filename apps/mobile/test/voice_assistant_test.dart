import 'dart:convert';
import 'dart:io';

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/container.dart';
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/core/domain/entities/metadata.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/quick_add/application/quick_add_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/voice/domain/voice_assistant.dart';
import 'package:compass/features/voice/domain/voice_language.dart';
import 'package:compass/features/voice/domain/voice_world.dart';
import 'package:flutter_test/flutter_test.dart';

final _t = DateTime.utc(2026);

DomainPack _pack(String id) => DomainPack.fromJson(
  jsonDecode(File('assets/domains/$id/v1.json').readAsStringSync())
      as Map<String, dynamic>,
);

/// An in-memory home: places, containers and items, plus a runner that adds
/// the way the quick add service would (enough for these tests).
class _Home {
  _Home({this.pack});

  final DomainPack? pack;
  final places = <Location>[];
  final boxes = <Container>[];
  final items = <Asset>[];
  var _id = 0;

  Location place(String name, {Location? parent}) {
    final l = Location(
      id: 'l${_id++}',
      name: name,
      createdAt: _t,
      updatedAt: _t,
      parentLocationId: parent?.id,
      path: parent == null ? name : '${parent.path} / $name',
    );
    places.add(l);
    return l;
  }

  Container box(String name, {Location? place, Container? parent}) {
    final c = Container(
      id: 'c${_id++}',
      name: name,
      createdAt: _t,
      updatedAt: _t,
      locationId: place?.id,
      parentContainerId: parent?.id,
    );
    boxes.add(c);
    return c;
  }

  Asset item(
    String name, {
    Container? box,
    Location? place,
    int quantity = 1,
    Map<String, dynamic> values = const {},
    String? notes,
  }) {
    final a = Asset(
      id: 'a${_id++}',
      name: name,
      assetTypeId: pack?.defaultAssetTypeId ?? 'asset-type-item',
      createdAt: _t,
      updatedAt: _t,
      containerId: box?.id,
      locationId: place?.id,
      quantity: quantity,
      notes: notes,
      metadata: Metadata(values: values),
    );
    items.add(a);
    return a;
  }

  VoiceWorld world() => VoiceWorld(
    locations: List.of(places),
    containers: List.of(boxes),
    assets: List.of(items),
    pack: pack,
  );

  final ran = <QuickAddPlan>[];

  Future<Result<QuickAddOutcome>> run(QuickAddPlan plan) async {
    ran.add(plan);
    var parentKind = plan.anchor?.kind;
    var parentId = plan.anchor?.id;
    var parentName = plan.anchor?.name;
    for (final step in plan.steps) {
      if (step.status == QuickAddStepStatus.existing) {
        parentKind = step.node!.kind;
        parentId = step.node!.id;
        parentName = step.node!.name;
        continue;
      }
      final made = box(
        step.name,
        place: parentKind == QuickAddNodeKind.place
            ? places.firstWhere((p) => p.id == parentId)
            : null,
        parent: parentKind == QuickAddNodeKind.container
            ? boxes.firstWhere((b) => b.id == parentId)
            : null,
      );
      parentKind = QuickAddNodeKind.container;
      parentId = made.id;
      parentName = made.name;
    }
    if (plan.command.kind == QuickAddKind.container) {
      final made = box(
        plan.command.name,
        place: parentKind == QuickAddNodeKind.place
            ? places.firstWhere((p) => p.id == parentId)
            : null,
      );
      return Result.success(
        QuickAddOutcome(
          kind: QuickAddKind.container,
          id: made.id,
          name: made.name,
          created: 1,
          whereLabel: parentName,
        ),
      );
    }
    final made = <Asset>[];
    for (final e in plan.command.entries) {
      made.add(
        item(
          e.name,
          quantity: e.quantity,
          box: parentKind == QuickAddNodeKind.container
              ? boxes.firstWhere((b) => b.id == parentId)
              : null,
          place: parentKind == QuickAddNodeKind.place
              ? places.firstWhere((p) => p.id == parentId)
              : null,
        ),
      );
    }
    return Result.success(
      QuickAddOutcome(
        kind: plan.command.kind,
        id: made.first.id,
        name: made.first.name,
        names: [for (final a in made) a.name],
        created: made.length,
        whereLabel: parentName,
        whereKind: parentKind,
        whereId: parentId,
        assets: made,
      ),
    );
  }

  VoiceAssistant assistant() => VoiceAssistant(world: world, add: run);
}

void main() {
  group('Tony’s conversation', () {
    test('add, where, which one, go, look, what’s in, describe', () async {
      final home = _Home(pack: _pack('jewelry'));
      final garage = home.place('Garage');
      final bedroom = home.place('Bedroom');
      home
        ..box('Shelf', place: bedroom)
        ..box('Closet', place: bedroom)
        ..box('Black case', place: garage);
      final blackCase = home.box('Black case', place: bedroom);
      home
        ..item('Opal pendant', box: blackCase)
        ..item('Jade pendant', box: blackCase)
        ..item('Onyx pendant', box: blackCase)
        ..item(
          'Necklace',
          box: blackCase,
          values: {
            'material': 'jewelry.material.gold_14k',
            'gemstone': 'Sapphire',
          },
          notes: 'From grandma',
        );
      final voice = home.assistant();

      expect(voice.greeting(), 'What are we adding?');

      var r = await voice.hear(
        "Let's add three rings, a diamond a gemstone and a pearl",
      );
      expect(r.text, 'Where do they go?');

      r = await voice.hear('The black case.');
      expect(
        r.text,
        'You have two black cases: garage and bedroom. Which one?',
      );

      r = await voice.hear('Bedroom.');
      expect(r.text, startsWith('Added.'));
      expect(r.text, contains('3 rings'));
      expect(
        home.items.where((a) => a.containerId == blackCase.id),
        hasLength(7),
      );
      expect(
        home.items.map((a) => a.name),
        containsAll(['Diamond ring', 'Gemstone ring', 'Pearl ring']),
      );

      r = await voice.hear('Go to the bedroom. What do you see?');
      expect(
        r.text,
        'Okay, in the bedroom. I see a black case, a closet and a shelf.',
      );

      // More than three things: just the count, then the breakdown.
      r = await voice.hear("What's in the black case?");
      expect(r.text, 'The black case has 7 pieces.');
      expect((await voice.hear('hang on, babe')).ignored, isTrue);
      r = await voice.hear('More details.');
      expect(r.text, 'You have 3 pendants, 3 rings and a necklace.');

      r = await voice.hear("What's the necklace?");
      expect(r.text, contains('Necklace.'));
      expect(r.text, contains('gemstone Sapphire'));
      expect(r.text, contains('in the black case in the bedroom'));
      expect(r.text, contains('From grandma'));
    });
  });

  group('side-talk is ignored', () {
    test('a half-yes does not confirm, the question stays open', () async {
      final home = _Home();
      home.place('Bedroom');
      final voice = home.assistant();

      var r = await voice.hear('make a red crate in the bedroom');
      expect(r.text, 'Make a red crate in the bedroom?');

      r = await voice.hear("yeah I'll be right there");
      expect(r.ignored, isTrue);
      expect(home.boxes, isEmpty);
      expect(voice.isAsking, isTrue);

      r = await voice.hear('yes');
      expect(r.text, startsWith('Done.'));
      expect(home.boxes.single.name, 'Red crate');
    });

    test('chatter while asked "where" does not add anything', () async {
      final home = _Home();
      final bedroom = home.place('Bedroom');
      home.box('Black case', place: bedroom);
      final voice = home.assistant();

      expect((await voice.hear('add a ring')).text, 'Where?');
      expect((await voice.hear('hold on honey')).ignored, isTrue);
      expect((await voice.hear('what time is dinner')).ignored, isTrue);
      expect(home.items, isEmpty);
      final r = await voice.hear('in the black case');
      expect(r.text, 'Added. A ring to the black case.');
    });

    test('random talk stays quiet until three misses in a row', () async {
      final voice = _Home().assistant();
      expect((await voice.hear('yeah I’ll be right there')).ignored, isTrue);
      expect((await voice.hear('put that down')).ignored, isTrue);
      final third = await voice.hear('what’s up');
      expect(third.ignored, isFalse);
      expect(third.text, contains('didn’t catch'));
    });

    test('a new command replaces an open question', () async {
      final home = _Home();
      final bedroom = home.place('Bedroom');
      home.box('Shelf', place: bedroom);
      final voice = home.assistant();
      await voice.hear('add a ring');
      final r = await voice.hear('go to the bedroom');
      expect(r.text, 'Okay, in the bedroom.');
      expect(voice.isAsking, isFalse);
    });
  });

  group('looking things up', () {
    test('three or fewer are named outright', () async {
      final home = _Home(pack: _pack('jewelry'));
      final den = home.place('Den');
      final tray = home.box('Tray', place: den);
      home
        ..item('Gold ring', box: tray)
        ..item('Silver ring', box: tray)
        ..item('Watch', box: tray);
      final voice = home.assistant();
      final r = await voice.hear("what's in the tray");
      expect(r.text, 'You have 2 rings and a watch.');
      expect(voice.isAsking, isFalse);
    });

    test('where is, go back, MTG lists by name', () async {
      final home = _Home(pack: _pack('mtg'));
      final office = home.place('Office');
      final binder = home.box('Binder', place: office);
      home
        ..item('Sol Ring', box: binder)
        ..item('Lightning Bolt', box: binder, quantity: 4)
        ..item('Counterspell', box: binder);
      final voice = home.assistant();

      var r = await voice.hear("what's in the binder");
      expect(r.text, 'The binder has 6 cards.');
      r = await voice.hear('break it down');
      expect(r.text, 'You have 4 Lightning Bolts, Sol Ring and Counterspell.');
      r = await voice.hear("where's my sol ring");
      expect(r.text, 'Sol Ring is in the binder in the office.');
      r = await voice.hear('go back');
      expect(r.text, 'Okay, back in the office.');
      r = await voice.hear('where am i');
      expect(r.text, 'We’re in the office.');
    });

    test('ordinal and path answers pick among same names', () async {
      final home = _Home();
      final garage = home.place('Garage');
      final bedroom = home.place('Bedroom');
      home
        ..box('Drawer', place: garage)
        ..box('Drawer', place: bedroom);
      final voice = home.assistant();
      var r = await voice.hear('go to the drawer');
      expect(r.text, contains('Which one?'));
      r = await voice.hear('the one in the garage');
      expect(r.text, 'Okay, in the drawer.');
      expect(voice.focus!.path, contains('Garage'));
    });
  });

  group('parseVoiceIntent', () {
    test('reads the phrasings', () {
      expect(parseVoiceIntent('go to the bedroom').subject, 'bedroom');
      expect(
        parseVoiceIntent("what's in the black case").kind,
        VoiceIntentKind.whatsIn,
      );
      expect(
        parseVoiceIntent('open the black case').kind,
        VoiceIntentKind.whatsIn,
      );
      expect(
        parseVoiceIntent("what's the necklace").kind,
        VoiceIntentKind.describe,
      );
      expect(
        parseVoiceIntent('where did I put my watch').subject,
        'watch',
      );
      expect(
        parseVoiceIntent('can you add a ring please').kind,
        VoiceIntentKind.add,
      );
      expect(
        parseVoiceIntent('put it over there').kind,
        VoiceIntentKind.unknown,
      );
      expect(parseVoiceIntent("what's going on").kind, VoiceIntentKind.unknown);
    });

    test('number words start entries but stay inside names', () {
      expect(
        cleanVoiceText('add three rings and two pendants'),
        'add 3 rings and 2 pendants',
      );
      expect(
        cleanVoiceText('add Ring of Three Wishes'),
        'add Ring of Three Wishes',
      );
    });

    test('a hanging word means the sentence goes on', () {
      expect(looksUnfinished('add a ring and'), isTrue);
      expect(looksUnfinished('put it in the'), isTrue);
      expect(looksUnfinished('add three rings,'), isTrue);
      expect(looksUnfinished('add a ring to the black case'), isFalse);
      expect(looksUnfinished('what do you see?'), isFalse);
    });

    test('splits run-on questions', () {
      expect(
        splitVoiceSentences('go to the bedroom what do you see'),
        ['go to the bedroom', 'what do you see'],
      );
    });

    test('spoken shared noun spreads over kinds', () {
      final c = spreadSpokenNoun(
        parseQuickAdd('add 3 rings a diamond a gemstone and a pearl')!,
      );
      expect(c.entries.map((e) => e.name), [
        'Diamond ring',
        'Gemstone ring',
        'Pearl ring',
      ]);
      // A real list is left alone.
      final list = spreadSpokenNoun(
        parseQuickAdd('add 2 rings, a watch and a bracelet chain')!,
      );
      expect(list.entries, hasLength(3));
    });
  });
}
