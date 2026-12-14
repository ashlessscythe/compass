/// Reads one spoken sentence into a [VoiceIntent]. Deterministic and
/// on-device, like the quick add parser it hands "add …" sentences to.
///
/// It only accepts phrasings it knows, so side-talk ("yeah, I'll be right
/// there") comes back as [VoiceIntentKind.unknown] and is ignored rather
/// than acted on.
library;

import 'package:compass/features/quick_add/domain/quick_add_parser.dart';

enum VoiceIntentKind {
  add,
  goTo,
  goBack,
  goHome,
  look,
  whereAmI,
  whatsIn,
  describe,
  whereIs,

  /// "Move the ring to the black case": [VoiceIntent.subject] is the thing,
  /// [VoiceIntent.target] where it goes. Always confirmed first.
  move,

  /// "Update the description (of the red Nikes)": walk through its details.
  /// [VoiceIntent.subject] is null when no thing was named, and "it" when
  /// it points back at the last thing talked about.
  editDetails,
  help,
  repeat,
  stop,
  cancel,
  unknown,
}

class VoiceIntent {
  const VoiceIntent(this.kind, {this.subject, this.target, this.text = ''});

  final VoiceIntentKind kind;

  /// Where a move goes: "the bin in the garage" → "bin in the garage".
  final String? target;

  /// The name the sentence is about: "the black case" → "black case".
  final String? subject;

  /// The cleaned sentence (fillers off, number words as digits).
  final String text;

  bool get isCommand =>
      kind != VoiceIntentKind.unknown && kind != VoiceIntentKind.cancel;
}

