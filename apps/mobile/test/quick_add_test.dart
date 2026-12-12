import 'dart:convert';
import 'dart:io';

import 'package:compass/core/domain/entities/container.dart';
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/quick_add/domain/quick_add_suggestions.dart';
import 'package:flutter_test/flutter_test.dart';

final _t = DateTime.utc(2026);

/// The bundled pack's voice section, so tiles come from the manifest.
DomainPackVoice _packVoice(String id) => DomainPack.fromJson(
  jsonDecode(File('assets/domains/$id/v1.json').readAsStringSync())
      as Map<String, dynamic>,
).voice;

Location _place(String id, String name, {String? parent, String? path}) =>
    Location(
      id: id,
      name: name,
      createdAt: _t,
      updatedAt: _t,
      parentLocationId: parent,
      path: path ?? name,
    );

Container _box(String id, String name, {String? place, String? parent}) =>
    Container(
      id: id,
      name: name,
      createdAt: _t,
      updatedAt: _t,
      locationId: place,
      parentContainerId: parent,
    );

void main() {
  group('parseQuickAdd', () {
    test('make … in … in … is a container with a chain', () {
      final c = parseQuickAdd('make a blue box in the shelf in my kitchen')!;
      expect(c.kind, QuickAddKind.container);
      expect(c.name, 'Blue box');
      expect(c.targets, ['Shelf', 'Kitchen']);
    });

    test('add … to … is an item', () {
      final c = parseQuickAdd('add my graduation ring to the red crate')!;
      expect(c.kind, QuickAddKind.item);
      expect(c.name, 'Graduation ring');
      expect(c.targets, ['Red crate']);
    });

    test('bare add has no targets', () {
      final c = parseQuickAdd('add my graduation ring')!;
      expect(c.targets, isEmpty);
      expect(c.hasVerb, isTrue);
    });

    test('quantity, quotes and named places', () {
      expect(parseQuickAdd('add 3 sleeves to binder')!.quantity, 3);
      final quoted = parseQuickAdd('add "salt in a jar" to pantry')!;
      expect(quoted.name, 'Salt in a jar');
      expect(quoted.targets, ['Pantry']);
      final place = parseQuickAdd('make a place called garage')!;
      expect(place.kind, QuickAddKind.place);
      expect(place.name, 'Garage');
    });

    test('lists become several items', () {
      List<String> names(String text) =>
          parseQuickAdd(text)!.entries.map((e) => e.name).toList();
      expect(names('add a bracelet a ring and a pendant'), [
        'Bracelet',
        'Ring',
        'Pendant',
      ]);
      expect(names('add a bracelet, ring and pendant to the drawer'), [
        'Bracelet',
        'Ring',
        'Pendant',
      ]);
      final counted = parseQuickAdd('add 2 rings and a watch')!;
      expect(counted.entries.first.quantity, 2);
      expect(counted.entries.last.name, 'Watch');
      expect(names('make a box, a bin and a crate in the garage'), [
        'Box',
        'Bin',
        'Crate',
      ]);
    });

    test('a shared noun spreads over a list of kinds', () {
      List<String> names(String text) =>
          parseQuickAdd(text)!.entries.map((e) => e.name).toList();
      const want = ['Jasper pendant', 'Onyx pendant', 'Carbuncle pendant'];
      expect(names('add 3 pendants: jasper, onyx and carbuncle'), want);
      expect(names('add pendants: jasper, onyx, carbuncle'), want);
      expect(names('add jasper, onyx and carbuncle pendants'), want);
      final c = parseQuickAdd(
        'add 3 pendants: jasper, onyx and carbuncle to the drawer',
      )!;
      expect(c.entries.every((e) => e.quantity == 1), isTrue);
      expect(c.targets, ['Drawer']);
      // Ordinary lists are left alone.
      expect(names('add keys, wallet and phone'), ['Keys', 'Wallet', 'Phone']);
      expect(names('add a bracelet, a ring and 2 pendants'), [
        'Bracelet',
        'Ring',
        'Pendants',
      ]);
    });

    test('names with "and" or "of a" stay whole', () {
      expect(parseQuickAdd('add sword of fire and ice')!.entries, hasLength(1));
      expect(parseQuickAdd('add ring of a king')!.entries, hasLength(1));
      expect(
        parseQuickAdd('add "salt and pepper" and a jar')!.entries.first.name,
        'Salt and pepper',
      );
    });

    test('trailing preposition is noted, not a target', () {
      final c = parseQuickAdd('add my ring to')!;
      expect(c.targets, isEmpty);
      expect(c.endsWithPreposition, isTrue);
      expect(parseQuickAdd('add my'), isNull);
      expect(parseQuickAdd(''), isNull);
    });
  });

  group('QuickAddResolver', () {
    final kitchen = _place('k', 'Kitchen');
    final bedroom = _place('b', 'Bedroom');
    final shelf = _place('s', 'Shelf', parent: 'k', path: 'Kitchen / Shelf');
    final crateA = _box('c1', 'Red crate', place: 'k');
    final crateB = _box('c2', 'Red crate', place: 'b');
    final jewelryBox = _box('j', 'Jewelry box', place: 'b');

    QuickAddPlan plan(
      String text, {
      List<Location> places = const [],
      List<Container> boxes = const [],
      QuickAddScope scope = const QuickAddScope.home(),
      Map<int, String> pins = const {},
    }) {
      return QuickAddResolver(
        locations: places,
        containers: boxes,
      ).resolve(parseQuickAdd(text)!, scope: scope, pins: pins);
    }

    test('creates the place when nothing exists', () {
      final p = plan('make a blue box in my kitchen');
      expect(p.canRun, isTrue);
      expect(p.steps.single.status, QuickAddStepStatus.create);
      expect(p.steps.single.kind, QuickAddNodeKind.place);
      expect(p.newParents, 1);
    });

    test('reuses an existing place and creates a missing shelf', () {
      final p = plan(
        'make a blue box in the shelf in my kitchen',
        places: [kitchen],
      );
      expect(p.steps.map((s) => s.status), [
        QuickAddStepStatus.existing,
        QuickAddStepStatus.create,
      ]);
      expect(p.steps.last.kind, QuickAddNodeKind.place);
    });

    test('finds an existing nested shelf by typo', () {
      final p = plan(
        'make a blue box in the shelfs in my kitchn',
        places: [kitchen, shelf],
      );
      expect(
        p.steps.every((s) => s.status == QuickAddStepStatus.existing),
        isTrue,
      );
      expect(p.target.node!.id, 's');
    });

    test('two matches ask for a pick, and a pin settles it', () {
      final p = plan(
        'add my graduation ring to the red crate',
        places: [kitchen, bedroom],
        boxes: [crateA, crateB],
      );
      expect(p.needsChoice, isTrue);
      expect(p.steps.single.candidates, hasLength(2));

      final pinned = plan(
        'add my graduation ring to the red crate',
        places: [kitchen, bedroom],
        boxes: [crateA, crateB],
        pins: {0: 'container:c2'},
      );
      expect(pinned.needsChoice, isFalse);
      expect(pinned.target.node!.id, 'c2');
    });

    test('three drawers: ask, unless the sentence says which', () {
      final garage = _place('g', 'Garage');
      final drawers = [
        _box('d1', 'Drawer', place: 'b'),
        _box('dr', 'Dresser', place: 'b'),
        _box('d2', 'Drawer', parent: 'dr'),
        _box('d3', 'Drawer', place: 'g'),
      ];
      final ask = plan(
        'add a ring to the drawer',
        places: [bedroom, garage],
        boxes: drawers,
      );
      expect(ask.steps.single.candidates, hasLength(3));
      final direct = plan(
        'add a ring to the drawer in the garage',
        places: [bedroom, garage],
        boxes: drawers,
      );
      expect(direct.needsChoice, isFalse);
      expect(direct.target.node!.id, 'd3');
      final dresser = plan(
        'add a ring to the drawer in the dresser',
        places: [bedroom, garage],
        boxes: drawers,
      );
      expect(dresser.target.node!.id, 'd2');
    });

    test('the current page breaks a tie', () {
      final p = plan(
        'add my ring to the red crate',
        places: [kitchen, bedroom],
        boxes: [crateA, crateB],
        scope: const QuickAddScope(locationId: 'b'),
      );
      expect(p.needsChoice, isFalse);
      expect(p.target.node!.id, 'c2');
    });

    test('a partial name finds the one container', () {
      final p = plan(
        'add my ring to the jewelry',
        places: [bedroom],
        boxes: [jewelryBox],
      );
      expect(p.target.node!.id, 'j');
    });

    test('bare add lands in the current container', () {
      final p = plan(
        'add my graduation ring',
        places: [bedroom],
        boxes: [jewelryBox],
        scope: const QuickAddScope(containerId: 'j'),
      );
      expect(p.canRun, isTrue);
      expect(p.steps, isEmpty);
      expect(p.target.node!.id, 'j');
    });

    test('bare add at home asks where', () {
      expect(plan('add my graduation ring').problem, isNotNull);
    });

    test('a missing crate at home asks where it is', () {
      expect(plan('add my ring to the red crate').problem, isNotNull);
    });

    test('a new crate for an item is a container', () {
      final p = plan(
        'add my ring to the red crate in the bedroom',
        places: [bedroom],
      );
      expect(p.steps.last.status, QuickAddStepStatus.create);
      expect(p.steps.last.kind, QuickAddNodeKind.container);
    });

    test('an existing container with that name is opened instead', () {
      final p = plan(
        'make a red crate in the kitchen',
        places: [kitchen],
        boxes: [crateA],
      );
      expect(p.existingSubject?.id, 'c1');
    });

    test('an MTG card into a new chest in an existing bedroom', () {
      final c = parseQuickAdd(
        'add this tarmogoyf to the red chest in my bedroom',
      )!;
      expect(c.kind, QuickAddKind.item);
      expect(c.name, 'Tarmogoyf');
      expect(c.targets, ['Red chest', 'Bedroom']);
      final p = plan(
        'add this tarmogoyf to the red chest in my bedroom',
        places: [bedroom],
      );
      expect(p.canRun, isTrue);
      expect(p.steps.first.status, QuickAddStepStatus.existing);
      expect(p.steps.last.status, QuickAddStepStatus.create);
      expect(p.steps.last.kind, QuickAddNodeKind.container);
    });

    test('things in a container can only be containers', () {
      final p = plan(
        'make a pouch in the tray in my jewelry box',
        places: [bedroom],
        boxes: [jewelryBox],
      );
      expect(p.steps.last.kind, QuickAddNodeKind.container);
    });
  });

  group('quickAddSuggestions', () {
    test('starts with verbs', () {
      final chips = quickAddSuggestions('', voice: _packVoice('jewelry'));
      expect(chips.map((c) => c.result), contains('make a '));
      expect(chips.map((c) => c.label), contains('add my necklace to…'));
    });

    test('offers names after a preposition and replaces a partial', () {
      final names = ['Red crate', 'Kitchen'];
      final after = quickAddSuggestions('add my ring to ', names: names);
      expect(after.first.result, 'add my ring to the Red crate ');
      final partial = quickAddSuggestions(
        'add my ring to the ki',
        names: names,
      );
      expect(partial.single.result, 'add my ring to the Kitchen ');
    });

    test('MTG starters say "this" and suggest card names', () {
      final chips = quickAddSuggestions('', voice: _packVoice('mtg'));
      expect(chips.map((c) => c.label), contains('add this Sol Ring to…'));
      final nouns = quickAddSuggestions(
        'add this ',
        voice: _packVoice('mtg'),
      );
      expect(nouns.first.result, 'add this Sol Ring ');
    });

    test('offers linking words after a name', () {
      final chips = quickAddSuggestions('add my ring ');
      expect(chips.map((c) => c.label), ['to…', 'in…']);
    });
  });
}
