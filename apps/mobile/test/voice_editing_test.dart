import 'dart:convert';
import 'dart:io';

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/container.dart';
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/quick_add/application/quick_add_service.dart';
import 'package:compass/features/voice/domain/voice_assistant.dart';
import 'package:compass/features/voice/domain/voice_editing.dart';
import 'package:compass/features/voice/domain/voice_language.dart';
import 'package:compass/features/voice/domain/voice_style.dart';
import 'package:compass/features/voice/domain/voice_world.dart';
import 'package:flutter_test/flutter_test.dart';

final _t = DateTime.utc(2026);

Map<String, dynamic> _json(String id) =>
    jsonDecode(File('assets/domains/$id/v1.json').readAsStringSync())
        as Map<String, dynamic>;

DomainPack _pack(String id) => DomainPack.fromJson(_json(id));

/// A made-up clothing pack, to show editing needs nothing pack-specific:
/// its details, their order and their questions all come from here.
DomainPack _apparel() {
  final json = _json('jewelry')
    ..['id'] = 'apparel'
    ..['defaultAssetTypeId'] = 'apparel.item'
    ..['assetTypes'] = [
      {'id': 'apparel.item', 'name': 'Clothing', 'moduleId': 'apparel'},
      {'id': 'apparel.shoes', 'name': 'Shoes', 'moduleId': 'apparel'},
    ]
    ..['attributeDefinitions'] = [
      {'id': 'a1', 'key': 'size', 'valueType': 'string'},
      {
        'id': 'a2',
        'key': 'style',
        'valueType': 'string',
        'displayName': 'Style',
      },
      {
        'id': 'a3',
        'key': 'condition',
        'valueType': 'enum',
        'displayName': 'Condition',
        'vocabularyKey': 'apparel.condition',
      },
      {'id': 'a4', 'key': 'color', 'valueType': 'string'},
      {'id': 'a5', 'key': 'sku', 'valueType': 'identifier'},
    ]
    ..['controlledValues'] = [
      for (final (i, label) in ['New', 'Like new', 'Worn', 'Damaged'].indexed)
        {
          'id': 'c$i',
          'vocabularyKey': 'apparel.condition',
          'canonicalKey':
              'apparel.condition.${label.toLowerCase().replaceAll(' ', '_')}',
          'label': label,
        },
    ]
    ..['voice'] = {
      'itemNoun': 'piece',
      'edit': ['size', 'style', 'condition'],
      'ask': {
        'size': {'normal': 'Size', 'slow': 'What size are they'},
        'style': 'Style or name',
      },
    };
  return DomainPack.fromJson(json);
}

class _Closet {
  _Closet(this.pack);

  final DomainPack pack;
  final places = <Location>[];
  final boxes = <Container>[];
  final items = <Asset>[];
  var _id = 0;

  Location place(String name) {
    final l = Location(
      id: 'l${_id++}',
      name: name,
      createdAt: _t,
      updatedAt: _t,
      path: name,
    );
    places.add(l);
    return l;
  }

  Container box(String name, {Location? place}) {
    final c = Container(
      id: 'c${_id++}',
      name: name,
      createdAt: _t,
      updatedAt: _t,
      locationId: place?.id,
    );
    boxes.add(c);
    return c;
  }

  Asset item(String name, {Container? box, String? type, String? notes}) {
    final a = Asset(
      id: 'a${_id++}',
      name: name,
      assetTypeId: type ?? pack.defaultAssetTypeId,
      createdAt: _t,
      updatedAt: _t,
      containerId: box?.id,
      notes: notes,
    );
    items.add(a);
    return a;
  }

  Asset get(String name) => items.firstWhere((a) => a.name == name);

  VoiceWorld world() => VoiceWorld(
    locations: List.of(places),
    containers: List.of(boxes),
    assets: List.of(items),
    pack: pack,
  );

  Future<Result<Asset>> update(String id, Asset Function(Asset) change) async {
    final i = items.indexWhere((a) => a.id == id);
    final changed = change(items[i]);
    items[i] = changed;
    return Result.success(changed);
  }

