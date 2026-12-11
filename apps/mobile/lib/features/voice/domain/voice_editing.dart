/// Pieces for filling in an item's details by voice: which fields a pack
/// asks for, reading a spoken value into the stored form, and telling a
/// field name from side-talk. Nothing here is specific to one pack; the
/// fields and their prompts come from the pack manifest.
library;

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/metadata.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/voice/domain/voice_language.dart';
import 'package:compass/features/voice/domain/voice_phrasing.dart';
import 'package:compass/features/voice/domain/voice_style.dart';

/// One detail voice mode can ask for or set.
class VoiceField {
  const VoiceField({
    required this.key,
    required this.label,
    this.ask,
    this.definition,
  });

  /// A detail the pack doesn't define ("trim color"), kept in the notes.
  factory VoiceField.custom(String label) {
    final spoken = label.trim().toLowerCase();
    return VoiceField(key: 'custom:$spoken', label: spoken);
  }

  final String key;

  /// How it's said: "size", "trim color".
  final String label;

  /// The pack's way of asking, if it has one.
  final DomainPackVoicePrompt? ask;

  /// The question in [style]: Slow "What's the trim color?", Normal and
  /// Fast "Trim color?", or the pack's own wording.
  String question(VoiceStyle style) {
    final pack = ask;
    final text = switch (style) {
      VoiceStyle.slow => pack?.slow ?? pack?.normal ?? 'What’s the $label',
      // A detail of their own gets a full question ("What's the trim
      // color?"); pack details are short ("Size?").
      VoiceStyle.normal =>
        pack?.normal ?? (isCustom ? 'What’s the $label' : sentence(label)),
      VoiceStyle.fast => pack?.fast ?? sentence(label),
    };
    return '${sentence(text)}?';
  }

  /// The pack's attribute, or null for a custom detail.
  final DomainPackAttributeDefinition? definition;

  bool get isCustom => definition == null;
}

/// "Size / length" → "size"; "Maker / brand" → "maker".
String spokenFieldLabel(DomainPackAttributeDefinition def) {
  final name = def.displayName ?? _wordsOfKey(def.key);
  return name.split(' / ').first.trim().toLowerCase();
}

/// Every name a field answers to: "size", "length", "maker", "brand".
List<String> _aliases(DomainPackAttributeDefinition def) {
  final names = <String>{
    spokenFieldLabel(def),
    _wordsOfKey(def.key).toLowerCase(),
    ...?def.displayName?.split(' / ').map((s) => s.trim().toLowerCase()),
  };
  return names.where((n) => n.isNotEmpty).toList();
}

/// "serialNumber" → "serial number".
String _wordsOfKey(String key) => key
    .split('.')
    .last
    .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
    .replaceAll('_', ' ')
    .toLowerCase();

VoiceField _fieldFor(DomainPack pack, DomainPackAttributeDefinition def) {
  return VoiceField(
    key: def.key,
    label: spokenFieldLabel(def),
    ask: pack.voice.askPrompts[def.key],
    definition: def,
  );
}

/// The fields to walk through, in order: the pack's `voice.edit` list, or
/// every simple attribute when a pack doesn't say.
List<VoiceField> editFieldsFor(DomainPack? pack) {
  if (pack == null) {
    return const [];
  }
  final keys =
      pack.voice.editKeys ??
      pack.attributeDefinitions
          .where((d) => d.valueType != 'identifier')
          .map((d) => d.key)
          .toList();
  return [
    for (final key in keys)
      if (pack.definitionForKey(key) case final def?) _fieldFor(pack, def),
  ];
}

/// Every pack field, for "size 10" style corrections at any point.
List<VoiceField> allFieldsFor(DomainPack? pack) {
  if (pack == null) {
    return const [];
  }
  return [
    for (final def in pack.attributeDefinitions)
      if (def.valueType != 'identifier') _fieldFor(pack, def),
  ];
}

/// Trailing and leading fixes people say: "black, sorry", "actually black",
/// "I mean black", "no, black".
String cleanAnswer(String heard) {
  var text = cleanVoiceText(heard).trim();
  text = text.replaceAll(RegExp(r'[.!?]+$'), '');
  final lead = RegExp(
    r'^(?:actually|i mean|sorry|oops|no|wait|make that|make it|change it to|'
    r'it'
    "'"
    r's|it is|that'
    "'"
    r's)[,\s]+',
    caseSensitive: false,
  );
  final trail = RegExp(
    r'[,\s]+(?:sorry|i mean|actually|my bad|please|instead)$',
    caseSensitive: false,
  );
  for (var i = 0; i < 3; i++) {
    final before = text;
    text = text.replaceFirst(lead, '').replaceFirst(trail, '').trim();
    if (text == before) {
      break;
    }
  }
  return text;
}

const _chatterWords = {
  'i',
  "i'll",
  "i'm",
  "i've",
  'im',
  'ill',
  'you',
  "you're",
  'we',
  "we're",
  'honey',
  'babe',
  'baby',
  'sweetie',
  'hold',
  'hang',
  'sec',
  'coming',
  'gonna',
  'wanna',
  'he',
  'she',
  'they',
  "it's",
  "that's",
  'me',
  'him',
  'yeah',
  'okay',
};

/// Whether [text] sounds like talk to someone else rather than a value or
/// a field name: "yeah I'll be right there", "hold on honey".
bool looksLikeChatter(String text, {int maxWords = 6}) {
  final words = text
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r"[^a-z0-9'\s.]"), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty || words.length > maxWords) {
    return true;
  }
  return words.any(_chatterWords.contains);
}

const _numberWords = {
  'zero': 0,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
};

