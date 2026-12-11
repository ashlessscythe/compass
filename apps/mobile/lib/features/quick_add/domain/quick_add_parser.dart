/// Turns a typed sentence like "make a blue box in the shelf in my kitchen"
/// into a [QuickAddCommand]. Deterministic and offline: a verb picks what to
/// make, prepositions split the sentence into a name and a chain of
/// "where" names, and filler words are dropped.
library;

/// What the sentence asks to create.
enum QuickAddKind { item, container, place }

/// One thing to create: "a ring", "3 sleeves".
class QuickAddEntry {
  const QuickAddEntry(this.name, {this.quantity = 1});

  /// In the user's words, first letter raised.
  final String name;
  final int quantity;
}

class QuickAddCommand {
  const QuickAddCommand({
    required this.kind,
    required this.entries,
    required this.targets,
    this.hasVerb = false,
    this.endsWithPreposition = false,
  });

  final QuickAddKind kind;

  /// What to create; several for "a bracelet, a ring and a pendant".
  final List<QuickAddEntry> entries;

  /// The first (often only) thing being created.
  String get name => entries.first.name;

  int get quantity => entries.first.quantity;

  bool get isList => entries.length > 1;

  /// Where it goes, innermost first: "box in shelf in kitchen" gives
  /// `[Shelf, Kitchen]`.
  final List<String> targets;

  /// Whether the sentence started with a recognised verb.
  final bool hasVerb;

  /// True while the user is mid-sentence, e.g. "add my ring to".
  final bool endsWithPreposition;
}

const containerVerbs = {'make', 'create', 'build', 'new'};
const itemVerbs = {'add', 'put', 'store', 'stash', 'log', 'track', 'save'};
const quickAddPrepositions = {
  'in',
  'into',
  'inside',
  'to',
  'on',
  'onto',
  'at',
  'under',
  'within',
};
const _determiners = {
  'a',
  'an',
  'the',
  'my',
  'our',
  'your',
  'his',
  'her',
  'their',
  'some',
  'this',
  'that',
  'new',
};
const Map<String, QuickAddKind> _kindWords = {
  'place': QuickAddKind.place,
  'room': QuickAddKind.place,
  'location': QuickAddKind.place,
  'area': QuickAddKind.place,
  'container': QuickAddKind.container,
  'item': QuickAddKind.item,
  'thing': QuickAddKind.item,
};
const _namingWords = {'called', 'named'};

/// Parses [input], or returns null when no name can be found yet.
QuickAddCommand? parseQuickAdd(String input) {
  final tokens = _tokenize(input);
  if (tokens.isEmpty) {
    return null;
  }

  var index = 0;
  var hasVerb = false;
  var kind = QuickAddKind.item;
  final first = tokens.first.lower;
  if (!tokens.first.quoted && containerVerbs.contains(first)) {
    kind = QuickAddKind.container;
    hasVerb = true;
    index = 1;
  } else if (!tokens.first.quoted && itemVerbs.contains(first)) {
    hasVerb = true;
    index = 1;
  }

  index = _skipDeterminers(tokens, index);

  // "make a place called Garage", "add an item named Watch".
  if (index + 1 < tokens.length &&
      !tokens[index].quoted &&
      _kindWords.containsKey(tokens[index].lower) &&
      _namingWords.contains(tokens[index + 1].lower)) {
    kind = _kindWords[tokens[index].lower]!;
    index += 2;
  }

  // Split what is left on prepositions.
  final segments = <List<_Token>>[[]];
  var endsWithPreposition = false;
  for (var i = index; i < tokens.length; i++) {
    final token = tokens[i];
    final isPreposition =
        !token.quoted && quickAddPrepositions.contains(token.lower);
    if (isPreposition && segments.last.isNotEmpty) {
      segments.add([]);
      endsWithPreposition = true;
      // "inside of the drawer".
      if (i + 1 < tokens.length && tokens[i + 1].lower == 'of') {
        i++;
      }
      continue;
    }
    if (isPreposition && segments.length > 1 && segments.last.isEmpty) {
      continue;
    }
    segments.last.add(token);
    endsWithPreposition = false;
  }

  final entries = _splitEntries(segments.first, counted: true);
  if (entries.isEmpty) {
    return null;
  }

  final names = <String>[];
  for (final segment in segments.skip(1)) {
    final start = _skipDeterminers(segment, 0);
    names.add(segment.sublist(start).map((t) => t.text).join(' ').trim());
  }
  final targets = names
      .where((n) => n.isNotEmpty)
      .map(_sentenceCase)
      .toList(growable: false);

  return QuickAddCommand(
    kind: kind,
    entries: kind == QuickAddKind.item
        ? entries
        : [
            // Only items carry a count; "make 2 boxes" keeps its words.
            for (final e in _splitEntries(segments.first, counted: false)) e,
          ],
    targets: targets,
    hasVerb: hasVerb,
    endsWithPreposition: endsWithPreposition,
  );
}

