import 'dart:convert';
import 'dart:io';

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/container.dart';
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assist/application/assist_backends.dart';
import 'package:compass/features/assist/application/assist_metrics.dart';
import 'package:compass/features/assist/application/assist_service.dart';
import 'package:compass/features/assist/domain/assist_command.dart';
import 'package:compass/features/assist/domain/assist_fallback.dart';
import 'package:compass/features/assist/domain/assist_prompt.dart';
import 'package:compass/features/assist/domain/assist_request.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/quick_add/application/quick_add_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/voice/domain/voice_assistant.dart';
import 'package:compass/features/voice/domain/voice_language.dart';
import 'package:compass/features/voice/domain/voice_phrasing.dart';
import 'package:compass/features/voice/domain/voice_world.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _t = DateTime.utc(2026);

/// Lets the counts the service writes in the background land.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

DomainPack _pack(String id) => DomainPack.fromJson(
  jsonDecode(File('assets/domains/$id/v1.json').readAsStringSync())
      as Map<String, dynamic>,
);

/// A model that answers with whatever the test queued, and counts.
class _FakeFallback implements AssistFallback {
  final answers = <AssistResult>[];
  final asked = <AssistRequest>[];
  var handled = 0;
  var missed = 0;
  var gated = 0;
  final confirms = <bool>[];

  @override
  Future<AssistResult> interpret(AssistRequest request) async {
    asked.add(request);
    return answers.isEmpty ? AssistResult.nothing : answers.removeAt(0);
  }

  @override
  void noteTurn({required bool handled}) =>
      handled ? this.handled++ : missed++;

  @override
  void noteGated() => gated++;

  @override
  void noteConfirm({required bool yes}) => confirms.add(yes);
}

class _Home {
  _Home({this.pack});

  final DomainPack? pack;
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

