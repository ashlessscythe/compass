import 'dart:async';

import 'package:compass/features/voice/application/voice_io.dart';
import 'package:compass/features/voice/domain/voice_assistant.dart';
import 'package:compass/features/voice/domain/voice_language.dart';
import 'package:compass/features/voice/domain/voice_vocabulary.dart';
import 'package:flutter/foundation.dart';

enum VoicePhase { starting, listening, thinking, speaking, paused, typing }

enum VoiceSpeaker { you, compass }

/// One caption line.
class VoiceLine {
  const VoiceLine(this.speaker, this.text, {this.ignored = false});

  final VoiceSpeaker speaker;
  final String text;

  /// Heard but taken as side-talk.
  final bool ignored;
}

/// Runs the hands-free loop: speak, listen, hand what was heard to the
/// [VoiceAssistant], caption both sides, and listen again.
class VoiceSession extends ChangeNotifier {
  VoiceSession({
    required this.assistant,
    required this.io,
    this.onEnd,
  });

  final VoiceAssistant assistant;
  final VoiceIO io;

  /// Called after "stop" has been said and answered.
  final VoidCallback? onEnd;

  final List<VoiceLine> lines = [];
  VoicePhase phase = VoicePhase.starting;

  /// What the recogniser has so far, before the person stops talking.
  String partial = '';

  /// Whether speech works here; when false the page offers typing only.
  bool speechAvailable = false;

  /// Listen again after each reply. Off means tap the mic for each turn.
  bool handsFree = true;

  bool _disposed = false;
  bool _busy = false;

  /// Checks that the recogniser is really running while we show
  /// "Listening…"; a session that died quietly is restarted.
  Timer? _watchdog;
  DateTime _listenStarted = DateTime.now();

  /// Listening that ended or died almost at once, in a row. A few of those
  /// and we stop retrying and wait for a tap instead of looping.
  int _quickEnds = 0;
  static const _maxQuickEnds = 3;

  /// The mic was tapped while a reply was being spoken: listen after it.
  bool _listenNext = false;

  /// Below this the recogniser's own confidence (when it gives one) marks
  /// the words as probably misheard, so they're shown but not acted on.
  static const minConfidence = 0.3;

  Future<void> start() async {
    speechAvailable = await io.init();
    if (_disposed) {
      return;
    }
    _busy = true;
    await _say(assistant.greeting());
    _busy = false;
    _listenNext = false;
    if (speechAvailable) {
      await _listen();
    } else {
      _set(VoicePhase.typing);
    }
  }

  Future<void> _listen() async {
    if (_disposed || !speechAvailable) {
      return;
    }
    partial = _carry;
    _listenStarted = DateTime.now();
    _set(VoicePhase.listening);
    try {
      await io.listen(
        onHeard: _onHeard,
        onEnd: _onListenEnd,
        hints: _hints(),
      );
    } on Object {
      _set(VoicePhase.paused);
      return;
    }
    _watch();
  }

  /// Words for the recogniser to expect, from what voice mode can see now.
  List<String> _hints() {
    try {
      return voiceHints(assistant.world());
    } on Object {
      return const [];
    }
  }

