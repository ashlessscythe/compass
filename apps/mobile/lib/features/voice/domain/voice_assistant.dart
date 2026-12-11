import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/quick_add/application/quick_add_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/voice/domain/voice_language.dart';
import 'package:compass/features/voice/domain/voice_phrasing.dart';
import 'package:compass/features/voice/domain/voice_world.dart';

/// Runs a resolved quick add plan (the same service the sheet uses).
typedef VoiceAddRunner =
    Future<Result<QuickAddOutcome>> Function(QuickAddPlan plan);

/// What the assistant says back to one thing it heard.
class VoiceReply {
  const VoiceReply(this.text, {this.end = false}) : ignored = false;

  /// Heard, but not meant for us (side-talk): nothing is said or done.
  const VoiceReply.ignored() : text = null, end = false, ignored = true;

  final String? text;
  final bool ignored;

  /// The person said stop.
  final bool end;
}

/// The hands-free conversation: reads each sentence into an intent, keeps
/// track of where "we" are and of any question it asked ("Where?", "Which
/// one?", "Okay?"), and only acts on clear commands or clear answers.
///
/// Pure apart from [add]: everything it knows comes from [world], read
/// fresh on every turn.
class VoiceAssistant {
  VoiceAssistant({required this.world, required this.add, this.focus});

  final VoiceWorld Function() world;
  final VoiceAddRunner add;

  /// The place or container we're "in" after "go to the bedroom"; null is
  /// the top level.
  QuickAddNode? focus;

  _Pending? _pending;
  String _lastSaid = '';
  int _misses = 0;

  /// Whether the assistant is waiting on an answer to its own question.
  bool get isAsking => _pending != null;

  /// What it says when voice mode opens.
  String greeting() {
    final here = focus == null
        ? ''
        : ' We’re in the ${spokenName(focus!.name)}.';
    return _remember('What are we adding?$here');
  }

  /// Handles one finished utterance, which may hold several sentences.
  Future<VoiceReply> hear(String heard) async {
    final sentences = splitVoiceSentences(heard);
    if (sentences.isEmpty) {
      return const VoiceReply.ignored();
    }
    final said = <String>[];
    var end = false;
    var acted = false;
    for (final s in sentences) {
      final reply = await _hearOne(s);
      if (reply.ignored) {
        continue;
      }
      acted = true;
      if (reply.text != null && reply.text!.isNotEmpty) {
        said.add(reply.text!);
      }
      if (reply.end) {
        end = true;
        break;
      }
      // A question was asked: the rest waits for the answer.
      if (_pending != null) {
        break;
      }
    }
    if (!acted) {
      return _miss();
    }
    _misses = 0;
    return VoiceReply(_remember(said.join(' ')), end: end);
  }

  /// Side-talk is ignored quietly; only after several misses in a row does
  /// a short "didn't catch that" (or the open question again) go out.
  VoiceReply _miss() {
    _misses++;
    if (_misses < 3) {
      return const VoiceReply.ignored();
    }
    _misses = 0;
    final reminder = _pending?.reminder;
    if (reminder != null) {
      return VoiceReply(_remember(reminder));
    }
    return VoiceReply(
      _remember('Sorry, I didn’t catch that. Say “help” for ideas.'),
    );
  }

  String _remember(String text) {
    if (text.isNotEmpty) {
      _lastSaid = text;
    }
    return text;
  }