/// Words that start a new entry in a list: "a bracelet a ring".
const _listStarters = {'a', 'an', 'my', 'some', 'another'};
const _listJoiners = {'and', '&', 'plus'};

/// "Ring of a king" stays one name.
const _linkingWords = {'of', 'for', 'with', 'like', 'from', 'as'};

/// Splits the "what" part into entries on commas, on "and" before a new
/// "a/my/2 …" (or anywhere once commas show it is a list), and on a fresh
/// "a/an/my" mid-name. Plain "and" stays in a name, so "Sword of Fire and
/// Ice" is one card; quotes always stay whole.
///
/// A shared noun spreads over a list of kinds: "3 pendants: jasper, onyx
/// and carbuncle" and "jasper, onyx and carbuncle pendants" both give Jasper
/// pendant, Onyx pendant and Carbuncle pendant. A count before the colon
/// just names how many are listed.
List<QuickAddEntry> _splitEntries(
  List<_Token> tokens, {
  required bool counted,
}) {
  final colon = tokens.indexWhere((t) => t.colon);
  if (colon >= 0 && colon < tokens.length - 1) {
    final head = tokens.sublist(0, colon + 1);
    var start = _skipDeterminers(head, 0);
    if (start < head.length && _isCount(head[start].lower)) {
      start++;
    }
    final noun = head.sublist(start).map((t) => t.text).toList();
    final kinds = _splitList(tokens.sublist(colon + 1), counted: false);
    if (noun.isEmpty) {
      return kinds;
    }
    noun.last = _singularKeepCase(noun.last);
    final shared = noun.join(' ').toLowerCase();
    return [
      for (final kind in kinds)
        QuickAddEntry(_sentenceCase('${kind.name.toLowerCase()} $shared')),
    ];
  }

  final entries = _splitList(tokens, counted: counted);
  // "jasper, onyx and carbuncle pendants": one-word kinds, then a plural
  // noun on the last one, which they all share.
  if (entries.length > 1) {
    final last = entries.last.name.split(' ');
    final plural = last.last;
    final singular = _singularKeepCase(plural);
    final kindsOnly = entries
        .take(entries.length - 1)
        .every((e) => !e.name.contains(' ') && e.quantity == 1);
    if (kindsOnly && last.length > 1 && singular != plural) {
      final noun = singular.toLowerCase();
      return [
        for (final e in entries.take(entries.length - 1))
          QuickAddEntry('${e.name} $noun'),
        QuickAddEntry(
          [...last.take(last.length - 1), noun].join(' '),
        ),
      ];
    }
  }
  return entries;
}

/// [_singular] for a word as typed, keeping its capitals.
String _singularKeepCase(String word) {
  final lower = word.toLowerCase();
  final singular = _singular(lower);
  if (singular == lower) {
    return word;
  }
  if (lower.endsWith('ies') && singular.endsWith('y')) {
    return '${word.substring(0, word.length - 3)}y';
  }
  return word.substring(0, singular.length);
}