  Asset item(String name, {Container? box, String? notes}) {
    final a = Asset(
      id: 'a${_id++}',
      name: name,
      assetTypeId: pack?.defaultAssetTypeId ?? 'asset-type-item',
      createdAt: _t,
      updatedAt: _t,
      containerId: box?.id,
      notes: notes,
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

  Future<Result<Asset>> update(String id, Asset Function(Asset) change) async {
    final i = items.indexWhere((a) => a.id == id);
    items[i] = change(items[i]);
    return Result.success(items[i]);
  }

  Future<Result<QuickAddOutcome>> run(QuickAddPlan plan) async {
    final where = plan.steps.lastOrNull?.node ?? plan.anchor;
    final made = [
      for (final e in plan.command.entries)
        item(
          e.name,
          box: where?.kind == QuickAddNodeKind.container
              ? boxes.firstWhere((b) => b.id == where!.id)
              : null,
        ),
    ];
    return Result.success(
      QuickAddOutcome(
        kind: plan.command.kind,
        id: made.first.id,
        name: made.first.name,
        names: [for (final a in made) a.name],
        created: made.length,
        whereLabel: where?.name,
        assets: made,
      ),
    );
  }

  VoiceAssistant assistant(AssistFallback fallback) => VoiceAssistant(
    world: world,
    add: run,
    update: update,
    fallback: fallback,
  );
}

void main() {
  group('smart fallback in voice mode', () {
    late _Home home;
    late Container bin;
    late Asset scuffed;
    late _FakeFallback model;

    setUp(() {
      home = _Home(pack: _pack('jewelry'));
      final garage = home.place('Garage');
      final bedroom = home.place('Bedroom');
      bin = home.box('Bin', place: garage);
      final blackCase = home.box('Black case', place: bedroom);
      home
        ..item('Blue ring', box: blackCase)
        ..item('Red ring', box: blackCase);
      scuffed = home.item(
        'Blue ring',
        box: blackCase,
        notes: 'Little scuff on the band.',
      );
      model = _FakeFallback();
    });

    test('messy move: confirmed, then moved', () async {
      final voice = home.assistant(model);
      model.answers.add(
        AssistResult(
          AssistCommand(
            kind: AssistKind.move,
            subjectId: scuffed.id,
            target: const ['Bin', 'Garage'],
            confidence: 0.9,
          ),
        ),
      );
      var r = await voice.hear(
        'the blue one with the scuff, put it in the garage bin',
      );
      expect(
        r.text,
        'I think you mean: move the blue ring to the bin in the garage. Okay?',
      );
      // The request named the scuffed ring as a candidate, with its note.
      final sent = model.asked.single;
      expect(sent.items.first.id, scuffed.id);
      expect(sent.items.first.note, contains('scuff'));
      expect(sent.places, containsAll(['Garage', 'Bedroom']));
      expect(model.missed, 1);

      r = await voice.hear('Yes.');
      expect(r.text, 'Moved. The blue ring is in the bin in the garage.');
      expect(home.items.firstWhere((a) => a.id == scuffed.id).containerId,
          bin.id);
      expect(model.confirms, [true]);
    });

    test('declining a guess changes nothing', () async {
      final voice = home.assistant(model);
      model.answers.add(
        AssistResult(
          AssistCommand(
            kind: AssistKind.move,
            subjectId: scuffed.id,
            target: const ['Bin'],
            confidence: 0.8,
          ),
        ),
      );
      await voice.hear('stick the scuffed blue one in that bin');
      final r = await voice.hear('No.');
      expect(r.text, 'Okay, I won’t.');
      expect(
        home.items.firstWhere((a) => a.id == scuffed.id).containerId,
        isNot(bin.id),
      );
      expect(model.confirms, [false]);
    });

    test('chatter never reaches the model', () async {
      final voice = home.assistant(model);
      final r = await voice.hear('yeah okay sure, sounds good to me');
      expect(r.ignored, isTrue);
      expect(model.asked, isEmpty);
      expect(model.gated, 1);
    });

    test('rules still win: a clear sentence never asks the model', () async {
      final voice = home.assistant(model);
      await voice.hear('What’s in the bin?');
      expect(model.asked, isEmpty);
      expect(model.handled, 1);
    });

    test('low-confidence or none answers stay quiet', () async {
      final voice = home.assistant(model);
      model.answers.add(
        const AssistResult(
          AssistCommand(kind: AssistKind.look, confidence: 0.2),
        ),
      );
      final r = await voice.hear('what was I going to do with that thing');
      expect(r.ignored, isTrue);
    });

    test('rambling add: details and a note saved after the add', () async {
      final voice = home.assistant(model);
      model.answers.add(
        const AssistResult(
          AssistCommand(
            kind: AssistKind.add,
            items: [AssistItem('Gold hoop earrings')],
            target: ['Bin'],
            notes: 'Little dent on the clasp.',
            confidence: 0.9,
          ),
        ),
      );
      var r = await voice.hear(
        'so I got these gold hoop earrings, they have a little dent on the '
        'clasp, they go in the bin',
      );
      expect(
        r.text,
        'I think you mean: add gold hoop earrings to the bin, with a note. '
        'Okay?',
      );
      r = await voice.hear('yes');
      expect(r.text, startsWith('Added.'));
      expect(r.text, endsWith('Saved a note.'));
      final added = home.items.last;
      expect(added.name, 'Gold hoop earrings');
      expect(added.containerId, bin.id);
      expect(added.notes, 'Little dent on the clasp.');
    });

    test('used-up daily allowance is said once', () async {
      final voice = home.assistant(model);
      const limited = AssistResult(
        AssistCommand.none,
        limit: AssistLimitNotice(daily: true, perDay: 25),
      );
      model.answers.addAll([limited, limited]);
      var r = await voice.hear('the blue one with the scuff goes somewhere else');
      expect(r.text, contains('smart help is used up'));
      expect(r.text, contains('Pro gets more'));
      r = await voice.hear('the shiny thing belongs over by the other stuff');
      expect(r.ignored, isTrue);
    });
  });

  group('moves by rule', () {
    test('"move the red ring to the bin" is confirmed', () async {
      final home = _Home();
      final garage = home.place('Garage');
      final bin = home.box('Bin', place: garage);
      final ring = home.item('Red ring');
      final voice = home.assistant(_FakeFallback());
      var r = await voice.hear('Move the red ring to the bin.');
      expect(r.text, 'Move the red ring to the bin in the garage?');
      r = await voice.hear('yes');
      expect(r.text, startsWith('Moved.'));
      expect(home.items.firstWhere((a) => a.id == ring.id).containerId, bin.id);
    });

    test('parseVoiceIntent reads moves', () {
      final i = parseVoiceIntent('move my watch into the top drawer');
      expect(i.kind, VoiceIntentKind.move);
      expect(i.subject, 'watch');
      expect(i.target, 'top drawer');
      // "Put …" still adds.
      expect(
        parseVoiceIntent('put a ring in the box').kind,
        VoiceIntentKind.add,
      );
    });
  });

  group('AssistCommand', () {
    test('drops ids and keys that were not offered', () {
      final c = AssistCommand.fromJson(
        {
          'kind': 'setDetails',
          'subjectId': 'zz',
          'fields': [
            {'key': 'made.up', 'value': 'x'},
            {'key': 'material', 'value': 'gold'},
          ],
          'confidence': 3,
        },
        itemIds: {'a1'},
        fieldKeys: {'material'},
      );
      expect(c.subjectId, isNull);
      expect(c.fields.single.key, 'material');
      expect(c.confidence, 1);
      expect(AssistCommand.fromJson({'kind': 'delete'}).isNone, isTrue);
    });

    test('add sentences parse back through the rules', () {
      const c = AssistCommand(
        kind: AssistKind.add,
        items: [AssistItem('Blue jacket', quantity: 2), AssistItem('Hat')],
        target: ['Hall closet', 'Upstairs'],
      );
      final parsed = parseQuickAdd(c.addSentence!)!;
      expect(parsed.entries.map((e) => e.name), ['Blue jacket', 'Hat']);
      expect(parsed.entries.first.quantity, 2);
      expect(parsed.targets, ['Hall closet', 'Upstairs']);
      const box = AssistCommand(
        kind: AssistKind.add,
        itemKind: AssistItemKind.container,
        items: [AssistItem('Shoe box')],
      );
      expect(parseQuickAdd(box.addSentence!)!.kind, QuickAddKind.container);
    });
  });

  group('AssistRequest', () {
    test('is pack-driven and carries field options', () {
      final home = _Home(pack: _pack('clothing'));
      home.place('Closet');
      final r = AssistRequest.fromWorld(home.world(), 'a blue jacket');
      expect(r.itemNoun, home.pack!.voice.itemNoun);
      expect(r.fields, isNotEmpty);
      final prompt = assistUserPrompt(r);
      expect(prompt, contains('Field keys:'));
      expect(prompt, endsWith('Heard:\na blue jacket'));
      expect(r.toJson()['places'], ['Closet']);
    });

    test('worth asking: commands and known names yes, chatter no', () {
      final home = _Home();
      home.box('Garage bin');
      final w = home.world();
      expect(assistWorthAsking('the blue one, garage bin please', w), isTrue);
      expect(assistWorthAsking('stick it over there', w), isTrue);
      expect(assistWorthAsking('yeah sounds good babe', w), isFalse);
      expect(assistWorthAsking('ok', w), isFalse);
    });
  });

  group('AssistService routing', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    CloudAssist cloud(http.Client client) => CloudAssist(
      installId: () async => 'install-0123456789abcdef',
      revenueCatId: () async => null,
      baseUrl: 'https://assist.test',
      client: client,
    );

    AssistService service({
      required bool onDeviceOnly,
      required http.Client client,
      AssistMetrics? metrics,
    }) => AssistService(
      availability: () async => AssistAvailability(
        enabled: true,
        onDeviceOnly: onDeviceOnly,
        onDevice: OnDeviceStatus.unsupported,
      ),
      onDevice: OnDeviceAssist(),
      cloud: cloud(client),
      metrics: metrics ?? AssistMetrics(),
    );

    final request = AssistRequest(
      mode: AssistMode.voice,
      utterance: 'the blue one, garage bin',
      itemNoun: 'thing',
      itemNounPlural: 'things',
      items: const [AssistCandidate(id: 'a1', name: 'Blue ring', where: '')],
    );

    test('"Keep voice on this phone" keeps it off the cloud', () async {
      var calls = 0;
      final s = service(
        onDeviceOnly: true,
        client: MockClient((_) async {
          calls++;
          return http.Response('{}', 500);
        }),
      );
      final r = await s.interpret(request);
      expect(r.command.isNone, isTrue);
      expect(calls, 0);
      await _settle();
      expect((await s.metrics.totals()).total['unavailable'], 1);
    });

    test('cloud: session, command, quota and counts', () async {
      final paths = <String>[];
      final s = service(
        onDeviceOnly: false,
        client: MockClient((req) async {
          paths.add(req.url.path);
          if (req.url.path == '/v1/session') {
            final body = jsonDecode(req.body) as Map;
            expect(body['installId'], 'install-0123456789abcdef');
            return http.Response(
              jsonEncode({
                'token': 't',
                'tier': 'free',
                'expiresAt': '2099-01-01T00:00:00Z',
                'quota': {'perDay': 25, 'remaining': 25, 'resetAt': ''},
              }),
              200,
            );
          }
          expect(req.headers['Authorization'], 'Bearer t');
          final sent = jsonDecode(req.body) as Map;
          expect(sent['utterance'], 'the blue one, garage bin');
          return http.Response(
            jsonEncode({
              'command': {
                'kind': 'move',
                'subjectId': 'a1',
                'target': ['Bin', 'Garage'],
                'confidence': 0.9,
              },
              'quota': {'perDay': 25, 'remaining': 24, 'resetAt': ''},
            }),
            200,
          );
        }),
      );
      final r = await s.interpret(request);
      expect(paths, ['/v1/session', '/v1/interpret']);
      expect(r.command.kind, AssistKind.move);
      expect(r.command.subjectId, 'a1');
      expect(s.cloud.quota?.remaining, 24);
      await _settle();
      final totals = (await s.metrics.totals()).total;
      expect(totals['cloud.calls'], 1);
      expect(totals['cloud.commands'], 1);
    });

    test('a 429 becomes a limit notice', () async {
      final s = service(
        onDeviceOnly: false,
        client: MockClient((req) async {
          if (req.url.path == '/v1/session') {
            return http.Response(
              jsonEncode({'token': 't', 'tier': 'free', 'expiresAt': '2099-01-01T00:00:00Z'}),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'error': 'limited',
              'reason': 'daily_quota',
              'retryAfterSeconds': 3600,
              'quota': {'perDay': 25, 'remaining': 0, 'resetAt': ''},
            }),
            429,
          );
        }),
      );
      final r = await s.interpret(request);
      expect(r.limit?.daily, isTrue);
      expect(r.limit?.perDay, 25);
      await _settle();
      expect((await s.metrics.totals()).total['cloud.limited'], 1);
    });
  });