  Future<VoiceReply> _hearOne(String sentenceText) async {
    final intent = parseVoiceIntent(sentenceText);
    final pending = _pending;

    if (intent.kind == VoiceIntentKind.repeat) {
      return VoiceReply(_lastSaid.isEmpty ? greeting() : _lastSaid);
    }
    if (intent.kind == VoiceIntentKind.stop) {
      _pending = null;
      return const VoiceReply('Okay, bye.', end: true);
    }

    if (pending != null) {
      if (intent.kind == VoiceIntentKind.cancel) {
        _pending = null;
        return const VoiceReply('Okay, never mind.');
      }
      final answered = await pending.answer(sentenceText, intent);
      if (answered != null) {
        // Answered; unless the answer led to a new question, we're done.
        if (identical(_pending, pending)) {
          _pending = null;
        }
        return VoiceReply(answered);
      }
      // Not an answer. A clear new command moves on; anything else is
      // side-talk and the question stays open.
      if (!intent.isCommand) {
        return const VoiceReply.ignored();
      }
      _pending = null;
    }

    switch (intent.kind) {
      case VoiceIntentKind.add:
        return VoiceReply(await _add(intent.text));
      case VoiceIntentKind.goTo:
        return VoiceReply(_goTo(intent.subject!));
      case VoiceIntentKind.goBack:
        return VoiceReply(_goBack());
      case VoiceIntentKind.goHome:
        focus = null;
        return const VoiceReply('Okay, back to the top.');
      case VoiceIntentKind.look:
        return VoiceReply(_look(world().refresh(focus)));
      case VoiceIntentKind.whereAmI:
        return VoiceReply(_whereAmI());
      case VoiceIntentKind.whatsIn:
        return VoiceReply(_whatsIn(intent.subject!));
      case VoiceIntentKind.describe:
        return VoiceReply(_describe(intent.subject!));
      case VoiceIntentKind.whereIs:
        return VoiceReply(_whereIs(intent.subject!));
      case VoiceIntentKind.help:
        return const VoiceReply(
          'You can say: add a ring to the black case. Go to the bedroom. '
          'What do you see? What’s in the black case? What’s the necklace? '
          'Where’s my watch? Say stop when you’re done.',
        );
      case VoiceIntentKind.cancel:
        return const VoiceReply('Okay.');
      case VoiceIntentKind.repeat:
      case VoiceIntentKind.stop:
      case VoiceIntentKind.unknown:
        return const VoiceReply.ignored();
    }
  }

  // ---------------------------------------------------------------- adding

  QuickAddScope get _scope {
    final f = world().refresh(focus);
    if (f == null) {
      return const QuickAddScope.home();
    }
    return f.kind == QuickAddNodeKind.container
        ? QuickAddScope(containerId: f.id)
        : QuickAddScope(locationId: f.id);
  }

  Future<String> _add(String text) async {
    final parsed = parseQuickAdd(text);
    if (parsed == null) {
      return 'What should I add?';
    }
    return _advanceAdd(spreadSpokenNoun(parsed), const {});
  }

  /// Moves an add along: asks where, asks which one, confirms anything
  /// new, then adds and says so.
  Future<String> _advanceAdd(
    QuickAddCommand command,
    Map<int, String> pins,
  ) async {
    final w = world();
    final plan = w.resolver.resolve(command, scope: _scope, pins: pins);
    final many = command.isList || command.quantity > 1;

    if (plan.needsWhere) {
      _pending = _WherePending(
        question: many ? 'Where do they go?' : 'Where?',
        onAnswer: (answer) => _answerWhere(command, answer),
      );
      return _pending!.question;
    }

    if (plan.needsChoice) {
      final step = plan.steps.firstWhere(
        (s) => s.status == QuickAddStepStatus.choose,
      );
      return _askWhich(
        step.candidates,
        name: step.name,
        onPick: (node) =>
            _advanceAdd(command, {...pins, step.segment: node.key}),
      );
    }

    final problem = plan.problem;
    if (problem != null) {
      return problem.replaceAll(RegExp('[“”]'), '');
    }

    final existing = plan.existingSubject;
    if (existing != null) {
      return 'You already have ${withArticle(spokenName(existing.name))} '
          'there.';
    }

    final creates = plan.steps
        .where((s) => s.status == QuickAddStepStatus.create)
        .toList();
    if (creates.isNotEmpty || command.kind != QuickAddKind.item) {
      final question = _confirmQuestion(plan, creates);
      _pending = _ConfirmPending(
        question: question,
        onYes: () => _run(plan),
      );
      return question;
    }
    return _run(plan);
  }

