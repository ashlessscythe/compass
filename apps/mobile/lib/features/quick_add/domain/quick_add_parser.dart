/// Turns a typed sentence like "make a blue box in the shelf in my kitchen"
/// into a [QuickAddCommand]. Deterministic and offline: a verb picks what to
/// make, prepositions split the sentence into a name and a chain of
/// "where" names, and filler words are dropped.
library;

/// What the sentence asks to create.
enum QuickAddKind { item, container, place }

class QuickAddCommand {
  const QuickAddCommand({
    required this.kind,
    required this.name,
    required this.targets,
    this.quantity = 1,
    this.hasVerb = false,
    this.endsWithPreposition = false,
  });

  final QuickAddKind kind;

  /// The thing being created, in the user's words (first letter raised).
  final String name;

  /// Where it goes, innermost first: "box in shelf in kitchen" gives
  /// `[Shelf, Kitchen]`.
  final List<String> targets;

  final int quantity;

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

  var quantity = 1;
  if (kind == QuickAddKind.item && index < tokens.length) {
    final count = int.tryParse(tokens[index].lower);
    if (count != null && count > 0 && count < 100000) {
      quantity = count;
      index++;
    }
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

  final names = <String>[];
  for (final segment in segments) {
    final start = _skipDeterminers(segment, 0);
    final words = segment.sublist(start).map((t) => t.text).join(' ').trim();
    names.add(words);
  }

  final name = names.first;
  if (name.isEmpty) {
    return null;
  }
  final targets = names
      .skip(1)
      .where((n) => n.isNotEmpty)
      .map(_sentenceCase)
      .toList(growable: false);

  return QuickAddCommand(
    kind: kind,
    name: _sentenceCase(name),
    targets: targets,
    quantity: quantity,
    hasVerb: hasVerb,
    endsWithPreposition: endsWithPreposition,
  );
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
    final word = match
        .group(2)!
        .replaceAll(RegExp(r'^[,.;:!?]+|[,.;:!?]+$'), '');
    if (word.isNotEmpty) {
      tokens.add(_Token(word));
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
  _Token(this.text, {this.quoted = false}) : lower = text.toLowerCase();

  final String text;
  final String lower;
  final bool quoted;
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