  VoiceAssistant assistant({VoiceStyle style = VoiceStyle.normal}) =>
      VoiceAssistant(
        world: world,
        add: (_) async => const Result<QuickAddOutcome>.failure(
          Failure.unexpected(message: 'not in these tests'),
        ),
        update: update,
        style: style,
      );
}

/// Tony's red shelf: seven pairs of shoes and a jacket.
_Closet _shoes() {
  final home = _Closet(_apparel());
  final closet = home.place('Closet');
  final shelf = home.box('Red shelf', place: closet);
  for (final name in [
    'Red Nikes',
    'White Vans',
    'Black boots',
    'Loafers',
    'Sandals',
    'Running trainers',
    'Hiking boots',
  ]) {
    home.item(name, box: shelf, type: 'apparel.shoes');
  }
  home.item('Denim jacket', box: shelf);
  return home;
}

void main() {
  group('Tony’s shoe dialogue', () {
    test(
      'update, of what, where are we, which one, then each detail',
      () async {
        final home = _shoes();
        final a = home.assistant()
          ..focus = home.world().findNodes('red shelf').single;

        expect((await a.hear('Update the description')).text, 'Of what?');
        expect(
          (await a.hear('Where are we')).text,
          startsWith('We’re in the red shelf'),
        );
        expect(a.isAsking, isTrue);
        expect(
          (await a.hear('The shoes')).text,
          'You have seven shoes. Which one?',
        );
        expect(
          (await a.hear('The red Nikes')).text,
          'Starting the details. Size?',
        );
        expect(
          (await a.hear('9 and a half')).text,
          'Got it, style or name?',
        );
        expect((await a.hear('Jordans')).text, 'Noted. Condition?');
        expect((await a.hear('Brand new')).text, 'Got it, description?');
        expect(
          (await a.hear(
            'There’s a little scuff on the toe',
          )).text,
          'Okay, anything else?',
        );
        expect((await a.hear('Trim color')).text, 'What’s the trim color?');
        expect((await a.hear('White')).text, 'Got it.');
        expect(
          (await a.hear('Trim color black sorry')).text,
          'Trim color changed to black.',
        );
        expect((await a.hear('That’s it')).text, 'Saved.');
        expect(a.isAsking, isFalse);

        final nikes = home.get('Red Nikes');
        expect(nikes.metadata['size'], '9.5');
        expect(nikes.metadata['style'], 'Jordans');
        expect(nikes.metadata['condition'], 'apparel.condition.new');
        expect(
          nikes.notes,
          "There's a little scuff on the toe.\nTrim color: black",
        );
      },
    );

    test('opened on an item, it starts on that item', () async {
      final home = _shoes();
      final a = VoiceAssistant(
        world: home.world,
        add: (_) async => const Result<QuickAddOutcome>.failure(
          Failure.unexpected(message: 'not in these tests'),
        ),
        update: home.update,
        editing: home.get('Loafers'),
      );
      expect(a.greeting(), 'Starting the details. Size?');
      expect((await a.hear('10')).text, 'Got it, style or name?');
      expect(home.get('Loafers').metadata['size'], '10');
    });

    test('side-talk mid-walk is ignored and the question stays', () async {
      final home = _shoes();
      final a = home.assistant();
      await a.hear('Edit the red nikes');
      expect((await a.hear('yeah I’ll be right there')).ignored, isTrue);
      expect((await a.hear('hold on honey')).ignored, isTrue);
      expect((await a.hear('10')).text, 'Got it, style or name?');
      expect(home.get('Red Nikes').metadata['size'], '10');
    });

    test('“list them” names every match and keeps asking', () async {
      final home = _shoes();
      final a = home.assistant();
      await a.hear('Update the details of the shoes');
      final listed = (await a.hear('list them')).text!;
      expect(listed, contains('Red Nikes'));
      expect(listed, endsWith('Which one?'));
      expect(a.isAsking, isTrue);
      expect(
        (await a.hear('the loafers')).text,
        'Starting the details. Size?',
      );
    });

    test('skip moves on; a correction mid-walk carries on', () async {
      final home = _shoes();
      final a = home.assistant();
      await a.hear('fill in the details for the white vans');
      expect((await a.hear('skip')).text, 'Style or name?');
      expect(
        (await a.hear('size is 11')).text,
        'Size set to 11. Style or name?',
      );
      expect((await a.hear('Old Skool')).text, 'Got it, condition?');
      expect((await a.hear('done')).text, 'Saved.');
      final vans = home.get('White Vans');
      expect(vans.metadata['size'], '11');
      expect(vans.metadata['style'], 'Old Skool');
      expect(vans.metadata.values.containsKey('condition'), isFalse);
    });

    test('“done” ends the details, “stop” still leaves voice mode', () async {
      final home = _shoes();
      final a = home.assistant();
      await a.hear('edit the loafers');
      final done = await a.hear('done');
      expect(done.end, isFalse);
      expect(done.text, 'Saved.');
      await a.hear('edit the loafers');
      expect((await a.hear('stop')).end, isTrue);
    });

    test('“edit it” after describing something edits that', () async {
      final home = _shoes();
      final a = home.assistant();
      await a.hear('what’s the denim jacket');
      expect(
        (await a.hear('update its details')).text,
        'Starting the details. Size?',
      );
    });
  });

  group('reset and too much', () {
    test('“reset” ends a walk at any point, keeping what was saved', () async {
      final home = _shoes();
      final a = home.assistant();
      await a.hear('edit the red nikes');
      await a.hear('10');
      expect(
        (await a.hear('Reset')).text,
        'Okay, starting over. What’s saved stays saved.',
      );
      expect(a.isAsking, isFalse);
      expect(home.get('Red Nikes').metadata['size'], '10');
      // Never taken as a value.
      expect(home.get('Red Nikes').metadata['style'], isNull);
    });

    test(
      '“no no, start over” clears a choice; what follows still runs',
      () async {
        final home = _shoes();
        final a = home.assistant();
        await a.hear('update the shoes');
        expect(a.isAsking, isTrue);
        final reply = await a.hear('no no, start over. Where am I?');
        expect(reply.text, startsWith('Okay, starting over. We’re at the top'));
        expect(a.isAsking, isFalse);
      },
    );

    test('reset wording follows the style', () async {
      final home = _shoes();
      expect(
        (await home.assistant(style: VoiceStyle.fast).hear('reset')).text,
        'Reset.',
      );
      expect(
        (await home.assistant(style: VoiceStyle.slow).hear('start over')).text,
        'Okay, let’s start over. What would you like to do?',
      );
    });

    test('too many commands at once: says so and does none', () async {
      final home = _shoes();
      final a = home.assistant();
      expect(
        (await a.hear(
          'Go to the closet. What do you see. Where are my red nikes. '
          'Update the loafers.',
        )).text,
        'That’s a lot at once. Try one thing at a time.',
      );
      expect(a.focus, isNull);
      expect(a.isAsking, isFalse);
    });

    test('too many things to add at once', () async {
      final home = _shoes();
      final a = home.assistant(style: VoiceStyle.fast);
      expect(
        (await a.hear(
          'add a hat, a scarf, a belt, a tie, a sock, a glove, a cap, '
          'a vest and a coat',
        )).text,
        'Too many. Up to 8 at a time.',
      );
    });

    test('a long rambling turn is too much', () async {
      final home = _shoes();
      final a = home.assistant();
      final ramble = List.filled(45, 'shoe').join(' ');
      expect(
        (await a.hear(ramble)).text,
        'That’s a lot at once. Try one thing at a time.',
      );
    });

    test('a long description mid-walk is fine', () async {
      final home = _shoes();
      final a = home.assistant(style: VoiceStyle.fast);
      await a.hear('edit the loafers');
      await a.hear('skip');
      await a.hear('skip');
      await a.hear('skip');
      final long =
          'The left heel is worn down ${List.filled(40, 'a bit').join(' ')}';
      expect((await a.hear(long)).text, 'Anything else?');
    });
  });

  group('speaking styles', () {
    test('Slow says full sentences', () async {
      final home = _shoes();
      final a = home.assistant(style: VoiceStyle.slow);
      expect(
        (await a.hear('update the description of the red nikes')).text,
        'Okay, let’s fill in the details for the Red Nikes. '
        'What size are they?',
      );
      expect(
        (await a.hear('nine and a half')).text,
        'Okay, the size is 9.5. Style or name?',
      );
      await a.hear('Jordans');
      expect(
        (await a.hear('brand new')).text,
        'Okay, the condition is New. '
        'Anything to note about it, like wear or marks?',
      );
      expect(
        (await a.hear('skip')).text,
        'Okay, skipping that. Anything else you’d like to add?',
      );
      expect(
        (await a.hear('trim color')).text,
        'What’s the trim color?',
      );
      expect(
        (await a.hear('white')).text,
        'Got it, the trim color is white. Anything else you’d like to add?',
      );
      expect(
        (await a.hear('no')).text,
        'All saved for the Red Nikes.',
      );
    });

    test('Fast says only the question', () async {
      final home = _shoes();
      final a = home.assistant(style: VoiceStyle.fast);
      expect((await a.hear('update the red nikes')).text, 'Size?');
      expect((await a.hear('9')).text, 'Style?');
      expect((await a.hear('Jordans')).text, 'Condition?');
      expect((await a.hear('new')).text, 'Description?');
      expect((await a.hear('skip')).text, 'Anything else?');
      expect((await a.hear('trim color')).text, 'Trim color?');
    });

    test('other replies change with the style too', () async {
      final home = _shoes();
      expect(home.assistant(style: VoiceStyle.fast).greeting(), 'Ready.');
      expect(home.assistant().greeting(), 'What are we adding?');
      expect(
        home.assistant(style: VoiceStyle.slow).greeting(),
        startsWith('Hi.'),
      );
    });

    test('style sets the speaking rate and pause', () {
      expect(
        VoiceStyle.fast.speechRate,
        greaterThan(VoiceStyle.slow.speechRate),
      );
      expect(
        VoiceStyle.fast.endOfSpeechPause,
        const Duration(milliseconds: 1800),
      );
      expect(
        VoiceStyle.slow.endOfSpeechPause,
        greaterThan(VoiceStyle.normal.endOfSpeechPause),
      );
      expect(VoiceStyle.fromName('slow'), VoiceStyle.slow);
      expect(VoiceStyle.fromName(null), VoiceStyle.normal);
    });
  });

  group('works for any pack', () {
    test('MTG asks its own details and stores canonical values', () async {
      final home = _Closet(_pack('mtg'));
      final binder = home.box('Binder');
      home.item('Sol Ring', box: binder);
      final a = home.assistant();
      expect(
        (await a.hear('update the details of sol ring')).text,
        'Starting the details. Condition?',
      );
      expect(
        (await a.hear('near mint')).text,
        'Got it, foil or nonfoil?',
      );
      expect((await a.hear('foil')).text, 'Noted. Which set?');
      expect((await a.hear('C21')).text, 'Got it, what language?');
      expect((await a.hear('English')).text, 'Noted. Any wear on the card?');
      expect(
        (await a.hear('There’s a little scuff on the top left corner')).text,
        'Okay, anything else?',
      );
      expect((await a.hear('yeah I’ll be right there')).ignored, isTrue);
      expect(
        (await a.hear('the back has a small crease near the bottom')).text,
        'Got it, noted.',
      );
      expect((await a.hear('no')).text, 'Saved.');
      final card = home.get('Sol Ring');
      expect(card.metadata['condition'], startsWith('mtg.condition.'));
      expect(card.metadata['finish'], 'mtg.finish.foil');
      expect(card.metadata['set'], 'C21');
      expect(card.metadata['language'], 'English');
      expect(
        card.notes,
        "There's a little scuff on the top left corner.\n"
        'The back has a small crease near the bottom.',
      );
    });

    test('Tony’s class ring: jewelry walk ends with a description', () async {
      final home = _Closet(_pack('jewelry'));
      home.item('Class ring', box: home.box('Black case'));
      final a = home.assistant();
      await a.hear('update the class ring');
      for (final said in [
        'ring',
        'Brass',
        'None',
        '10 1/2',
        'Graduation',
        'High school',
      ]) {
        await a.hear(said);
      }
      expect(
        (await a.hear('Moderate')).text,
        'Noted. Any wear, engraving or story?',
      );
      expect(
        (await a.hear('The stone is a little cloudy')).text,
        'Okay, anything else?',
      );
      expect((await a.hear('no')).text, 'Saved.');
      final ring = home.get('Class ring');
      expect(ring.metadata['category'], 'jewelry.category.ring');
      expect(ring.metadata['material'], 'Brass');
      expect(ring.metadata.values.containsKey('gemstone'), isFalse);
      expect(ring.metadata['size'], '10.5');
      expect(ring.metadata['style'], 'Graduation');
      expect(ring.metadata['maker'], 'High school');
      expect(ring.notes, 'The stone is a little cloudy.');
    });

    test('MTG words every question its own way, in every style', () async {
      final home = _Closet(_pack('mtg'));
      home.item('Sol Ring', box: home.box('Binder'));
      final slow = home.assistant(style: VoiceStyle.slow);
      expect(
        (await slow.hear('update sol ring')).text,
        'Okay, let’s fill in the details for the Sol Ring. '
        'What condition is it in, from near mint to damaged?',
      );
      for (final said in ['near mint', 'foil', 'C21']) {
        await slow.hear(said);
      }
      expect(
        (await slow.hear('English')).text,
        'Okay, the language is English. '
        'Any wear on the card, like whitening, scratches or a crease?',
      );
      expect(
        (await slow.hear('a little whitening on the back')).text,
        'Okay, I added that to the description. '
        'Anything else, like a signature or an alter?',
      );
      final fast = home.assistant(style: VoiceStyle.fast);
      expect((await fast.hear('update sol ring')).text, 'Condition?');
    });

    test('jewelry edit list and prompts come from its manifest', () {
      final fields = editFieldsFor(_pack('jewelry'));
      expect(fields.map((f) => f.key), [
        'category',
        'material',
        'gemstone',
        'size',
        'style',
        'maker',
        'condition',
        'notes',
      ]);
      final style = fields.firstWhere((f) => f.key == 'style');
      expect(style.question(VoiceStyle.normal), 'Style or name?');
      expect(
        style.question(VoiceStyle.slow),
        'What style is it, or does it have a name?',
      );
      expect(style.question(VoiceStyle.fast), 'Style?');
    });

    test('a pack without an edit list asks every non-identifier field', () {
      final json = _json('jewelry');
      (json['voice'] as Map<String, dynamic>).remove('edit');
      final fields = editFieldsFor(DomainPack.fromJson(json));
      expect(fields.length, 21); // 20 attributes, then the description
    });
  });

  group('helpers', () {
    test('spoken numbers', () {
      expect(spokenNumberValue('nine and a half'), '9.5');
      expect(spokenNumberValue('10 and a quarter'), '10.25');
      expect(spokenNumberValue('twelve'), '12');
      expect(spokenNumberValue('10 1/2'), '10.5');
      expect(spokenNumberValue('ten and a half'), '10.5');
      expect(spokenNumberValue('10½'), '10.5');
      expect(spokenNumberValue('7 and 3/4'), '7.75');
      expect(spokenNumberValue('Jordans'), 'Jordans');
    });

    test('cleanAnswer drops corrections', () {
      expect(cleanAnswer('black, sorry'), 'black');
      expect(cleanAnswer('actually black'), 'black');
      expect(cleanAnswer('I mean white'), 'white');
    });

    test('field and value', () {
      final fields = allFieldsFor(_apparel());
      final hit = parseFieldAndValue('the size should be 10', fields)!;
      expect(hit.field.key, 'size');
      expect(hit.value, '10');
      expect(parseFieldAndValue('Jordans', fields), isNull);
    });

    test('enum answers match option words', () {
      final pack = _apparel();
      final condition = allFieldsFor(
        pack,
      ).firstWhere((f) => f.key == 'condition');
      expect(
        valueFor(condition, 'brand new', pack)?.stored,
        'apparel.condition.new',
      );
      expect(
        valueFor(condition, 'like new', pack)?.stored,
        'apparel.condition.like_new',
      );
      expect(valueFor(condition, 'scuffed', pack)?.stored, 'scuffed');

      final mtg = _pack('mtg');
      VoiceField mtgField(String key) =>
          allFieldsFor(mtg).firstWhere((f) => f.key == key);
      expect(
        valueFor(mtgField('condition'), 'Moderate', mtg)?.stored,
        'mtg.condition.mp',
      );
      expect(
        valueFor(mtgField('condition'), 'heavy', mtg)?.stored,
        'mtg.condition.hp',
      );
      expect(
        valueFor(mtgField('condition'), 'played', mtg)?.stored,
        'played',
      );
      expect(
        valueFor(mtgField('finish'), 'Non-foil', mtg)?.stored,
        'mtg.finish.nonfoil',
      );
      expect(
        valueFor(mtgField('finish'), 'foil', mtg)?.stored,
        'mtg.finish.foil',
      );
    });

    test('note lines', () {
      var notes = upsertNoteLine(null, 'trim color', 'white');
      expect(notes, 'Trim color: white');
      notes = upsertNoteLine('Bought in Paris\n$notes', 'trim color', 'black');
      expect(notes, 'Bought in Paris\nTrim color: black');
      expect(customDetailsIn(notes), {'trim color': 'black'});
    });

    test('edit requests', () {
      expect(
        parseVoiceIntent('Update the description').kind,
        VoiceIntentKind.editDetails,
      );
      expect(parseVoiceIntent('Update the description').subject, isNull);
      expect(
        parseVoiceIntent('add details to the necklace').subject,
        'necklace',
      );
      expect(parseVoiceIntent('edit it').subject, 'it');
      expect(
        parseVoiceIntent('Update the necklace’s description').subject,
        'necklace',
      );
      expect(
        parseVoiceIntent('update necklace details').subject,
        'necklace',
      );
      expect(
        parseVoiceIntent('Updated description').kind,
        VoiceIntentKind.editDetails,
      );
      expect(
        parseVoiceIntent('add a ring to the black case').kind,
        VoiceIntentKind.add,
      );
    });
  });

  group('new domain packs', () {
    VoiceField fieldOf(DomainPack pack, String key) =>
        editFieldsFor(pack).firstWhere((f) => f.key == key);

    test('brand answers snap to the suggested spelling, kept as text', () {
      final tools = _pack('tools');
      final brand = fieldOf(tools, 'brand');
      expect(valueFor(brand, 'dewalt', tools)?.stored, 'DeWalt');
      expect(valueFor(brand, 'milwaukee', tools)?.spoken, 'Milwaukee');
      expect(valueFor(brand, 'Uncle Joe', tools)?.stored, 'Uncle Joe');
      final clothing = _pack('clothing');
      expect(
        valueFor(fieldOf(clothing, 'brand'), 'levis', clothing)?.stored,
        "Levi's",
      );
    });

    test('each new pack asks its own questions', () {
      for (final id in ['clothing', 'electronics', 'tools']) {
        final pack = _pack(id);
        final fields = editFieldsFor(pack);
        expect(fields.first.key, 'category', reason: id);
        expect(fields.any((f) => f.key == 'notes'), isTrue, reason: id);
        expect(pack.voice.askPrompts['more'], isNotNull, reason: id);
      }
      final electronics = _pack('electronics');
      expect(
        valueFor(fieldOf(electronics, 'status'), 'lent out', electronics)
            ?.stored,
        'electronics.status.lent_out',
      );
    });
  });
}