  String _confirmQuestion(QuickAddPlan plan, List<QuickAddStep> creates) {
    final command = plan.command;
    final firstExisting = plan.steps
        .where((s) => s.status == QuickAddStepStatus.existing)
        .lastOrNull;
    final known = firstExisting?.node ?? plan.anchor;
    final under = known == null ? '' : ' in the ${spokenName(known.name)}';
    if (creates.isEmpty) {
      final what = joinSpoken([
        for (final e in command.entries) withArticle(spokenName(e.name)),
      ]);
      return 'Make $what$under?';
    }
    final newNames = joinSpoken([
      for (final s in creates) withArticle(spokenName(s.name)),
    ]);
    if (command.kind == QuickAddKind.item) {
      return 'There’s no ${spokenName(creates.last.name)} yet. '
          'Make $newNames$under and put it there?';
    }
    final what = joinSpoken([
      for (final e in command.entries) withArticle(spokenName(e.name)),
    ]);
    return 'I’ll make $newNames$under, then $what in it. Okay?';
  }

  Future<String?> _answerWhere(QuickAddCommand command, String answer) async {
    final where = parseWhereAnswer(answer);
    if (where == null) {
      return null;
    }
    final targets = parseQuickAdd('add x in $where')?.targets ?? const [];
    if (targets.isEmpty) {
      return null;
    }
    final next = QuickAddCommand(
      kind: command.kind,
      entries: command.entries,
      targets: targets,
      hasVerb: true,
    );
    final plan = world().resolver.resolve(next, scope: _scope);
    // Side-talk guard: the answer has to name something that exists, or
    // clearly say where ("in a new box in the garage").
    final namesSomething = plan.steps.any(
      (s) =>
          s.status == QuickAddStepStatus.existing ||
          s.status == QuickAddStepStatus.choose,
    );
    final saysWhere = RegExp(
      r'^\s*(?:in|into|inside|to|on|onto|under|at)\b',
      caseSensitive: false,
    ).hasMatch(cleanVoiceText(answer));
    if (!namesSomething && !saysWhere) {
      return null;
    }
    _pending = null;
    return _advanceAdd(next, const {});
  }

  Future<String> _run(QuickAddPlan plan) async {
    _pending = null;
    final result = await add(plan);
    final outcome = result.valueOrNull;
    if (outcome == null) {
      return 'Sorry, that didn’t work: ${result.failureOrNull?.message}.';
    }
    final w = world();
    final where = outcome.whereLabel == null
        ? ''
        : ' to the ${spokenName(outcome.whereLabel!)}';
    if (outcome.kind != QuickAddKind.item) {
      return 'Done. Made ${withArticle(spokenName(outcome.name))}$where.';
    }
    final summary = outcome.assets.isEmpty
        ? spokenName(outcome.name)
        : summarizeItems(outcome.assets, w.voice);
    return 'Added. ${sentence(summary)}$where.';
  }

  // ------------------------------------------------------------ choosing

  /// "You have two black cases: garage and bedroom. Which one?"
  String _askWhich(
    List<QuickAddNode> candidates, {
    required String name,
    required Future<String> Function(QuickAddNode node) onPick,
  }) {
    final labels = _tellApart(candidates);
    final count = spokenNumber(candidates.length);
    final question =
        'You have $count ${pluralName(name)}: ${joinSpoken(labels)}. '
        'Which one?';
    _pending = _ChoicePending(
      question: question,
      labels: labels,
      onPick: (i) => onPick(candidates[i]),
      onDone: () => _pending = null,
    );
    return question;
  }

  /// The shortest bit of each candidate's path that tells them apart:
  /// "garage" and "bedroom" for two black cases.
  List<String> _tellApart(List<QuickAddNode> nodes) {
    final w = world();
    final chains = [
      for (final n in nodes)
        w.chainOf(n).map((c) => spokenName(c.name)).toList(),
    ];
    for (var depth = 1; depth <= 3; depth++) {
      final labels = [
        for (final c in chains)
          c.isEmpty ? 'the top level' : c.take(depth).join(' in the '),
      ];
      if (labels.toSet().length == labels.length) {
        return labels;
      }
    }
    return [
      for (var i = 0; i < nodes.length; i++)
        const [
              'the first',
              'the second',
              'the third',
              'the fourth',
            ].elementAtOrNull(i) ??
            'number ${i + 1}',
    ];
  }

