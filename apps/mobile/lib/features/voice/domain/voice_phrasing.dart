import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/voice/domain/voice_language.dart';

/// How a stored name reads inside a sentence: "Black case" → "black case",
/// while "Sol Ring" and "iPad" keep their capitals.
String spokenName(String name) {
  if (name.length < 2) {
    return name.toLowerCase();
  }
  final rest = name.substring(1);
  if (rest.contains(RegExp('[A-Z]'))) {
    return name;
  }
  return name[0].toLowerCase() + rest;
}

/// Whether a name reads as plural ("gold earrings", "jeans"), so it takes
/// no "a": "I see gold earrings", not "a gold earrings".
bool looksPlural(String phrase) {
  final last = phrase.trim().split(RegExp(r'\s+')).last.toLowerCase();
  if (last.length < 3 || !last.endsWith('s')) {
    return false;
  }
  if (RegExp(r'(?:ss|us|is|ous)$').hasMatch(last)) {
    return false;
  }
  return !_singularS.contains(last);
}

/// Singular words that end in a lone "s".
const _singularS = {
  'lens', 'gas', 'canvas', 'atlas', 'chaos', 'bias', 'alias', 'yes',
  'series', 'species', 'news', 'mathematics', 'physics', 'dvds',
};

String withArticle(String phrase) {
  if (looksPlural(phrase)) {
    return phrase;
  }
  final startsWithVowel = RegExp(
    '^[aeiou]',
    caseSensitive: false,
  ).hasMatch(phrase);
  return '${startsWithVowel ? 'an' : 'a'} $phrase';
}

String pluralWord(String word) {
  final lower = word.toLowerCase();
  if (lower.endsWith('s') && !lower.endsWith('ss')) {
    return word;
  }
  if (RegExp(r'[^aeiou]y$').hasMatch(lower)) {
    return '${word.substring(0, word.length - 1)}ies';
  }
  if (RegExp(r'(ss|x|ch|sh|z)$').hasMatch(lower)) {
    return '${word}es';
  }
  return '${word}s';
}

/// "Black case" → "black cases".
String pluralName(String name) {
  final words = spokenName(name).split(' ');
  words[words.length - 1] = pluralWord(words.last);
  return words.join(' ');
}

/// "a, b and c".
String joinSpoken(List<String> parts, {bool or = false}) {
  if (parts.isEmpty) {
    return '';
  }
  if (parts.length == 1) {
    return parts.single;
  }
  final last = or ? 'or' : 'and';
  return '${parts.sublist(0, parts.length - 1).join(', ')} $last ${parts.last}';
}

