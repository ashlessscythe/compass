import 'package:compass/features/voice/domain/voice_world.dart';

/// Words worth telling the recogniser to expect, most useful first: your
/// own place and container names, the pack's detail names and options
/// ("Near Mint", "Nonfoil", "Sterling silver"), the pack's item words and
/// the names of your things, newest first. iOS uses them as contextual
/// strings, so "put it in the jewelry armoire" isn't heard as "jury
/// armour". Nothing here leaves the phone.
///
/// Apple suggests keeping the list to about a hundred phrases, so it is
/// capped at [max].
List<String> voiceHints(VoiceWorld world, {int max = 100}) {
  final out = <String>[];
  final seen = <String>{};

  void add(String? raw) {
    if (out.length >= max || raw == null) {
      return;
    }
    final phrase = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    // Single letters and long sentences don't help the recogniser.
    if (phrase.length < 2 || phrase.length > 60) {
      return;
    }
    if (seen.add(phrase.toLowerCase())) {
      out.add(phrase);
    }
  }

  // Your places and boxes: the names voice mode most often has to hear
  // exactly. Containers touched most recently come first.
  final nodes = world.resolver.allNodes;
  for (final node in nodes.take(40)) {
    add(node.name);
  }

  final pack = world.pack;
  if (pack != null) {
    final voice = pack.voice;
    add(voice.itemNoun);
    add(voice.itemNounPlural);
    final keys =
        voice.editKeys ?? [for (final d in pack.attributeDefinitions) d.key];
    final vocabularies = <String>{};
    for (final key in keys) {
      final def = pack.definitionForKey(key);
      if (def == null) {
        continue;
      }
      add(def.displayName);
      if (def.vocabularyKey != null) {
        vocabularies.add(def.vocabularyKey!);
      }
      if (def.suggestionsKey != null) {
        vocabularies.add(def.suggestionsKey!);
      }
    }
    for (final value in pack.controlledValues) {
      if (vocabularies.contains(value.vocabularyKey)) {
        add(value.label);
      }
      if (out.length >= max ~/ 2 + 20) {
        // Leave room for the names of your own things.
        break;
      }
    }
  }

  final recent = [...world.assets]
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  for (final asset in recent) {
    add(asset.name);
  }
  // Any places left over once the item names are in.
  for (final node in nodes.skip(40)) {
    add(node.name);
  }
  return out;
}