  /// Same, for items with the same or similar names.
  String _askWhichItem(
    List<Asset> items, {
    required String name,
    required Future<String> Function(Asset item) onPick,
  }) {
    final w = world();
    final names = items.map((a) => spokenName(a.name)).toList();
    final List<String> labels;
    if (names.toSet().length == names.length) {
      labels = names;
    } else {
      labels = [
        for (final a in items)
          () {
            final chain = w.chainOfAsset(a);
            return chain.isEmpty
                ? 'the loose one'
                : 'the one in ${spokenWhere(chain, depth: 1)}';
          }(),
      ];
    }
    final count = spokenNumber(items.length);
    final question =
        'You have $count ${pluralName(name)}: ${joinSpoken(labels)}. '
        'Which one?';
    _pending = _ChoicePending(
      question: question,
      labels: labels,
      onPick: (i) => onPick(items[i]),
      onDone: () => _pending = null,
    );
    return question;
  }

  // ---------------------------------------------------------- navigating

  String _goTo(String subject) {
    final w = world();
    final nodes = w.findNodes(subject, focus: w.refresh(focus));
    if (nodes.isEmpty) {
      return 'I can’t find ${withArticle(subject)}.';
    }
    if (nodes.length > 1) {
      return _askWhich(
        nodes,
        name: subject,
        onPick: (node) async => _enter(node),
      );
    }
    return _enter(nodes.single);
  }

  String _enter(QuickAddNode node) {
    focus = node;
    return 'Okay, in the ${spokenName(node.name)}.';
  }

  String _goBack() {
    final w = world();
    final current = w.refresh(focus);
    if (current == null) {
      return 'We’re already at the top.';
    }
    final parent = w.parentOf(current);
    focus = parent;
    return parent == null
        ? 'Okay, back to the top.'
        : 'Okay, back in the ${spokenName(parent.name)}.';
  }

  String _whereAmI() {
    final w = world();
    final current = w.refresh(focus);
    if (current == null) {
      return 'We’re at the top, with all your places.';
    }
    return 'We’re in ${spokenWhere([current, ...w.chainOf(current)], depth: 3)}.';
  }

  /// "I see a shelf, a closet and a black case."
  String _look(QuickAddNode? node) {
    final w = world();
    final contents = w.contentsOf(node);
    if (contents.nodes.isEmpty && contents.items.isEmpty) {
      return node == null
          ? 'Nothing here yet. Try “add a box to the bedroom”.'
          : 'The ${spokenName(node.name)} is empty.';
    }
    final parts = <String>[
      if (contents.nodes.isNotEmpty) summarizeNodes(contents.nodes),
      if (contents.items.isNotEmpty) _itemsOrCount(contents.items),
    ];
    return 'I see ${parts.join(', and ')}.';
  }

  String _whatsIn(String subject) {
    final w = world();
    final current = w.refresh(focus);
    final nodes = w.findNodes(subject, focus: current);
    if (nodes.isEmpty) {
      // "What's in my ring box" when it is an item: describe it.
      final items = w.findItems(subject, focus: current);
      if (items.isNotEmpty) {
        return _describe(subject);
      }
      return 'I can’t find ${withArticle(subject)}.';
    }
    if (nodes.length > 1) {
      return _askWhich(
        nodes,
        name: subject,
        onPick: (node) async => _openAndList(node),
      );
    }
    return _openAndList(nodes.single);
  }

  /// Lists [node] and moves there, so "what's the necklace" next looks
  /// inside it first.
  String _openAndList(QuickAddNode node) {
    final w = world();
    focus = node;
    final contents = w.contentsOf(node);
    if (contents.nodes.isEmpty && contents.items.isEmpty) {
      return 'The ${spokenName(node.name)} is empty.';
    }
    if (_totalOf(contents.items) > maxListed) {
      final also = contents.nodes.isEmpty
          ? ''
          : ', plus ${summarizeNodes(contents.nodes)}';
      return 'The ${spokenName(node.name)} has '
          '${_itemsOrCount(contents.items)}$also.';
    }
    final parts = <String>[
      if (contents.items.isNotEmpty) summarizeItems(contents.items, w.voice),
      if (contents.nodes.isNotEmpty) summarizeNodes(contents.nodes),
    ];
    return 'You have ${parts.join(', and ')}.';
  }