const _numberWords = {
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

const _spokenNumbers = [
  'zero',
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
];

/// "3" → "three" for speech; larger numbers stay digits.
String spokenNumber(int n) =>
    n >= 0 && n < _spokenNumbers.length ? _spokenNumbers[n] : '$n';

/// Polite openers dropped before reading the rest: "let's add…",
/// "can you tell me what's in…".
final _leadingFiller = RegExp(
  '^(?:(?:ok(?:ay)?|alright|all right|so|now|hey compass|compass|hey|'
  'um+|uh+|and|then|also|next|please|'
  "let'?s|let us|can you|could you|would you|will you|i want to|"
  "i'?d like to|i would like to|i need to|go ahead and|help me|"
  r'i wanna|we need to|we want to)[\s,]+)+',
  caseSensitive: false,
);
final _trailingFiller = RegExp(
  r'[\s,]+(?:please|thanks|thank you|for me|now)$',
  caseSensitive: false,
);

/// Splits what was heard into sentences: "Go to the bedroom. What do you
/// see?" is two. Recognisers don't always punctuate, so a question that
/// starts mid-sentence ("go to the bedroom what do you see") also splits.
List<String> splitVoiceSentences(String heard) {
  final parts = heard
      .split(RegExp(r'(?<=[.?!])\s+|\s+(?:and then|then)\s+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  final out = <String>[];
  final question = RegExp(
    r"\s+(?=(?:what do you see|what can you see|what'?s here|what is here|"
    r"what'?s in |what is in |where am i|look around)\b)",
    caseSensitive: false,
  );
  for (final part in parts) {
    out.addAll(
      part.split(question).map((s) => s.trim()).where((s) => s.isNotEmpty),
    );
  }
  return out;
}

/// Lowercase-insensitive cleanup shared by every reading: fillers off, end
/// punctuation off, "what's" kept, number words before a noun as digits.
String cleanVoiceText(String sentence) {
  var text = sentence
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'[.?!]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  for (var i = 0; i < 3; i++) {
    final before = text;
    text = text
        .replaceFirst(_leadingFiller, '')
        .replaceFirst(
          _trailingFiller,
          '',
        );
    if (text == before) {
      break;
    }
  }
  return _digitsForNumberWords(text);
}

/// "add three rings and two pendants" → "add 3 rings and 2 pendants". Only
/// a number word that starts an entry changes, so "Ring of Three Wishes"
/// keeps its name.
String _digitsForNumberWords(String text) {
  final words = text.split(' ');
  for (var i = 0; i < words.length - 1; i++) {
    final bare = words[i].toLowerCase().replaceAll(RegExp(r'[,;:]$'), '');
    final value = _numberWords[bare];
    if (value == null) {
      continue;
    }
    final previous = i == 0 ? '' : words[i - 1].toLowerCase();
    final startsEntry =
        i == 0 ||
        previous.endsWith(',') ||
        previous == 'and' ||
        previous == 'plus' ||
        itemVerbs.contains(previous) ||
        containerVerbs.contains(previous);
    if (startsEntry) {
      words[i] = words[i].replaceFirst(
        RegExp(bare, caseSensitive: false),
        '$value',
      );
    }
  }
  return words.join(' ');
}

String _stripArticles(String value) {
  return value
      .replaceFirst(
        RegExp(
          r'^(?:the|my|a|an|our|that|this|those|these|all|all the|all my)\s+',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
}

/// Words that point at something instead of naming it. A sentence about
/// "that" or "it" is side-talk, not a name to add or look up.
const _pointingWords = {
  'it',
  'that',
  'this',
  'those',
  'these',
  'them',
  'there',
  'here',
  'him',
  'her',
  'you',
  'me',
  'everything',
  'something',
  'stuff',
  'one',
};

bool _isPointing(String subject) {
  final words = subject.toLowerCase().split(RegExp(r'\s+'));
  return words.every(_pointingWords.contains);
}

/// Words left over from "put that down", "put it away": never a name.
const _particles = {
  'down',
  'up',
  'away',
  'over',
  'back',
  'out',
  'off',
  'on',
  'aside',
  'together',
  'there',
  'here',
  'it',
  'them',
};

/// Whether an "add/put …" sentence is about something unnamed: "put that
/// down", "put it over there", "save it".
bool _isUnnamedAdd(String lower, QuickAddCommand command) {
  final words = lower.split(' ');
  if (words.length > 1 &&
      const {'it', 'them', 'that', 'those', 'these'}.contains(words[1]) &&
      (words.length == 2 || _particles.contains(words[2]))) {
    return true;
  }
  return command.entries.any((e) {
    final name = e.name.toLowerCase();
    return _isPointing(name) || name.split(' ').every(_particles.contains);
  });
}

VoiceIntent _subjectIntent(VoiceIntentKind kind, String raw, String text) {
  final subject = _stripArticles(raw.replaceAll(RegExp(r'[,;:]+$'), ''));
  if (subject.isEmpty || _isPointing(subject)) {
    return VoiceIntent(VoiceIntentKind.unknown, text: text);
  }
  return VoiceIntent(kind, subject: subject, text: text);
}

final _rules = <(RegExp, VoiceIntentKind)>[
  (
    RegExp(
      '^(?:stop|stop listening|exit|quit|goodbye|good bye|bye|'
      "that'?s all|that is all|that'?s it|i'?m done|we'?re done|"
      r'done|close|end|turn off|bye compass)$',
    ),
    VoiceIntentKind.stop,
  ),
  (
    RegExp(r'^(?:cancel|never ?mind|forget it|forget that|scratch that)$'),
    VoiceIntentKind.cancel,
  ),
  (
    RegExp(
      '^(?:help|what can i say|what can you do|how does this work|'
      r'what do i say)$',
    ),
    VoiceIntentKind.help,
  ),
  (
    RegExp(
      '^(?:repeat|repeat that|say that again|say again|what did you say|'
      r'come again|pardon|sorry what)$',
    ),
    VoiceIntentKind.repeat,
  ),
  (
    RegExp(
      '^(?:what do you see|what can you see|look|look around|'
      "what'?s here|what is here|what'?s in here|what is in here|"
      "what'?s around|what'?s around me|what do we have here|"
      "what do i have here|what'?s inside|what is inside|"
      r'list everything|what have we got)$',
    ),
    VoiceIntentKind.look,
  ),
  (
    RegExp(r'^(?:where am i|where are we|where are you)$'),
    VoiceIntentKind.whereAmI,
  ),
  (
    RegExp(
      '^(?:go |take me |head )?(?:home|to the top|back to the start|'
      r'back to the beginning|start over)$',
    ),
    VoiceIntentKind.goHome,
  ),
  (
    RegExp(
      '^(?:go back|back|go up|up|go up a level|up a level|go out|'
      r'get out|step out|leave|back out)$',
    ),
    VoiceIntentKind.goBack,
  ),
];

final _move = RegExp(
  r'^(?:move|relocate|transfer|shift)\s+(.+?)\s+'
  r'(?:over to|over into|back to|back into|to|into|in|inside|onto|on)\s+(.+)$',
);
final _goTo = RegExp(
  '^(?:go|take me|head|walk|navigate|switch|jump)'
  r'(?: over| back)?(?: to| into| in| inside| at)?\s+(.+)$',
);
final _whatsIn = RegExp(
  "^(?:what'?s|whats|what is|what all is|what do i have|what have i got|"
  "what do we have|what have we got|what'?s left|show me what'?s|"
  "tell me what'?s|list|list what'?s|show me|show)"
  r'\s+(?:in|inside|inside of|on|in side)\s+(.+)$',
);
final _whatsInFallback = RegExp(
  '^(?:list|show me|show|open|open up|look|peek|check)'
  r'(?: in| into| inside| inside of| at)?\s+(.+)$',
);
final _describe = RegExp(
  "^(?:what'?s|whats|what is|what are|tell me about|tell me more about|"
  'describe|what about|details for|details on|read me|read out|'
  r'more about|info on|what do you know about)\s+(.+)$',
);
final _whereIs = RegExp(
  "^(?:where'?s|wheres|where is|where are|where did i put|"
  "where'?d i put|where did i leave|find|locate|look for|"
  r'do i have|do we have)\s+(.+?)(?:\s+(?:go|at|again))?$',
);

/// Reads one sentence. [sentence] may still carry fillers and punctuation.
VoiceIntent parseVoiceIntent(String sentence) {
  final text = cleanVoiceText(sentence);
  final lower = text.toLowerCase().replaceAll(RegExp('[,;:]'), '').trim();
  if (lower.isEmpty) {
    return const VoiceIntent(VoiceIntentKind.unknown);
  }

  for (final (pattern, kind) in _rules) {
    if (pattern.hasMatch(lower)) {
      return VoiceIntent(kind, text: text);
    }
  }

  // Before adds, so "add details to the necklace" isn't a new item.
  final edit = parseEditRequest(lower);
  if (edit != null) {
    return VoiceIntent(
      VoiceIntentKind.editDetails,
      subject: edit.isEmpty ? null : edit,
      text: text,
    );
  }

  final move = _move.firstMatch(lower);
  if (move != null) {
    final subject = _stripArticles(move.group(1)!);
    final target = _stripArticles(move.group(2)!);
    if (subject.isNotEmpty &&
        target.isNotEmpty &&
        !_isPointing(target) &&
        (!_isPointing(subject) || subject == 'it')) {
      return VoiceIntent(
        VoiceIntentKind.move,
        subject: subject,
        target: target,
        text: text,
      );
    }
  }

  // "Add …", "put …", "make …": the quick add parser takes it from here.
  final firstWord = lower.split(' ').first;
  if (itemVerbs.contains(firstWord) || containerVerbs.contains(firstWord)) {
    final command = parseQuickAdd(text);
    if (command == null || _isUnnamedAdd(lower, command)) {
      return VoiceIntent(VoiceIntentKind.unknown, text: text);
    }
    return VoiceIntent(VoiceIntentKind.add, text: text);
  }

  final whatsIn = _whatsIn.firstMatch(lower);
  if (whatsIn != null) {
    return _subjectIntent(VoiceIntentKind.whatsIn, whatsIn.group(1)!, text);
  }
  final whereIs = _whereIs.firstMatch(lower);
  if (whereIs != null) {
    return _subjectIntent(VoiceIntentKind.whereIs, whereIs.group(1)!, text);
  }
  final goTo = _goTo.firstMatch(lower);
  if (goTo != null) {
    return _subjectIntent(VoiceIntentKind.goTo, goTo.group(1)!, text);
  }
  final listing = _whatsInFallback.firstMatch(lower);
  if (listing != null) {
    return _subjectIntent(VoiceIntentKind.whatsIn, listing.group(1)!, text);
  }
  final describe = _describe.firstMatch(lower);
  if (describe != null) {
    final subject = describe.group(1)!;
    // "What's going on", "what's up": talk, not a thing.
    if (RegExp(
      '^(?:up|going on|happening|wrong|that|this|next|new|the time|'
      r'the matter|for dinner|for lunch)\b',
    ).hasMatch(subject)) {
      return VoiceIntent(VoiceIntentKind.unknown, text: text);
    }
    return _subjectIntent(VoiceIntentKind.describe, subject, text);
  }

  return VoiceIntent(VoiceIntentKind.unknown, text: text);
}

final _editDetails = RegExp(
  r'^(?:(?:let'
  "'"
  r's|can we|can you|could you|i want to|i'
  "'"
  r'd like to)\s+)?'
  r'(?:update[sd]?|edit|change|fill in|fill out|add|set|enter|put in|record|'
  r'do|write)\s+'
  r'(?:the\s+|its\s+|some\s+|more\s+|a\s+)?'
  r'(?:description|descriptors?|details?|info|information|specs|'
  r'attributes)'
  r'(?:\s+(?:of|for|on|to|about)\s+(.+))?$',
);

final _editThing = RegExp(r'^(?:edit|update[sd]?)\s+(.+)$');

/// "the necklace's description", "necklace details" → "necklace".
final _trailingDetails = RegExp(
  r"(?:'s|’s|s')?\s+(?:description|descriptors?|details?|info|information|"
  r'specs|attributes)$',
);

/// The thing an edit request names: "" for "update the description",
/// "it" for "edit it", "red nikes" for "update the description of the red
/// Nikes" or "edit the red nikes"; null when it isn't an edit request.
String? parseEditRequest(String lower) {
  // A bare "update" or "edit (it)": the walk starts by asking what.
  final bare = _bareEdit.firstMatch(lower);
  if (bare != null) {
    return bare.group(1) == null ? '' : 'it';
  }
  final match = _editDetails.firstMatch(lower) ?? _editThing.firstMatch(lower);
  if (match == null) {
    return null;
  }
  final raw = match.group(1);
  if (raw == null) {
    // "Update its details": the thing we were just talking about.
    return RegExp(r'\b(?:its|their)\s').hasMatch(lower) ? 'it' : '';
  }
  final subject = _stripArticles(
    raw
        .replaceAll(RegExp(r'[,;:.!?]+$'), '')
        .replaceFirst(_trailingDetails, ''),
  );
  if (subject.isEmpty) {
    return '';
  }
  return _isPointing(subject) ? 'it' : subject;
}

final _bareEdit = RegExp(
  r'^(?:update|edit|update details|edit details|update the details|'
  r'change details|update description|edit description)'
  r'(\s+(?:it|that|this|them))?$',
);

final _reset = RegExp(
  r'^(?:(?:no|okay|ok|wait|hold on|just|please|let'
  "'"
  r's|lets)\s+)*'
  r'(?:reset|reset everything|reset it|start over|start again|'
  r'start from scratch|begin again|from the top|restart)(?:\s+please)?$',
);

/// "Reset", "start over", "no no, start over": clears whatever voice mode
/// was in the middle of. Never a value for a detail.
bool isVoiceReset(String sentence) => _reset.hasMatch(
  cleanVoiceText(
        sentence,
      )
      .toLowerCase()
      .replaceAll(RegExp(r'[,.!?;:]'), ' ')
      .trim()
      .replaceAll(
        RegExp(r'\s+'),
        ' ',
      ),
);

/// A clear yes or no, or null when the words are neither (or more than a
/// short reply, like "yeah, I'll be right there").
bool? parseYesNo(String sentence) {
  final lower = cleanVoiceText(
    sentence,
  ).toLowerCase().replaceAll(RegExp('[,.!?;:]'), '').trim();
  const yes = {
    'yes',
    'yeah',
    'yep',
    'yup',
    'sure',
    'ok',
    'okay',
    'do it',
    'go ahead',
    'go for it',
    'yes please',
    'please do',
    'correct',
    'right',
    'that is right',
    "that's right",
    'sounds good',
    'make it',
    'confirm',
    'affirmative',
    'yes do it',
    'yeah do it',
    'ok do it',
    'okay do it',
  };
  const no = {
    'no',
    'nope',
    'nah',
    'no thanks',
    'no thank you',
    "don't",
    'do not',
    'not now',
    'cancel',
    'stop',
    'never mind',
    'nevermind',
    'wait',
    'hold on',
  };
  if (yes.contains(lower)) {
    return true;
  }
  if (no.contains(lower)) {
    return false;
  }
  return null;
}

/// "In the black case in the bedroom" → "the black case in the bedroom",
/// ready to hang off an "add … in" sentence. Null when it doesn't read like
/// a place at all.
String? parseWhereAnswer(String sentence) {
  var lower = cleanVoiceText(
    sentence,
  ).toLowerCase().replaceAll(RegExp('[,;:]'), '').trim();
  lower = lower.replaceFirst(
    RegExp(
      '^(?:put (?:it|them)|they go|it goes|they should go|it should go|'
      r'put them|add (?:it|them)|go)\s+',
    ),
    '',
  );
  lower = lower.replaceFirst(
    RegExp(r'^(?:in|into|inside|inside of|to|on|onto|under|at)\s+'),
    '',
  );
  lower = lower.replaceFirst(RegExp(r'^the one\s+(?:in|on|at)\s+'), '');
  final name = _stripArticles(lower);
  if (name.isEmpty || _isPointing(name) || name.split(' ').length > 8) {
    return null;
  }
  return lower;
}

/// Ordinals for picking from a spoken list: "the second one".
int? parseOrdinal(String sentence) {
  final lower = cleanVoiceText(sentence).toLowerCase();
  const ordinals = {
    'first': 0,
    '1st': 0,
    'second': 1,
    '2nd': 1,
    'third': 2,
    '3rd': 2,
    'fourth': 3,
    '4th': 3,
    'last': -1,
  };
  for (final entry in ordinals.entries) {
    if (RegExp('\\b${entry.key}\\b').hasMatch(lower)) {
      return entry.value;
    }
  }
  return null;
}

/// Words a sentence doesn't end on: "add a ring and…", "put it in the…".
const _hangingWords = {
  'and',
  'or',
  'plus',
  'a',
  'an',
  'the',
  'my',
  'our',
  'some',
  'to',
  'in',
  'into',
  'inside',
  'on',
  'onto',
  'under',
  'at',
  'with',
  'of',
  'then',
  'called',
  'named',
  'um',
  'uh',
  'umm',
  'uhh',
  "what's",
  'whats',
  'where',
  'is',
};

/// Whether [heard] stops mid-sentence, so a pause shouldn't end the turn.
bool looksUnfinished(String heard) {
  final text = heard.trim();
  if (text.isEmpty) {
    return false;
  }
  if (RegExp(r'[,:;]$').hasMatch(text)) {
    return true;
  }
  if (RegExp(r'[.?!]$').hasMatch(text)) {
    return false;
  }
  final last = text.split(RegExp(r'\s+')).last.toLowerCase();
  return _hangingWords.contains(last);
}