/// "nine and a half" → "9.5", "10" stays; anything else is left as said.
String spokenNumberValue(String text) {
  final match = RegExp(
    r'^(\w+)(?:\s+and\s+(a\s+half|a\s+quarter|three\s+quarters))?$',
    caseSensitive: false,
  ).firstMatch(text.trim());
  if (match == null) {
    return text;
  }
  final head = match.group(1)!.toLowerCase();
  final whole = int.tryParse(head) ?? _numberWords[head];
  if (whole == null) {
    return text;
  }
  final fraction = switch (match
      .group(2)
      ?.toLowerCase()
      .replaceAll(
        RegExp(r'\s+'),
        ' ',
      )) {
    'a half' => 0.5,
    'a quarter' => 0.25,
    'three quarters' => 0.75,
    _ => 0.0,
  };
  final value = whole + fraction;
  return value == value.roundToDouble() ? '${value.round()}' : '$value';
}

/// A spoken answer as stored for [field], with how to say it back; null
/// when it can't be a value for that field (a yes/no field heard neither).
({Object stored, String spoken})? valueFor(
  VoiceField field,
  String answer,
  DomainPack? pack,
) {
  final text = spokenNumberValue(cleanAnswer(answer));
  if (text.isEmpty) {
    return null;
  }
  final def = field.definition;
  if (def == null || pack == null) {
    return (stored: text, spoken: text);
  }
  if (def.valueType == 'boolean') {
    final yes = parseYesNo(text);
    return yes == null ? null : (stored: yes, spoken: yes ? 'yes' : 'no');
  }
  final vocabulary = def.vocabularyKey;
  if (vocabulary != null) {
    final exact = pack.controlledValueFor(vocabulary, text);
    if (exact != null) {
      return (stored: exact.canonicalKey, spoken: exact.label);
    }
    // "Brand new" → New, "nearly mint" → Near Mint: the option whose words
    // the answer holds, longest first.
    final said = text.toLowerCase().split(RegExp(r'\s+')).toSet();
    final options =
        pack.controlledValues
            .where((v) => v.vocabularyKey == vocabulary)
            .toList()
          ..sort((a, b) => b.label.length.compareTo(a.label.length));
    for (final option in options) {
      final words = option.label.toLowerCase().split(RegExp(r'\s+'));
      if (words.every(said.contains)) {
        return (stored: option.canonicalKey, spoken: option.label);
      }
    }
    // Not one of the options: keep the words, like a CSV import would.
    return (stored: text, spoken: text);
  }
  return (stored: text, spoken: text);
}

/// "Trim color black", "size is 10", "the condition should be good": the
/// field (longest name first) and the rest as its value.
({VoiceField field, String value})? parseFieldAndValue(
  String heard,
  List<VoiceField> fields,
) {
  final text = cleanAnswer(heard).toLowerCase();
  final named = <(String, VoiceField)>[
    for (final f in fields)
      if (f.definition != null)
        for (final alias in _aliases(f.definition!)) (alias, f)
      else
        (f.label, f),
  ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  for (final (name, field) in named) {
    final pattern = RegExp(
      '^(?:the\\s+)?${RegExp.escape(name)}'
      r'(?:\s+(?:is|to|should be|was|=|of))?[\s,:]+(.+)$',
    );
    final match = pattern.firstMatch(text);
    if (match != null) {
      final value = match.group(1)!.trim();
      if (value.isNotEmpty) {
        return (field: field, value: value);
      }
    }
  }
  return null;
}

/// The field [heard] names on its own ("trim color", "the size"), from
/// [fields]; null when it names none of them.
VoiceField? parseFieldName(String heard, List<VoiceField> fields) {
  final text = cleanAnswer(
    heard,
  ).toLowerCase().replaceFirst(RegExp(r'^(?:the|a|an|its|his|her)\s+'), '');
  for (final f in fields) {
    final names = f.definition == null ? [f.label] : _aliases(f.definition!);
    if (names.contains(text)) {
      return f;
    }
  }
  return null;
}

/// Details kept in the notes as "Label: value" lines.
Map<String, String> customDetailsIn(String? notes) {
  final out = <String, String>{};
  for (final line in (notes ?? '').split('\n')) {
    final match = RegExp(r'^([A-Za-z][\w \-]{0,40}):\s*(.+)$').firstMatch(line);
    if (match != null) {
      out[match.group(1)!.trim().toLowerCase()] = match.group(2)!.trim();
    }
  }
  return out;
}

/// [notes] with "Label: value" set, replacing an earlier line for it.
String upsertNoteLine(String? notes, String label, String value) {
  final title = sentence(label);
  final lines = (notes ?? '').split('\n').where((l) => l.isNotEmpty).toList();
  final prefix = RegExp('^${RegExp.escape(label)}:', caseSensitive: false);
  final index = lines.indexWhere(prefix.hasMatch);
  final line = '$title: $value';
  if (index >= 0) {
    lines[index] = line;
  } else {
    lines.add(line);
  }
  return lines.join('\n');
}

/// [item] with [field] set to [value]: pack details in the metadata, the
/// person's own in the notes.
Asset withDetail(Asset item, VoiceField field, Object value) {
  final now = DateTime.now().toUtc();
  if (field.isCustom) {
    return item.copyWith(
      notes: upsertNoteLine(item.notes, field.label, '$value'),
      updatedAt: now,
    );
  }
  return item.copyWith(
    metadata: Metadata(values: {...item.metadata.values, field.key: value}),
    updatedAt: now,
  );
}

/// Whether [item] already has a value for [field].
bool hasDetail(Asset item, VoiceField field) {
  if (field.isCustom) {
    return customDetailsIn(item.notes).containsKey(field.label);
  }
  final value = item.metadata[field.key];
  return value != null && '$value'.isNotEmpty;
}