List<QuickAddEntry> _splitList(
  List<_Token> tokens, {
  required bool counted,
}) {
  final groups = <List<_Token>>[[]];
  var sawComma = false;
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    final current = groups.last;
    final next = i + 1 < tokens.length ? tokens[i + 1] : null;
    final nextStartsEntry =
        next != null &&
        !next.quoted &&
        (_listStarters.contains(next.lower) || _isCount(next.lower));
    if (!token.quoted && _listJoiners.contains(token.lower)) {
      if (current.isNotEmpty && (sawComma || nextStartsEntry)) {
        groups.add([]);
        continue;
      }
    }
    if (!token.quoted &&
        _listStarters.contains(token.lower) &&
        current.isNotEmpty &&
        !_listStarters.contains(current.last.lower) &&
        !_linkingWords.contains(current.last.lower) &&
        next != null) {
      groups.add([token]);
      continue;
    }
    current.add(token);
    if (token.comma) {
      sawComma = true;
      groups.add([]);
    }
  }

  final entries = <QuickAddEntry>[];
  for (final group in groups) {
    var start = _skipDeterminers(group, 0);
    var quantity = 1;
    if (counted && start < group.length - 1 && _isCount(group[start].lower)) {
      quantity = int.parse(group[start].lower);
      start = _skipDeterminers(group, start + 1);
    }
    final name = group.sublist(start).map((t) => t.text).join(' ').trim();
    if (name.isNotEmpty) {
      entries.add(QuickAddEntry(_sentenceCase(name), quantity: quantity));
    }
  }
  return entries;
}

bool _isCount(String word) {
  final count = int.tryParse(word);
  return count != null && count > 0 && count < 100000;
}

/// The words of [input] in order; double-quoted runs stay one literal token.
List<_Token> _tokenize(String input) {
  final tokens = <_Token>[];
  final pattern = RegExp(r'["“”]([^"“”]*)["“”]?|(\S+)');
  for (final match in pattern.allMatches(input)) {
    final quoted = match.group(1);
    if (quoted != null) {
      final text = quoted.trim();
      if (text.isNotEmpty) {
        tokens.add(_Token(text, quoted: true));
      }
      continue;
    }
    final raw = match.group(2)!;
    final word = raw.replaceAll(RegExp(r'^[,.;:!?]+|[,.;:!?]+$'), '');
    final comma = raw.endsWith(',') || raw.endsWith(';');
    final colon = raw.endsWith(':');
    if (word.isNotEmpty) {
      tokens.add(_Token(word, comma: comma, colon: colon));
    } else if (tokens.isNotEmpty) {
      tokens.last
        ..comma = tokens.last.comma || comma
        ..colon = tokens.last.colon || colon;
    }
  }
  return tokens;
}

int _skipDeterminers(List<_Token> tokens, int start) {
  var i = start;
  while (i < tokens.length - 1 &&
      !tokens[i].quoted &&
      _determiners.contains(tokens[i].lower)) {
    i++;
  }
  // A lone trailing determiner ("add my") is still filler, not a name.
  if (i == tokens.length - 1 &&
      !tokens[i].quoted &&
      _determiners.contains(tokens[i].lower)) {
    i++;
  }
  return i;
}

String _sentenceCase(String value) {
  if (value.isEmpty) {
    return value;
  }
  return value[0].toUpperCase() + value.substring(1);
}

class _Token {
  _Token(
    this.text, {
    this.quoted = false,
    this.comma = false,
    this.colon = false,
  }) : lower = text.toLowerCase();

  final String text;
  final String lower;
  final bool quoted;

  /// Followed by a comma, which ends a list entry.
  bool comma;

  /// Followed by a colon: "3 pendants: jasper, onyx…".
  bool colon;
}

/// Lowercase, punctuation-free, filler-free, roughly singular form used to
/// compare a typed name with a stored one.
String normalizeQuickAddName(String value) {
  final words = value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  while (words.length > 1 && _determiners.contains(words.first)) {
    words.removeAt(0);
  }
  return words.map(_singular).join(' ');
}

String _singular(String word) {
  if (word.length > 4 && word.endsWith('ies')) {
    return '${word.substring(0, word.length - 3)}y';
  }
  if (word.length > 3 &&
      word.endsWith('es') &&
      (word.endsWith('xes') ||
          word.endsWith('ches') ||
          word.endsWith('shes'))) {
    return word.substring(0, word.length - 2);
  }
  if (word.length > 3 && word.endsWith('s') && !word.endsWith('ss')) {
    return word.substring(0, word.length - 1);
  }
  return word;
}