  void _watch() {
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 2), () {
      if (_disposed || phase != VoicePhase.listening || _busy) {
        return;
      }
      if (io.isListening) {
        _watch();
        return;
      }
      // The recogniser stopped without telling us.
      _onListenEnd();
    });
  }

  /// What was said before a pause that left the sentence hanging ("add a
  /// ring and…"); the next stretch of speech is added to it.
  String _carry = '';
  int _carries = 0;

  void _onHeard(VoiceHeard heard) {
    if (_disposed) {
      return;
    }
    _quickEnds = 0;
    final words = '$_carry ${heard.words}'.trim();
    partial = words;
    notifyListeners();
    if (!heard.isFinal) {
      return;
    }
    // A short pause ends a turn quickly, but not mid-sentence.
    if (looksUnfinished(words) && _carries < 2) {
      _carry = words;
      _carries++;
      unawaited(_listen());
      return;
    }
    _carry = '';
    _carries = 0;
    final lowConfidence =
        heard.confidence > 0 && heard.confidence < minConfidence;
    unawaited(handle(words, misheard: lowConfidence));
  }

  void _onListenEnd() {
    if (_disposed || _busy || phase != VoicePhase.listening) {
      return;
    }
    _watchdog?.cancel();
    // Listening ended before a final transcript (iOS does this after a
    // pause): act on the words heard so far rather than dropping them.
    final heard = partial.trim();
    if (heard.isNotEmpty) {
      _carry = '';
      _carries = 0;
      unawaited(handle(heard));
      return;
    }
    // Silence: keep listening in hands-free mode, else wait for a tap.
    final quick =
        DateTime.now().difference(_listenStarted) < const Duration(seconds: 1);
    _quickEnds = quick ? _quickEnds + 1 : 0;
    if (!handsFree || _quickEnds >= _maxQuickEnds) {
      _quickEnds = 0;
      _set(VoicePhase.paused);
      return;
    }
    // A moment for the recogniser to let go before starting it again.
    _set(VoicePhase.listening);
    Timer(const Duration(milliseconds: 300), () {
      if (!_disposed && !_busy && phase == VoicePhase.listening) {
        unawaited(_listen());
      }
    });
  }

  /// Handles one utterance, spoken or typed.
  Future<void> handle(String heard, {bool misheard = false}) async {
    final words = heard.trim();
    if (words.isEmpty || _busy || _disposed) {
      return;
    }
    _busy = true;
    _watchdog?.cancel();
    partial = '';
    await io.stopListening();
    if (misheard) {
      lines.add(VoiceLine(VoiceSpeaker.you, words, ignored: true));
      _busy = false;
      await _resume();
      return;
    }
    _set(VoicePhase.thinking);
    final reply = await assistant.hear(words);
    if (_disposed) {
      return;
    }
    lines.add(VoiceLine(VoiceSpeaker.you, words, ignored: reply.ignored));
    if (reply.text != null && reply.text!.isNotEmpty) {
      await _say(reply.text!);
    } else {
      notifyListeners();
    }
    _busy = false;
    if (reply.end) {
      onEnd?.call();
      return;
    }
    await _resume();
  }

  Future<void> _resume() async {
    final tapped = _listenNext;
    _listenNext = false;
    if (!speechAvailable) {
      _set(VoicePhase.typing);
    } else if (handsFree || tapped) {
      await _listen();
    } else {
      _set(VoicePhase.paused);
    }
  }

  Future<void> _say(String text) async {
    lines.add(VoiceLine(VoiceSpeaker.compass, text));
    _set(VoicePhase.speaking);
    try {
      await io.speak(text);
    } on Object {
      // Captions still show it.
    }
  }

  /// The mic button: pause while listening; otherwise listen now (cutting
  /// a reply short, or starting again after a mishear).
  Future<void> toggleMic() async {
    if (!speechAvailable) {
      return;
    }
    if (phase == VoicePhase.listening) {
      _watchdog?.cancel();
      _carry = '';
      partial = '';
      await io.stopListening();
      _set(VoicePhase.paused);
    } else {
      await listenAgain();
    }
  }

  /// Starts listening afresh, whatever state the mic was left in.
  Future<void> listenAgain() async {
    if (!speechAvailable || _disposed) {
      return;
    }
    _quickEnds = 0;
    if (_busy) {
      // A reply is on its way or being spoken: cut it short and listen
      // as soon as it's done.
      _listenNext = true;
      await io.stopSpeaking();
      return;
    }
    _watchdog?.cancel();
    _carry = '';
    _carries = 0;
    await io.stopSpeaking();
    await io.stopListening();
    await _listen();
  }

  void setHandsFree(bool value) {
    handsFree = value;
    notifyListeners();
  }

  void _set(VoicePhase next) {
    if (_disposed) {
      return;
    }
    phase = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _watchdog?.cancel();
    unawaited(io.stopListening());
    unawaited(io.stopSpeaking());
    super.dispose();
  }
}