  /// Up to this many things are named outright; more are only counted
  /// until "more details" asks for the breakdown (Tony, 2026-12-11).
  static const maxListed = 3;

  int _totalOf(List<Asset> items) =>
      items.fold(0, (sum, a) => sum + a.quantity);

  /// "3 rings and a necklace", or past [maxListed] just "7 pieces", with
  /// the breakdown ready for "more details".
  String _itemsOrCount(List<Asset> items) {
    final voice = world().voice;
    final total = _totalOf(items);
    if (total <= maxListed) {
      return summarizeItems(items, voice);
    }
    _pending = _DetailsPending(
      onDetails: () => 'You have ${summarizeItems(items, voice, maxParts: 8)}.',
    );
    return '$total ${voice.itemNounPlural}';
  }

  // ------------------------------------------------------------ describing

  String _describe(String subject) {
    final w = world();
    final current = w.refresh(focus);
    final items = w.findItems(subject, focus: current);
    if (items.isEmpty) {
      final nodes = w.findNodes(subject, focus: current);
      if (nodes.isNotEmpty) {
        return _whatsIn(subject);
      }
      return 'I can’t find ${withArticle(subject)}.';
    }
    if (items.length > 1) {
      return _askWhichItem(
        items,
        name: subject,
        onPick: (item) async => _say(item),
      );
    }
    return _say(items.single);
  }

  String _say(Asset item) {
    final w = world();
    return describeAsset(item, pack: w.pack, chain: w.chainOfAsset(item));
  }

  String _whereIs(String subject) {
    final w = world();
    final items = w.findItems(subject);
    if (items.isEmpty) {
      final nodes = w.findNodes(subject);
      if (nodes.isEmpty) {
        return 'I can’t find ${withArticle(subject)}.';
      }
      final lines = [
        for (final n in nodes.take(3))
          () {
            final chain = w.chainOf(n);
            return chain.isEmpty
                ? 'the ${spokenName(n.name)} is at the top level'
                : 'the ${spokenName(n.name)} is in ${spokenWhere(chain)}';
          }(),
      ];
      return '${sentence(joinSpoken(lines))}.';
    }
    String line(Asset a) {
      final chain = w.chainOfAsset(a);
      final name = spokenName(a.name);
      return chain.isEmpty
          ? '$name isn’t put anywhere'
          : '$name is in ${spokenWhere(chain)}';
    }

    if (items.length == 1) {
      return '${sentence(line(items.single))}.';
    }
    final shown = items.take(3).map(line).toList();
    final more = items.length > 3 ? ' and ${items.length - 3} more' : '';
    return 'You have ${items.length} ${pluralName(subject)}. '
        '${sentence(joinSpoken(shown))}$more.';
  }
}

/// "3 rings, a diamond, a gemstone and a pearl": said aloud, a counted
/// plural followed by exactly that many one-word kinds is one shared noun,
/// like the typed "3 rings: diamond, gemstone and pearl".
QuickAddCommand spreadSpokenNoun(QuickAddCommand command) {
  final entries = command.entries;
  if (command.kind != QuickAddKind.item || entries.length < 3) {
    return command;
  }
  final head = entries.first;
  final kinds = entries.skip(1).toList();
  final headWords = head.name.split(' ');
  final noun = normalizeQuickAddName(headWords.last);
  final isPlural = headWords.last.toLowerCase() != noun;
  final simpleKinds = kinds.every(
    (e) => !e.name.contains(' ') && e.quantity == 1,
  );
  if (head.quantity != kinds.length || !isPlural || !simpleKinds) {
    return command;
  }
  final prefix = headWords.length > 1
      ? '${headWords.take(headWords.length - 1).join(' ').toLowerCase()} '
      : '';
  return QuickAddCommand(
    kind: command.kind,
    entries: [
      for (final k in kinds) QuickAddEntry('${k.name} $prefix$noun'),
    ],
    targets: command.targets,
    hasVerb: command.hasVerb,
    endsWithPreposition: command.endsWithPreposition,
  );
}

// ------------------------------------------------------------- pending

