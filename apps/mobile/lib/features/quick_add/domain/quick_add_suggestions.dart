import 'package:compass/features/quick_add/domain/quick_add_parser.dart';

/// How a suggestion tile is tinted: verbs, linking words and names read as
/// different parts of the sentence.
enum QuickAddChipTone { verb, link, noun, name }

class QuickAddChip {
  const QuickAddChip({
    required this.label,
    required this.result,
    required this.tone,
  });

  /// What the tile shows.
  final String label;

  /// The whole field text after tapping it.
  final String result;

  final QuickAddChipTone tone;
}

/// Next-word tiles for [text], so a sentence can be built by tapping.
///
/// [names] are existing places and containers, most relevant first.
List<QuickAddChip> quickAddSuggestions(
  String text, {
  List<String> names = const [],
  String? moduleId,
  int limit = 6,
}) {
  final trimmed = text.trimLeft();
  if (trimmed.trim().isEmpty) {
    final noun = _itemNouns(moduleId).first;
    // Cards read better as "this Sol Ring" than "my Sol Ring".
    final owner = moduleId == 'mtg' ? 'this' : 'my';
    return [
      const QuickAddChip(
        label: 'make a…',
        result: 'make a ',
        tone: QuickAddChipTone.verb,
      ),
      QuickAddChip(
        label: 'add $owner…',
        result: 'add $owner ',
        tone: QuickAddChipTone.verb,
      ),
      QuickAddChip(
        label: 'add $owner $noun to…',
        result: 'add $owner $noun to ',
        tone: QuickAddChipTone.verb,
      ),
      const QuickAddChip(
        label: 'make a box in…',
        result: 'make a box in ',
        tone: QuickAddChipTone.verb,
      ),
    ];
  }

  final endsWithSpace = text.endsWith(' ');
  final base = endsWithSpace ? text : '$text ';
  final words = text.trim().split(RegExp(r'\s+'));
  final lower = words.map((w) => w.toLowerCase()).toList();
  final last = lower.last;

  // Find where the last "where" segment begins.
  var lastPreposition = -1;
  for (var i = lower.length - 1; i >= 1; i--) {
    if (quickAddPrepositions.contains(lower[i])) {
      lastPreposition = i;
      break;
    }
  }

  final verb = lower.first;
  final isContainer = containerVerbs.contains(verb);
  final isItem = itemVerbs.contains(verb);

  // Just the verb, or verb + "a"/"my": suggest what to make.
  final afterVerb = lower.skip(1).where((w) => !_fillers.contains(w)).toList();
  if ((isContainer || isItem) && afterVerb.isEmpty && lastPreposition < 0) {
    if (!endsWithSpace) {
      return const [];
    }
    final prefix = lower.length == 1 ? (isItem ? 'my ' : 'a ') : '';
    final nouns = isContainer ? _containerNouns : _itemNouns(moduleId);
    return [
      for (final noun in nouns.take(limit))
        QuickAddChip(
          label: noun,
          result: '$base$prefix$noun ',
          tone: QuickAddChipTone.noun,
        ),
    ];
  }

  // Mid-"where": the last word is a preposition or filler after one, or the
  // user is typing a name after it.
  if (lastPreposition >= 0) {
    final tail = words.sublist(lastPreposition + 1);
    final tailLower = lower.sublist(lastPreposition + 1);
    final fillerCount = tailLower.takeWhile(_fillers.contains).length;
    final partial = tailLower.skip(fillerCount).join(' ');
    final segmentDone = endsWithSpace && partial.isNotEmpty;

    if (!segmentDone) {
      final head = words.sublist(0, lastPreposition + 1 + fillerCount);
      final keepThe = fillerCount > 0;
      final matches = _matchNames(names, partial, limit);
      return [
        for (final name in matches)
          QuickAddChip(
            label: name,
            result: '${head.join(' ')} ${keepThe ? '' : 'the '}$name ',
            tone: QuickAddChipTone.name,
          ),
      ];
    }
    // A finished "where" name: offer to nest one level further out.
    if (tail.isNotEmpty) {
      return [
        QuickAddChip(
          label: 'in…',
          result: '${base}in ',
          tone: QuickAddChipTone.link,
        ),
      ];
    }
  }

  if (!endsWithSpace || quickAddPrepositions.contains(last)) {
    return const [];
  }

  // A name and nothing after it: offer the linking words.
  return [
    if (!isContainer)
      QuickAddChip(
        label: 'to…',
        result: '${base}to ',
        tone: QuickAddChipTone.link,
      ),
    QuickAddChip(
      label: 'in…',
      result: '${base}in ',
      tone: QuickAddChipTone.link,
    ),
  ];
}

List<String> _matchNames(List<String> names, String partial, int limit) {
  final seen = <String>{};
  final out = <String>[];
  final wanted = partial.trim().toLowerCase();
  final starts = <String>[];
  final contains = <String>[];
  for (final name in names) {
    final key = name.toLowerCase();
    if (!seen.add(key) || key == wanted) {
      continue;
    }
    if (wanted.isEmpty) {
      out.add(name);
    } else if (key.startsWith(wanted) ||
        key.split(' ').any((w) => w.startsWith(wanted))) {
      starts.add(name);
    } else if (key.contains(wanted)) {
      contains.add(name);
    }
  }
  if (wanted.isNotEmpty) {
    out
      ..addAll(starts)
      ..addAll(contains);
  }
  return out.take(limit).toList(growable: false);
}

const _fillers = {
  'a',
  'an',
  'the',
  'my',
  'our',
  'your',
  'some',
  'new',
  'this',
};

const _containerNouns = ['box', 'bin', 'crate', 'drawer', 'bag', 'binder'];

List<String> _itemNouns(String? moduleId) => switch (moduleId) {
  'jewelry' => const ['necklace', 'ring', 'earrings', 'watch', 'bracelet'],
  'mtg' => const [
    'Sol Ring',
    'Lightning Bolt',
    'Counterspell',
    'Tarmogoyf',
    'Llanowar Elves',
  ],
  _ => const ['keys', 'passport', 'charger', 'headphones', 'manual'],
};