  group('Tony’s 0.9.2 test (gold earrings in the black box)', () {
    late _Home home;
    late VoiceAssistant voice;

    setUp(() {
      home = _Home(pack: _pack('jewelry'));
      final garage = home.place('Garage');
      final blackBox = home.box('Black box', place: garage);
      home.item('Gold earrings', box: blackBox);
      voice = VoiceAssistant(
        world: home.world,
        add: home.run,
        update: home.update,
        focus: home.world().nodeFor(QuickAddNodeKind.container, blackBox.id),
      );
    });

    test('"I see gold earrings", not "a gold earrings"', () async {
      final r = await voice.hear('What do you see?');
      expect(r.text, 'I see gold earrings.');
    });

    test('a bare "update" asks, offering the only thing here', () async {
      var r = await voice.hear('Update');
      expect(r.text, 'Of what? The gold earrings?');
      r = await voice.hear('Yes.');
      expect(r.text, startsWith('Starting the details.'));
    });

    test('a misheard "of the gold earrings" still finds them', () async {
      final r1 = await voice.hear('Update description');
      expect(r1.text, startsWith('Of what?'));
      final r2 = await voice.hear('Call Earring Gold earrings');
      expect(r2.text, startsWith('Starting the details.'));
    });

    test('"of the gold earrings" answers "Of what?"', () async {
      await voice.hear('update the details');
      final r = await voice.hear('of the gold earrings');
      expect(r.text, startsWith('Starting the details.'));
    });
  });

  test('articles: plural-looking names take none', () {
    expect(withArticle('gold earrings'), 'gold earrings');
    expect(withArticle('jeans'), 'jeans');
    expect(withArticle('lens'), 'a lens');
    expect(withArticle('glass'), 'a glass');
    expect(withArticle('cactus'), 'a cactus');
    expect(withArticle('earring'), 'an earring');
  });

  test('metrics report nests per-backend counts', () async {
    SharedPreferences.setMockInitialValues({});
    final m = AssistMetrics();
    await m.turn(handled: false);
    await m.call(
      AssistBackendKind.onDevice,
      latency: const Duration(milliseconds: 300),
      command: true,
    );
    final due = await m.dueReport();
    expect(due!.toReport(), {
      'utterances': 1,
      'rulesMissed': 1,
      'onDevice': {'calls': 1, 'commands': 1, 'latencyMsSum': 300},
    });
    await m.reported();
    expect(await m.dueReport(), isNull);
  });
}