sealed class _Pending {
  _Pending(this.question);

  final String question;

  /// Said again after a few misses; null to just say "didn't catch that".
  String? get reminder => question;

  /// The reply when [heard] answers this question, else null (side-talk or
  /// a new command, which the caller sorts out).
  Future<String?> answer(String heard, VoiceIntent intent);
}

class _WherePending extends _Pending {
  _WherePending({required String question, required this.onAnswer})
    : super(question);

  final Future<String?> Function(String answer) onAnswer;

  @override
  String get reminder =>
      '$question Say a place or container, like the '
      'black case in the bedroom.';

  @override
  Future<String?> answer(String heard, VoiceIntent intent) {
    // A full command is not an answer to "Where?".
    if (intent.isCommand) {
      return Future.value();
    }
    return onAnswer(heard);
  }
}

class _ChoicePending extends _Pending {
  _ChoicePending({
    required String question,
    required this.labels,
    required this.onPick,
    required this.onDone,
  }) : super(question);

  final List<String> labels;
  final Future<String> Function(int index) onPick;
  final void Function() onDone;

  @override
  Future<String?> answer(String heard, VoiceIntent intent) async {
    final index = _match(heard);
    if (index == null) {
      return null;
    }
    onDone();
    return onPick(index);
  }

  int? _match(String heard) {
    final ordinal = parseOrdinal(heard);
    if (ordinal != null) {
      final i = ordinal < 0 ? labels.length - 1 : ordinal;
      return i < labels.length ? i : null;
    }
    var said = cleanVoiceText(heard).toLowerCase();
    said = said
        .replaceFirst(
          RegExp(
            '^(?:the one|it'
            "'"
            r's the one|that one|the)\s+',
          ),
          '',
        )
        .replaceFirst(RegExp(r'^(?:in|inside|on|at|from)\s+'), '');
    final wanted = normalizeQuickAddName(said);
    if (wanted.isEmpty || wanted.split(' ').length > 6) {
      return null;
    }
    var best = 0.0;
    final hits = <int>[];
    for (var i = 0; i < labels.length; i++) {
      final label = normalizeQuickAddName(
        labels[i].replaceFirst(RegExp('^the one in '), ''),
      );
      var score = quickAddMatchScore(wanted, label);
      // "Bedroom" picks "dresser in the bedroom".
      if (score == 0 &&
          wanted.length >= 3 &&
          label.split(' ').toSet().containsAll(wanted.split(' '))) {
        score = 0.6;
      }
      if (score > best) {
        best = score;
        hits
          ..clear()
          ..add(i);
      } else if (score == best && score > 0) {
        hits.add(i);
      }
    }
    return hits.length == 1 ? hits.single : null;
  }
}

/// After a count ("The black case has 7 pieces"), "more details" breaks it
/// down. Anything else just moves on.
class _DetailsPending extends _Pending {
  _DetailsPending({required this.onDetails}) : super('');

  final String Function() onDetails;

  static final _asks = RegExp(
    r"^(?:more|more details?|details|what are they|what are those|"
    r"what'?s in it|what is in it|break it down|break them down|"
    r"break that down|list them|list them all|name them|read them|"
    r"read them out|tell me more|which ones|what kinds?|like what|"
    r"such as|go on|and|show me|yes|yeah|yep|sure|ok|okay)$",
  );

  @override
  String? get reminder => null;

  @override
  Future<String?> answer(String heard, VoiceIntent intent) async {
    final said = cleanVoiceText(
      heard,
    ).toLowerCase().replaceAll(RegExp(r'[,.!?;:]'), '').trim();
    return _asks.hasMatch(said) ? onDetails() : null;
  }
}

class _ConfirmPending extends _Pending {
  _ConfirmPending({required String question, required this.onYes})
    : super(question);

  final Future<String> Function() onYes;

  @override
  String get reminder => '$question Say yes or no.';

  @override
  Future<String?> answer(String heard, VoiceIntent intent) async {
    final yes = parseYesNo(heard);
    if (yes == null) {
      return null;
    }
    if (!yes) {
      return 'Okay, I won’t.';
    }
    return onYes();
  }
}
