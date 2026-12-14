/// What's sent to the smart fallback with a sentence: the pack's words and
/// fields, the place and container names, and a short list of items the
/// sentence may be about. Built from the same snapshot voice mode uses.
library;

import 'package:collection/collection.dart';
import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/voice/domain/voice_editing.dart';
import 'package:compass/features/voice/domain/voice_world.dart';

enum AssistMode { voice, quickAdd }

class AssistPackField {
  const AssistPackField(this.key, this.label, {this.options = const []});

  final String key;
  final String label;
  final List<String> options;

  Map<String, Object?> toJson() => {
    'key': key,
    'label': label,
    if (options.isNotEmpty) 'options': options,
  };
}

class AssistCandidate {
  const AssistCandidate({
    required this.id,
    required this.name,
    required this.where,
    this.note,
  });

  final String id;
  final String name;
  final String where;
  final String? note;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'where': where,
    if (note != null) 'note': note,
  };
}

class AssistRequest {

  const AssistRequest({
    required this.mode,
    required this.utterance,
    required this.itemNoun,
    required this.itemNounPlural,
    this.fields = const [],
    this.focus,
    this.places = const [],
    this.items = const [],
    this.question,
  });
  factory AssistRequest.fromWorld(
    VoiceWorld world,
    String utterance, {
    AssistMode mode = AssistMode.voice,
    QuickAddNode? focus,
    String? question,
  }) {
    final pack = world.pack;
    final voice = world.voice;
    final f = world.refresh(focus);
    final nodes = world.resolver.allNodes;
    // Near where we are first, then by name.
    final near = f == null
        ? nodes
        : [
            ...nodes.where((n) => n.key == f.key || n.path.contains(f.name)),
            ...nodes.where((n) => n.key != f.key && !n.path.contains(f.name)),
          ];
    return AssistRequest(
      mode: mode,
      utterance: utterance.trim(),
      itemNoun: voice.itemNoun,
      itemNounPlural: voice.itemNounPlural,
      fields: pack == null ? const [] : _fields(pack),
      focus: f?.path,
      places: near.take(maxPlaces).map((n) => n.path).toList(growable: false),
      items: candidateItems(world, utterance, focus: f),
      question: question,
    );
  }

  /// Most place/container paths sent along.
  static const maxPlaces = 120;

  /// Most candidate items sent along.
  static const maxItems = 25;

  final AssistMode mode;
  final String utterance;
  final String itemNoun;
  final String itemNounPlural;
  final List<AssistPackField> fields;
  final String? focus;
  final List<String> places;
  final List<AssistCandidate> items;
  final String? question;

  Set<String> get itemIds => {for (final i in items) i.id};

  Set<String> get fieldKeys => {for (final f in fields) f.key};

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'utterance': utterance,
    'pack': {
      'itemNoun': itemNoun,
      'itemNounPlural': itemNounPlural,
      'fields': [for (final f in fields) f.toJson()],
    },
    'focus': focus,
    'places': places,
    'items': [for (final i in items) i.toJson()],
    'question': question,
  };

  static List<AssistPackField> _fields(DomainPack pack) {
    return [
      for (final field in allFieldsFor(pack))
        AssistPackField(
          field.key,
          field.label,
          options: [
            for (final v in pack.controlledValues)
              if (v.vocabularyKey ==
                  (field.definition?.vocabularyKey ??
                      field.definition?.suggestionsKey))
                v.label,
          ].take(16).toList(growable: false),
        ),
    ];
  }
}

final _wordPattern = RegExp("[a-z0-9']+");

const _stopWords = {
  'the',
  'a',
  'an',
  'my',
  'our',
  'one',
  'it',
  'its',
  'with',
  'and',
  'in',
  'into',
  'to',
  'on',
  'of',
  'put',
  'move',
  'that',
  'this',
  'there',
  'is',
  'go',
  'some',
  'thing',
  'things',
  'please',
  'can',
  'you',
  'i',
  'me',
};

Set<String> _words(String text) => {
  for (final m in _wordPattern.allMatches(text.toLowerCase()))
    if (!_stopWords.contains(m.group(0)) && m.group(0)!.length > 1)
      normalizeQuickAddName(m.group(0)!),
};

/// Items whose name, type, notes or details share words with what was
/// said, best first; items near [focus] break ties. A sentence like "the
/// blue one with the scuff" finds a blue ring whose notes mention a scuff.
List<AssistCandidate> candidateItems(
  VoiceWorld world,
  String utterance, {
  QuickAddNode? focus,
}) {
  final said = _words(utterance);
  final scored = <(Asset, double)>[];
  for (final a in world.assets) {
    final name = _words(a.name);
    final extra = _words(
      [
        a.notes ?? '',
        for (final v in a.metadata.values.values)
          if (v is String) v,
      ].join(' '),
    );
    var score = 0.0;
    for (final w in said) {
      if (name.contains(w)) {
        score += 2;
      } else if (extra.contains(w)) {
        score += 1;
      }
    }
    if (focus != null && world.assetIsWithin(a, focus)) {
      score += 0.5;
    }
    if (score > 0) {
      scored.add((a, score));
    }
  }
  scored.sortBy<num>((e) => -e.$2);
  return [
    for (final (a, _) in scored.take(AssistRequest.maxItems))
      AssistCandidate(
        id: a.id,
        name: a.name,
        where: world.chainOfAsset(a).reversed.map((n) => n.name).join(' > '),
        note: _shortNote(a),
      ),
  ];
}

String? _shortNote(Asset a) {
  final note = a.notes?.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (note == null || note.isEmpty) {
    return null;
  }
  return note.length > 120 ? '${note.substring(0, 117)}...' : note;
}

/// Command words that make an unread sentence worth a second look. Plain
/// chatter ("yeah I'll be right there") has none of these and no names of
/// the person's things, so it never leaves the rules.
final _commandish = RegExp(
  r'\b(?:add|put|move|stick|place|throw|toss|store|stash|drop|keep|leave|'
  'make|create|new|take|bring|shift|relocate|transfer|where|what|which|'
  'find|show|list|tell|describe|edit|update|change|set|rename|go|open|'
  r'look|how many|is there|are there|got|have|has|goes|belongs?)\b',
  caseSensitive: false,
);

/// Whether an unread sentence should go to the smart fallback: long enough,
/// not too long, and either sounds like a command or names something the
/// person has.
bool assistWorthAsking(String text, VoiceWorld world) {
  final words = text.trim().split(RegExp(r'\s+'));
  if (words.length < 3 || words.length > 60) {
    return false;
  }
  if (_commandish.hasMatch(text)) {
    return true;
  }
  final said = _words(text);
  if (said.isEmpty) {
    return false;
  }
  bool names(String name) => _words(name).any(said.contains);
  return world.resolver.allNodes.any((n) => names(n.name)) ||
      world.assets.any((a) => names(a.name));
}