String sentence(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Sums items up the way you'd say them: "3 rings, 3 pendants and a
/// necklace" (by last word), or "Sol Ring and 2 Lightning Bolts" (by name,
/// for packs whose names don't end in a common noun).
String summarizeItems(
  List<Asset> items,
  DomainPackVoice voice, {
  int maxParts = 6,
}) {
  final groups = <String, ({String label, int count, int assets})>{};
  for (final asset in items) {
    final normalized = normalizeQuickAddName(asset.name);
    final words = spokenName(asset.name).split(' ');
    final byNoun = voice.groupBy == DomainPackVoiceGrouping.noun;
    final key = byNoun ? normalized.split(' ').last : normalized;
    final label = byNoun ? words.last : asset.name;
    final current = groups[key];
    groups[key] = (
      label: current?.label ?? label,
      count: (current?.count ?? 0) + asset.quantity,
      assets: (current?.assets ?? 0) + 1,
    );
  }

  // A single thing reads by its full name: "a gold necklace".
  final singles = <String, String>{};
  for (final asset in items) {
    final byNoun = voice.groupBy == DomainPackVoiceGrouping.noun;
    final normalized = normalizeQuickAddName(asset.name);
    final key = byNoun ? normalized.split(' ').last : normalized;
    singles[key] = byNoun ? spokenName(asset.name) : asset.name;
  }

  final ordered = groups.entries.toList()
    ..sort((a, b) => b.value.count.compareTo(a.value.count));
  final parts = <String>[];
  var hidden = 0;
  for (var i = 0; i < ordered.length; i++) {
    final entry = ordered[i];
    final g = entry.value;
    if (parts.length == maxParts - 1 && ordered.length > maxParts) {
      hidden += g.count;
      continue;
    }
    if (g.count == 1) {
      final name = singles[entry.key]!;
      parts.add(
        voice.groupBy == DomainPackVoiceGrouping.name
            ? name
            : withArticle(name),
      );
    } else {
      final plural = voice.groupBy == DomainPackVoiceGrouping.noun
          ? pluralWord(_singularLabel(g.label))
          : pluralName(g.label);
      parts.add('${g.count} $plural');
    }
  }
  if (hidden > 0) {
    parts.add(
      '$hidden more ${hidden == 1 ? voice.itemNoun : voice.itemNounPlural}',
    );
  }
  return joinSpoken(parts);
}

String _singularLabel(String word) {
  final normalized = normalizeQuickAddName(word);
  // Keep the spoken spelling when the stored word is already singular.
  return normalized == word.toLowerCase() ? word : normalized;
}

/// "a shelf, a closet and 2 drawers".
String summarizeNodes(List<QuickAddNode> nodes) {
  final counts = <String, int>{};
  final labels = <String, String>{};
  for (final node in nodes) {
    final key = normalizeQuickAddName(node.name);
    counts[key] = (counts[key] ?? 0) + 1;
    labels[key] ??= node.name;
  }
  return joinSpoken([
    for (final entry in counts.entries)
      entry.value == 1
          ? withArticle(spokenName(labels[entry.key]!))
          : '${entry.value} ${pluralName(labels[entry.key]!)}',
  ]);
}

/// "the black case in the bedroom", from a chain innermost first.
String spokenWhere(List<QuickAddNode> chain, {int depth = 2}) {
  return chain.take(depth).map((n) => 'the ${spokenName(n.name)}').join(' in ');
}

/// What to say for "what's the necklace": its name, kind, the pack fields
/// the manifest picks, how many, where it is and any notes.
String describeAsset(
  Asset asset, {
  required DomainPack? pack,
  required List<QuickAddNode> chain,
}) {
  final parts = <String>[sentence(spokenName(asset.name))];
  final typeName = pack?.assetTypes
      .where(
        (t) => t.id == asset.assetTypeId && t.id != pack.defaultAssetTypeId,
      )
      .map((t) => t.name)
      .firstOrNull;
  final details = <String>[];
  if (typeName != null &&
      !asset.name.toLowerCase().contains(typeName.toLowerCase())) {
    details.add(spokenName(typeName));
  }
  if (pack != null) {
    final keys =
        pack.voice.describeKeys ??
        pack.attributeDefinitions.map((d) => d.key).toList();
    for (final key in keys) {
      final def = pack.definitionForKey(key);
      final raw = asset.metadata.values[key];
      if (def == null || raw == null) {
        continue;
      }
      final text = raw.toString().trim();
      if (text.isEmpty) {
        continue;
      }
      final label = def.displayName ?? key;
      if (def.valueType == 'boolean' || raw is bool) {
        if (raw == true || text == 'true' || text == 'yes') {
          details.add(label.toLowerCase());
        }
        continue;
      }
      final value =
          pack.controlledValueFor(def.vocabularyKey, text)?.label ?? text;
      final unit = def.unit == null ? '' : ' ${def.unit}';
      details.add('${label.toLowerCase()} $value$unit');
    }
  }
  if (details.isNotEmpty) {
    parts.add(sentence(joinSpoken(details)));
  }
  if (asset.quantity > 1) {
    parts.add('You have ${spokenNumber(asset.quantity)} of them');
  }
  if (chain.isNotEmpty) {
    parts.add(
      "${asset.quantity > 1 ? 'They’re' : 'It’s'} in "
      '${spokenWhere(chain)}',
    );
  }
  final notes = asset.notes?.trim();
  if (notes != null && notes.isNotEmpty) {
    parts.add('Notes: $notes');
  }
  return parts.map((p) => p.endsWith('.') ? p : '$p.').join(' ');
}
