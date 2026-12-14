import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assist/domain/assist_command.dart';
import 'package:compass/features/assist/domain/assist_details.dart';
import 'package:compass/features/assist/domain/assist_fallback.dart';
import 'package:compass/features/assist/domain/assist_request.dart';
import 'package:compass/features/quick_add/application/quick_add_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/voice/domain/voice_editing.dart';
import 'package:compass/features/voice/domain/voice_language.dart';
import 'package:compass/features/voice/domain/voice_phrasing.dart';
import 'package:compass/features/voice/domain/voice_style.dart';
import 'package:compass/features/voice/domain/voice_world.dart';

/// Runs a resolved quick add plan (the same service the sheet uses).
typedef VoiceAddRunner =
    Future<Result<QuickAddOutcome>> Function(QuickAddPlan plan);

/// Saves a change to one item: [change] gets the stored item and returns
/// it updated.
typedef VoiceItemUpdater =
    Future<Result<Asset>> Function(String id, Asset Function(Asset) change);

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
  VoiceAssistant({
    required this.world,
    required this.add,
    this.update,
    this.focus,
    this.style = VoiceStyle.normal,
    this.editing,
    this.fallback,
  });

  /// Smart understanding: asked only when the rules can't read a turn.
  /// Null turns it off.
  final AssistFallback? fallback;

  /// Opened from an item's page: start on its details.
  final Asset? editing;

  final VoiceWorld Function() world;
  final VoiceAddRunner add;

  /// Saves details set by voice; null turns detail editing off.
  final VoiceItemUpdater? update;

  /// How wordy replies are (Settings › Voice › Speaking style).
  VoiceStyle style;

  /// The thing last added, described or edited, for "edit it".
  Asset? _lastItem;

  /// The place or container we're "in" after "go to the bedroom"; null is
  /// the top level.
  QuickAddNode? focus;

  _Pending? _pending;

  /// Details and notes the smart fallback heard with an add ("medium, a
  /// little tear on the cuff"), saved once the add goes through.
  AssistDetails? _smartDetails;

  /// "Today's smart help is used up" is said once per session.
  bool _toldLimit = false;
  String _lastSaid = '';
  int _misses = 0;

  /// Whether the assistant is waiting on an answer to its own question.
  bool get isAsking => _pending != null;

  /// What it says when voice mode opens.
  String greeting() {
    final item = editing;
    if (item != null && update != null) {
      return _remember(_beginEditNow(item));
    }
    final name = focus == null ? null : spokenName(focus!.name);
    return _remember(
      style.pick(
        name == null
            ? 'What are we adding?'
            : 'What are we adding? We’re in the $name.',
        slow: name == null
            ? 'Hi. What are we adding? You can also ask what’s where, or '
                  'say “help”.'
            : 'Hi. We’re in the $name. What are we adding?',
        fast: name == null ? 'Ready.' : 'Ready. In the $name.',
      ),
    );
  }

  /// Handles one finished utterance, which may hold several sentences.
  Future<VoiceReply> hear(String heard) async {
    var sentences = splitVoiceSentences(heard);
    if (sentences.isEmpty) {
      return const VoiceReply.ignored();
    }
    final said = <String>[];

    // "Reset" wins wherever it's said: everything before it is dropped,
    // anything after it is a fresh start.
    final resetAt = sentences.lastIndexWhere(isVoiceReset);
    if (resetAt >= 0) {
      said.add(_reset());
      sentences = sentences.sublist(resetAt + 1);
      if (sentences.isEmpty) {
        _misses = 0;
        return VoiceReply(_remember(said.join(' ')));
      }
    }

    final tooMuch = _tooMuch(heard, sentences);
    if (tooMuch != null) {
      _misses = 0;
      return VoiceReply(_remember([...said, tooMuch].join(' ')));
    }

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
    fallback?.noteTurn(handled: acted);
    if (!acted) {
      final smart = await _smart(heard);
      if (smart != null) {
        _misses = 0;
        return VoiceReply(_remember(smart));
      }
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
      _remember(
        style.pick(
          'Sorry, I didn’t catch that. Say “help” for ideas.',
          fast: 'Didn’t catch that.',
        ),
      ),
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
    // "Done" while filling in details ends the details, not voice mode.
    final endsDetails =
        pending is _EditPending &&
        intent.kind == VoiceIntentKind.stop &&
        !_leaveWords.hasMatch(intent.text.toLowerCase());
    if (intent.kind == VoiceIntentKind.stop && !endsDetails) {
      _pending = null;
      return VoiceReply(
        style.pick('Okay, bye.', slow: 'Okay. Bye for now.', fast: 'Bye.'),
        end: true,
      );
    }

    if (pending != null) {
      if (intent.kind == VoiceIntentKind.cancel) {
        _pending = null;
        return VoiceReply(
          style.pick('Okay, never mind.', fast: 'Okay.'),
        );
      }
      // "Where are we?" in the middle of a question: answer it and keep
      // the question open.
      if (pending is! _DetailsPending && _asides.contains(intent.kind)) {
        final aside = _aside(intent.kind);
        _pending = pending;
        return VoiceReply(
          style == VoiceStyle.slow ? '$aside ${pending.question}' : aside,
        );
      }
      if (endsDetails) {
        _pending = null;
        return VoiceReply(pending.finish());
      }
      pending.holdOpen = false;
      final answered = await pending.answer(sentenceText, intent);
      if (answered != null) {
        // Answered; unless the answer led to a new question, or the
        // question stays open, we're done.
        if (identical(_pending, pending) && !pending.holdOpen) {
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

    if (intent.isCommand) {
      _smartDetails = null;
    }
    switch (intent.kind) {
      case VoiceIntentKind.add:
        return VoiceReply(await _add(intent.text));
      case VoiceIntentKind.move:
        return VoiceReply(await _move(intent.subject!, intent.target!));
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
      case VoiceIntentKind.editDetails:
        return VoiceReply(await _startEdit(intent.subject));
      case VoiceIntentKind.help:
        return VoiceReply(_help());
      case VoiceIntentKind.cancel:
        return const VoiceReply('Okay.');
      case VoiceIntentKind.repeat:
      case VoiceIntentKind.stop:
      case VoiceIntentKind.unknown:
        return const VoiceReply.ignored();
    }
  }

  /// Clears any open question, walk or choice. Details already saved
  /// stay saved.
  String _reset() {
    final wasEditing = _pending is _EditPending;
    _pending = null;
    _smartDetails = null;
    _misses = 0;
    if (wasEditing) {
      return style.pick(
        'Okay, starting over. What’s saved stays saved.',
        slow:
            'Okay, let’s start over. Anything I already saved stays saved. '
            'What would you like to do?',
        fast: 'Reset. Saved details kept.',
      );
    }
    return style.pick(
      'Okay, starting over.',
      slow: 'Okay, let’s start over. What would you like to do?',
      fast: 'Reset.',
    );
  }

  /// Most things that can be added in one go by voice.
  static const maxItemsAtOnce = 8;

  /// Most words in one turn before it's more than can be followed
  /// reliably (a description can run longer).
  static const maxWords = 40;

  /// "That's a lot at once" when a turn is more than can be done
  /// reliably: too many commands, too many things to add, or just too
  /// long. Nothing is done; null when it's fine.
  String? _tooMuch(String heard, List<String> sentences) {
    // A description in the middle of filling in details may be long.
    if (_pending is _EditPending) {
      return null;
    }
    final words = heard.trim().split(RegExp(r'\s+')).length;
    final commands = sentences
        .where((s) => parseVoiceIntent(s).isCommand)
        .length;
    if (words > maxWords || commands > 2) {
      return style.pick(
        'That’s a lot at once. Try one thing at a time.',
        slow:
            'That’s a lot for me to follow at once, so I didn’t do any of '
            'it. Could you tell me one thing at a time?',
        fast: 'Too much. One at a time.',
      );
    }
    for (final s in sentences) {
      final intent = parseVoiceIntent(s);
      if (intent.kind != VoiceIntentKind.add) {
        continue;
      }
      final count = parseQuickAdd(intent.text)?.entries.length ?? 0;
      if (count > maxItemsAtOnce) {
        return style.pick(
          'That’s a lot of things at once. Try up to $maxItemsAtOnce at a '
          'time.',
          slow:
              'That’s $count different things, which is more than I can '
              'keep straight at once, so I didn’t add any. Could you give '
              'me up to $maxItemsAtOnce at a time?',
          fast: 'Too many. Up to $maxItemsAtOnce at a time.',
        );
      }
    }
    return null;
  }

  static const Set<VoiceIntentKind> _asides = {
    VoiceIntentKind.whereAmI,
    VoiceIntentKind.look,
    VoiceIntentKind.help,
  };

  /// "Stop", "bye": leave voice mode even mid-details ("done" doesn't).
  static final _leaveWords = RegExp(
    r'\b(?:stop|exit|quit|bye|goodbye|close|end|turn off)\b',
  );

  String _aside(VoiceIntentKind kind) => switch (kind) {
    VoiceIntentKind.whereAmI => _whereAmI(),
    VoiceIntentKind.look => _look(world().refresh(focus)),
    _ => _help(),
  };

  String _help() => style.pick(
    'You can say: add a ring to the black case. Go to the bedroom. '
    'What do you see? What’s in the black case? What’s the necklace? '
    'Update the details of the necklace. Say stop when you’re done.',
    slow:
        'Here are some things you can say. Add a ring to the black case. '
        'Go to the bedroom. What do you see? What’s in the black case? '
        'What’s the necklace? Where’s my watch? Update the details of the '
        'necklace. When you’re finished, just say stop.',
    fast:
        'Try: add a ring to the black case. What’s in the black case? '
        'Update the necklace. Stop.',
  );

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
        question: style.pick(
          many ? 'Where do they go?' : 'Where?',
          slow: many
              ? 'Okay. Where should they go?'
              : 'Okay. Where should it go?',
          fast: 'Where?',
        ),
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
      final made = withArticle(spokenName(outcome.name));
      return style.pick(
        'Done. Made $made$where.',
        slow: 'All done. I made $made$where.',
        fast: 'Made.',
      );
    }
    if (outcome.assets.length == 1) {
      _lastItem = outcome.assets.single;
    }
    final details = _smartDetails;
    _smartDetails = null;
    var also = '';
    if (details != null && outcome.assets.length == 1) {
      also = await _saveSmartDetails(outcome.assets.single, details);
    }
    final summary = outcome.assets.isEmpty
        ? spokenName(outcome.name)
        : summarizeItems(outcome.assets, w.voice);
    return style.pick(
      'Added. ${sentence(summary)}$where.$also',
      slow: 'Okay, I added $summary$where.$also',
      fast: 'Added.$also',
    );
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
    final question = style.pick(
      'You have $count ${pluralName(name)}: ${joinSpoken(labels)}. '
      'Which one?',
      slow:
          'You have $count ${pluralName(name)}: ${joinSpoken(labels)}. '
          'Which one do you mean?',
      fast: '${sentence(joinSpoken(labels, or: true))}?',
    );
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
    final many = items.length > maxListed;
    final listed =
        'You have $count ${pluralName(name)}: ${joinSpoken(labels)}.';
    // Past [maxListed] only the count is said; "list them" names them.
    final question = many
        ? style.pick(
            'You have $count ${pluralName(name)}. Which one?',
            slow:
                'You have $count ${pluralName(name)}. Which one do you mean? '
                'Say “list them” to hear them all.',
            fast: '$count ${pluralName(name)}. Which?',
          )
        : style.pick(
            '$listed Which one?',
            slow: '$listed Which one do you mean?',
            fast: '${sentence(joinSpoken(labels, or: true))}?',
          );
    _pending = _ChoicePending(
      question: question,
      listing: '$listed Which one?',
      labels: labels,
      onPick: (i) => onPick(items[i]),
      onDone: () => _pending = null,
    );
    return question;
  }

  // ------------------------------------------------------------- editing

  /// "Update the description (of …)": find the thing, then walk through
  /// the pack's details for it.
  Future<String> _startEdit(String? subject) async {
    if (update == null) {
      return 'I can’t change details from here yet.';
    }
    if (subject == 'it') {
      final last = _freshLastItem();
      if (last != null) {
        return _beginEdit(last);
      }
    }
    if (subject == null || subject == 'it') {
      // One obvious candidate (the last thing talked about, or the only
      // thing where we are): offer it, so "yes" is enough.
      final guess = _freshLastItem() ?? _onlyItemHere();
      final name = guess == null ? null : spokenName(guess.name);
      _pending = _SubjectPending(
        question: name == null
            ? style.pick('Of what?', slow: 'Sure. Which one should I update?')
            : style.pick(
                'Of what? The $name?',
                slow: 'Sure. Should I update the $name?',
                fast: 'The $name?',
              ),
        onAnswer: _editSubject,
        onYes: guess == null ? null : () => _beginEdit(guess),
      );
      return _pending!.question;
    }
    return await _editSubject(subject) ??
        'I can’t find ${withArticle(subject)}.';
  }

  Asset? _freshLastItem() {
    final last = _lastItem;
    if (last == null) {
      return null;
    }
    return world().assets.where((a) => a.id == last.id).firstOrNull ?? last;
  }

  /// The answer to "Of what?": starts the walk, asks which one, or says
  /// it can't find it (null when there's nothing by that name).
  /// The single item in the place or container we're in, if there's
  /// exactly one.
  Asset? _onlyItemHere() {
    final w = world();
    final here = w.refresh(focus);
    if (here == null) {
      return null;
    }
    final items = w.contentsOf(here).items;
    return items.length == 1 ? items.single : null;
  }

  /// Items called [subject], forgiving a misheard start: "call earring
  /// gold earrings" (for "of the gold earrings") still finds the gold
  /// earrings, by trying the words from the end.
  List<Asset> _findItemsLoosely(String subject) {
    final w = world();
    final here = w.refresh(focus);
    final words = subject.split(RegExp(r'\s+'));
    for (var start = 0; start < words.length; start++) {
      final tail = words.sublist(start).join(' ');
      final items = w.findItems(tail, focus: here);
      if (items.isNotEmpty) {
        return items;
      }
    }
    return const [];
  }

  Future<String?> _editSubject(String subject) async {
    var items = _findItemsLoosely(subject);
    if (items.isEmpty) {
      // Last try: the smart fallback, told what was asked.
      final f = fallback;
      if (f != null) {
        final w = world();
        final result = await f.interpret(
          AssistRequest.fromWorld(
            w,
            subject,
            focus: focus,
            question: 'Which item should I update the details of?',
          ),
        );
        final id = result.command.subjectId;
        final found = id == null
            ? null
            : w.assets.where((a) => a.id == id).firstOrNull;
        if (found != null) {
          items = [found];
        }
      }
    }
    if (items.isEmpty) {
      return null;
    }
    if (items.length > 1) {
      return _askWhichItem(items, name: subject, onPick: _beginEdit);
    }
    return _beginEdit(items.single);
  }

  Future<String> _beginEdit(Asset item) async => _beginEditNow(item);

  String _beginEditNow(Asset item) {
    _lastItem = item;
    final pack = world().pack;
    final walk = _EditPending(
      owner: this,
      item: item,
      fields: editFieldsFor(pack),
      known: allFieldsFor(pack),
    );
    _pending = walk;
    final name = spokenName(item.name);
    final first = walk.current;
    if (first == null) {
      return style.pick(
        'Which detail?',
        slow:
            'Okay, the $name. What would you like to add? Say a detail, '
            'like color.',
      );
    }
    return style.pick(
      'Starting the details. ${first.question(style)}',
      slow:
          'Okay, let’s fill in the details for the $name. '
          '${first.question(style)}',
      fast: first.question(style),
    );
  }

  /// Saves one detail; the saved item, or null when saving failed.
  Future<Asset?> _save(Asset item, VoiceField field, Object value) async {
    final result = await update!(item.id, (a) => withDetail(a, field, value));
    final saved = result.valueOrNull;
    if (saved != null) {
      _lastItem = saved;
    }
    return saved;
  }

  // -------------------------------------------------------------- moving

  /// "Move the ring to the black case": find both, then confirm.
  Future<String> _move(String subject, String target) async {
    if (update == null) {
      return 'I can’t move things from here yet.';
    }
    final w = world();
    if (subject == 'it') {
      final last = _freshLastItem();
      if (last == null) {
        return 'Move what?';
      }
      return _moveTo(last, target);
    }
    final items = w.findItems(subject, focus: w.refresh(focus));
    if (items.isEmpty) {
      return 'I can’t find ${withArticle(subject)}.';
    }
    if (items.length > 1) {
      return _askWhichItem(
        items,
        name: subject,
        onPick: (item) async => _moveTo(item, target),
      );
    }
    return _moveTo(items.single, target);
  }

  /// Finds where [item] goes ("bin in the garage") and asks to confirm.
  String _moveTo(Asset item, String target, {bool smart = false}) {
    final w = world();
    final nodes = w.findNodes(target, focus: w.refresh(focus));
    if (nodes.isEmpty) {
      return 'I can’t find ${withArticle(target)}. Make it first, then '
          'move things in.';
    }
    if (nodes.length > 1) {
      return _askWhich(
        nodes,
        name: target,
        onPick: (node) async => _confirmMove(item, node, smart: smart),
      );
    }
    return _confirmMove(item, nodes.single, smart: smart);
  }

  String _confirmMove(Asset item, QuickAddNode node, {bool smart = false}) {
    final w = world();
    final chain = w.chainOfAsset(item);
    final name = spokenName(item.name);
    if (chain.isNotEmpty && chain.first.key == node.key) {
      return 'The $name is already in the ${spokenName(node.name)}.';
    }
    final where = spokenWhere([node, ...w.chainOf(node)]);
    final question = smart
        ? style.pick(
            'I think you mean: move the $name to $where. Okay?',
            fast: 'Move the $name to $where?',
          )
        : style.pick(
            'Move the $name to $where?',
            slow: 'Just to check: move the $name to $where?',
          );
    _pending = _ConfirmPending(
      question: question,
      onYes: () async {
        if (smart) {
          fallback?.noteConfirm(yes: true);
        }
        final now = DateTime.now().toUtc();
        final result = await update!(
          item.id,
          (a) => node.kind == QuickAddNodeKind.container
              ? a.copyWith(
                  containerId: node.id,
                  locationId: null,
                  updatedAt: now,
                )
              : a.copyWith(
                  locationId: node.id,
                  containerId: null,
                  updatedAt: now,
                ),
        );
        final moved = result.valueOrNull;
        if (moved == null) {
          return 'Sorry, that didn’t work: ${result.failureOrNull?.message}.';
        }
        _lastItem = moved;
        return style.pick(
          'Moved. The $name is in $where.',
          slow: 'Done. The $name is in $where now.',
          fast: 'Moved.',
        );
      },
      onNo: smart ? () => fallback?.noteConfirm(yes: false) : null,
    );
    return question;
  }

  // ------------------------------------------------------ smart fallback

  /// When no rule read a turn: ask the language model, if there is one
  /// and the turn sounds like it was meant for us. Null means stay quiet
  /// (side-talk, nothing understood, or no model).
  Future<String?> _smart(String heard) async {
    final f = fallback;
    // An open question keeps its own side-talk rules.
    if (f == null || _pending != null) {
      return null;
    }
    final w = world();
    if (!assistWorthAsking(heard, w)) {
      f.noteGated();
      return null;
    }
    final result = await f.interpret(
      AssistRequest.fromWorld(w, heard, focus: focus),
    );
    final limit = result.limit;
    if (limit != null) {
      if (!limit.daily || _toldLimit) {
        return null;
      }
      _toldLimit = true;
      final more = limit.pro ? '' : ' Pro gets more.';
      return style.pick(
        'I didn’t follow that, and today’s smart help is used up.$more',
        fast: 'Didn’t follow. Smart help used up today.',
      );
    }
    final c = result.command;
    if (c.isNone || c.confidence < 0.5) {
      return null;
    }
    return _runSmart(c);
  }

  Asset? _smartItem(AssistCommand c) {
    final id = c.subjectId;
    if (id == null) {
      return null;
    }
    return world().assets.where((a) => a.id == id).firstOrNull;
  }

  /// Runs a model's command through the same paths the rules use. Reads
  /// run straight away; anything that changes the inventory is confirmed.
  Future<String?> _runSmart(AssistCommand c) async {
    final item = _smartItem(c);
    final subject = c.subject;
    final target = c.target.join(' in ');
    switch (c.kind) {
      case AssistKind.add:
        return _smartAdd(c);
      case AssistKind.move:
        if (target.isEmpty || update == null) {
          return null;
        }
        if (item != null) {
          return _moveTo(item, target, smart: true);
        }
        if (subject == null) {
          return null;
        }
        final w = world();
        final items = w.findItems(subject, focus: w.refresh(focus));
        if (items.isEmpty) {
          return 'I can’t find ${withArticle(subject)}.';
        }
        if (items.length > 1) {
          return _askWhichItem(
            items,
            name: subject,
            onPick: (picked) async => _moveTo(picked, target, smart: true),
          );
        }
        return _moveTo(items.single, target, smart: true);
      case AssistKind.setDetails:
        final thing =
            item ??
            (subject == null ? null : world().findItems(subject).singleOrNull);
        if (thing == null || update == null) {
          return null;
        }
        return _smartSetDetails(thing, c);
      case AssistKind.goTo:
        return subject == null ? null : _goTo(subject);
      case AssistKind.look:
        return _look(world().refresh(focus));
      case AssistKind.whereAmI:
        return _whereAmI();
      case AssistKind.whatsIn:
        return subject == null ? null : _whatsIn(subject);
      case AssistKind.describe:
        if (item != null) {
          return _say(item);
        }
        return subject == null ? null : _describe(subject);
      case AssistKind.whereIs:
        if (item != null) {
          _lastItem = item;
          final chain = world().chainOfAsset(item);
          final name = spokenName(item.name);
          return chain.isEmpty
              ? '${sentence(name)} isn’t put anywhere.'
              : '${sentence(name)} is in ${spokenWhere(chain)}.';
        }
        return subject == null ? null : _whereIs(subject);
      case AssistKind.editDetails:
        if (item != null && update != null) {
          return _beginEdit(item);
        }
        return subject == null ? null : _startEdit(subject);
      case AssistKind.help:
        return _help();
      case AssistKind.none:
        return null;
    }
  }

  Future<String?> _smartAdd(AssistCommand c) async {
    final text = c.addSentence;
    final parsed = text == null ? null : parseQuickAdd(text);
    if (parsed == null) {
      return null;
    }
    final command = spreadSpokenNoun(parsed);
    final details = c.items.length == 1 && c.itemKind == AssistItemKind.item
        ? assistDetailsOf(c)
        : null;
    final what = joinSpoken([
      for (final i in c.items)
        i.quantity > 1
            ? '${i.quantity} ${pluralName(i.name)}'
            : RegExp(r'[^s]s$').hasMatch(i.name)
            // "gold hoop earrings", not "a gold hoop earrings".
            ? spokenName(i.name)
            : withArticle(spokenName(i.name)),
    ]);
    final where = c.target.isEmpty
        ? ''
        : ' to ${c.target.map((t) => 'the ${spokenName(t)}').join(' in ')}';
    final extras = details == null ? '' : ', ${_detailsPhrase(details)}';
    final verb = c.itemKind == AssistItemKind.item ? 'add' : 'make';
    final question = style.pick(
      'I think you mean: $verb $what$where$extras. Okay?',
      fast: '${sentence(verb)} $what$where$extras?',
    );
    _pending = _ConfirmPending(
      question: question,
      onYes: () {
        fallback?.noteConfirm(yes: true);
        _pending = null;
        _smartDetails = details;
        return _advanceAdd(command, const {});
      },
      onNo: () => fallback?.noteConfirm(yes: false),
    );
    return question;
  }

  /// "with size M and a note", from what the model heard.
  String _detailsPhrase(AssistDetails d) =>
      'with ${assistDetailsPhrase(d, world().pack)}';

  String _smartSetDetails(Asset item, AssistCommand c) {
    final details = assistDetailsOf(c);
    if (details == null) {
      return _beginEditNow(item);
    }
    final name = spokenName(item.name);
    final question = style.pick(
      'I think you mean: on the $name, set '
      '${assistDetailsPhrase(details, world().pack)}. Okay?',
      fast: 'Set ${assistDetailsPhrase(details, world().pack)} on the $name?',
    );
    _pending = _ConfirmPending(
      question: question,
      onYes: () async {
        fallback?.noteConfirm(yes: true);
        _pending = null;
        final saved = await _saveSmartDetails(item, details);
        return saved.isEmpty ? 'Sorry, that didn’t save.' : saved.trim();
      },
      onNo: () => fallback?.noteConfirm(yes: false),
    );
    return question;
  }

  /// Saves details the model heard. Says what was saved, or ''.
  Future<String> _saveSmartDetails(Asset item, AssistDetails d) async {
    if (update == null) {
      return '';
    }
    final pack = world().pack;
    var said = const <String>[];
    final result = await update!(item.id, (a) {
      final applied = applyAssistDetails(a, d, pack);
      said = applied.said;
      return applied.item;
    });
    final saved = result.valueOrNull;
    if (saved == null || said.isEmpty) {
      return '';
    }
    _lastItem = saved;
    return style.pick(' Saved ${joinSpoken(said)}.', fast: ' Saved.');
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
    final name = spokenName(node.name);
    return style.pick(
      'Okay, in the $name.',
      slow: 'Okay, we’re in the $name now.',
      fast: '${sentence(name)}.',
    );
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
    _lastItem = item;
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

  /// Set by [answer] when the reply leaves the question open ("list
  /// them", "I can't find that"); cleared before each answer.
  bool holdOpen = false;

  /// Said again after a few misses; null to just say "didn't catch that".
  String? get reminder => question;

  /// What "done" says when it ends this question early.
  String finish() => 'Okay.';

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
    this.listing,
  }) : super(question);

  final List<String> labels;
  final Future<String> Function(int index) onPick;
  final void Function() onDone;

  /// Every option read out, for "list them" when only a count was said.
  final String? listing;

  @override
  Future<String?> answer(String heard, VoiceIntent intent) async {
    final listing = this.listing;
    if (listing != null && _DetailsPending.asks(heard)) {
      holdOpen = true;
      return listing;
    }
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

  /// Whether [heard] asks for the breakdown or the full list.
  static bool asks(String heard) => _asks.hasMatch(
    cleanVoiceText(
      heard,
    ).toLowerCase().replaceAll(RegExp(r'[,.!?;:]'), '').trim(),
  );

  @override
  String? get reminder => null;

  @override
  Future<String?> answer(String heard, VoiceIntent intent) async =>
      asks(heard) ? onDetails() : null;
}

class _ConfirmPending extends _Pending {
  _ConfirmPending({required String question, required this.onYes, this.onNo})
    : super(question);

  final Future<String> Function() onYes;
  final void Function()? onNo;

  @override
  String get reminder => '$question Say yes or no.';

  @override
  Future<String?> answer(String heard, VoiceIntent intent) async {
    final yes = parseYesNo(heard);
    if (yes == null) {
      return null;
    }
    if (!yes) {
      onNo?.call();
      return 'Okay, I won’t.';
    }
    return onYes();
  }
}

/// "Of what?" after "update the description".
class _SubjectPending extends _Pending {
  _SubjectPending({
    required String question,
    required this.onAnswer,
    this.onYes,
  }) : super(question);

  final Future<String?> Function(String subject) onAnswer;

  /// When the question offered a guess ("Of what? The gold earrings?").
  final Future<String> Function()? onYes;

  @override
  Future<String?> answer(String heard, VoiceIntent intent) async {
    if (intent.isCommand) {
      return null;
    }
    if (onYes != null && parseYesNo(heard) == true) {
      return onYes!();
    }
    // "Of the gold earrings", "for my watch": the answer to "Of what?".
    final subject = cleanAnswer(heard)
        .toLowerCase()
        .replaceFirst(RegExp(r'^(?:of|for|on|about|to)\s+'), '')
        .replaceFirst(RegExp(r'^(?:the|my|a|an|our|that|this)\s+'), '')
        .trim();
    if (subject.isEmpty || looksLikeChatter(subject, maxWords: 5)) {
      return null;
    }
    final reply = await onAnswer(subject);
    if (reply != null) {
      return reply;
    }
    holdOpen = true;
    return 'I can’t find ${withArticle(subject)}. $question';
  }
}

enum _EditStep { field, anythingElse }

/// Filling in an item's details: asks each of the pack's fields in turn,
/// then "Anything else?" for details of the person's own, which go in the
/// notes. Every value is saved as soon as it's heard; "Trim color black,
/// sorry" corrects one at any point; "skip" moves on and "done" ends it.
class _EditPending extends _Pending {
  _EditPending({
    required this.owner,
    required this.item,
    required List<VoiceField> fields,
    required List<VoiceField> known,
  }) : _fields = fields,
       _known = [
         ...known,
         ...customDetailsIn(item.notes).keys.map(VoiceField.custom),
         VoiceField.description(),
       ],
       _step = fields.isEmpty ? _EditStep.anythingElse : _EditStep.field,
       super('');

  final VoiceAssistant owner;
  Asset item;
  final List<VoiceField> _fields;

  /// Every field a correction can name: the pack's and the person's own.
  final List<VoiceField> _known;
  _EditStep _step;
  int _index = 0;

  /// A field asked out of turn ("trim color" → "What's the trim color?").
  VoiceField? _asked;
  int _echoes = 0;

  VoiceStyle get _style => owner.style;

  /// The field being asked, or null at "Anything else?".
  VoiceField? get current =>
      _asked ??
      (_step == _EditStep.field && _index < _fields.length
          ? _fields[_index]
          : null);

  @override
  String get question => current?.question(_style) ?? _anythingElse;

  /// "Anything else?", worded by the pack when it says how (`ask.more`).
  String get _anythingElse {
    final more = owner.world().pack?.voice.askPrompts[moreKey];
    if (more == null) {
      return _style.pick(
        'Anything else?',
        slow: 'Anything else you’d like to add?',
      );
    }
    final text = _style.pick(more.normal, slow: more.slow, fast: more.fast);
    return '${sentence(text)}?';
  }

  /// The pack's `voice.ask` key for the closing "Anything else?".
  static const moreKey = 'more';

  @override
  String finish() {
    final name = spokenName(item.name);
    return _style.pick(
      'Saved.',
      slow: 'All saved for the $name.',
    );
  }

  static final _doneWords = RegExp(
    '^(?:no|nope|nah|nothing|nothing else|no thanks|no thank you|'
    "that'?s it|that'?s all|that is all|that'?s everything|done|"
    "i'?m done|all done|we'?re done|finished|no that'?s it|"
    r"no that'?s all|all good|we'?re good|i'?m good)$",
  );

  static final _skipWords = RegExp(
    '^(?:skip|skip it|skip that|skip this|next|next one|pass|'
    "i don'?t know|don'?t know|dunno|not sure|no idea|none|n/?a|"
    r'same|leave it|keep it|leave it as is|no change|unknown)$',
  );

  String _plain(String heard) => cleanVoiceText(heard)
      .toLowerCase()
      .replaceAll(RegExp(r'[,.!?;:]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  @override
  Future<String?> answer(String heard, VoiceIntent intent) async {
    final plain = _plain(heard);
    if (plain.isEmpty) {
      return null;
    }
    // Keep going until "done"; the walk is one long question.
    holdOpen = true;

    if (_doneWords.hasMatch(plain)) {
      holdOpen = false;
      return finish();
    }
    if (_skipWords.hasMatch(plain)) {
      return _skip();
    }

    // "Trim color black, sorry": a named field and its value, any time.
    final named = parseFieldAndValue(heard, _known);
    if (named != null && !_isValueForCurrent(named.field)) {
      return _correct(named.field, named.value);
    }

    final field = current;
    if (field != null) {
      // The answer to the field just asked ("size 10" counts too).
      final said = named != null ? named.value : heard;
      return _setCurrent(field, said, intent);
    }

    // "Anything else?"
    if (intent.isCommand) {
      holdOpen = false;
      return null;
    }
    final yes = parseYesNo(plain);
    if (yes ?? false) {
      return _style.pick('Which detail?', slow: 'Sure, which detail?');
    }
    final existing = parseFieldName(plain, _known);
    if (existing != null) {
      _asked = existing;
      return existing.question(_style);
    }
    final label = plain.replaceFirst(RegExp(r'^(?:the|a|an|its)\s+'), '');
    // A sentence about it ("there's a little scuff on the top left
    // corner") goes in its description.
    if (label.split(' ').length > 4) {
      if (looksLikeSideTalk(plain)) {
        holdOpen = false;
        return null;
      }
      return _setCurrent(
        _known.firstWhere((f) => f.isDescription),
        heard,
        intent,
        aside: true,
      );
    }
    if (looksLikeChatter(label, maxWords: 4)) {
      holdOpen = false;
      return null;
    }
    final custom = VoiceField.custom(label);
    _known.add(custom);
    _asked = custom;
    return custom.question(_style);
  }

  bool _isValueForCurrent(VoiceField field) => current?.key == field.key;

  Future<String?> _setCurrent(
    VoiceField field,
    String said,
    VoiceIntent intent, {
    bool aside = false,
  }) async {
    if (intent.isCommand) {
      holdOpen = false;
      return null;
    }
    final isYesNo = field.definition?.valueType == 'boolean';
    final text = cleanAnswer(said);
    final number =
        spokenNumberValue(text) != text || RegExp(r'^\d').hasMatch(text);
    final chatter = field.isDescription
        ? looksLikeSideTalk(text)
        : looksLikeChatter(text);
    if (!isYesNo && !number && chatter) {
      holdOpen = false;
      return null;
    }
    final value = valueFor(field, said, owner.world().pack);
    if (value == null) {
      holdOpen = false;
      return null;
    }
    final saved = await owner._save(item, field, value.stored);
    if (saved == null) {
      return 'Sorry, I couldn’t save that. ${field.question(_style)}';
    }
    item = saved;
    if (aside) {
      return _style.pick(
        'Got it, noted.',
        slow: 'Got it, I added that to the description. $_anythingElse',
        fast: 'Noted.',
      );
    }
    final wasAsked = _asked != null;
    _asked = null;
    if (!wasAsked) {
      _index++;
    }
    final next = current;
    final label = field.label;
    final spoken = value.spoken;
    // Said back in Slow: "the size is 9.5", or for a description just
    // that it was noted.
    final heardBack = field.isDescription
        ? 'I added that to the description'
        : 'the $label is $spoken';
    if (wasAsked && (field.isCustom || field.isDescription)) {
      return _style.pick(
        'Got it.',
        slow: 'Got it, $heardBack. $_anythingElse',
      );
    }
    if (next == null) {
      _step = _EditStep.anythingElse;
      return _style.pick(
        'Okay, ${_anythingElse.toLowerCase()}',
        slow: 'Okay, $heardBack. $_anythingElse',
        fast: _anythingElse,
      );
    }
    final ask = next.question(_style);
    final ack = (_echoes++).isEven
        ? 'Got it, ${ask[0].toLowerCase()}${ask.substring(1)}'
        : 'Noted. $ask';
    return _style.pick(
      ack,
      slow: 'Okay, $heardBack. $ask',
      fast: ask,
    );
  }

  Future<String?> _correct(VoiceField field, String said) async {
    final value = valueFor(field, said, owner.world().pack);
    if (value == null) {
      holdOpen = false;
      return null;
    }
    final had = hasDetail(item, field);
    final saved = await owner._save(item, field, value.stored);
    if (saved == null) {
      return 'Sorry, I couldn’t save that.';
    }
    item = saved;
    final label = field.label;
    final spoken = value.spoken;
    final done = had
        ? _style.pick(
            '${sentence(label)} changed to $spoken.',
            slow: 'Okay, I changed the $label to $spoken.',
            fast: '${sentence(label)}: $spoken.',
          )
        : _style.pick(
            '${sentence(label)} set to $spoken.',
            slow: 'Okay, the $label is $spoken.',
            fast: '${sentence(label)}: $spoken.',
          );
    // Mid-walk, carry on with the question that was open.
    final open = current;
    return open == null ? done : '$done ${open.question(_style)}';
  }

  String _skip() {
    if (_asked != null) {
      _asked = null;
      return _anythingElse;
    }
    if (_step == _EditStep.anythingElse) {
      holdOpen = false;
      return finish();
    }
    _index++;
    final next = current;
    if (next == null) {
      _step = _EditStep.anythingElse;
      return _style.pick(
        'Okay, ${_anythingElse.toLowerCase()}',
        slow: 'Okay, skipping that. $_anythingElse',
        fast: _anythingElse,
      );
    }
    return _style.pick(
      next.question(_style),
      slow: 'Okay, skipping that. ${next.question(_style)}',
    );
  }
}
