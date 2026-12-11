import 'dart:async';

import 'package:compass/features/voice/application/voice_io.dart';
import 'package:compass/features/voice/domain/voice_assistant.dart';
import 'package:compass/features/voice/domain/voice_language.dart';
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

  /// Below this the recogniser's own confidence (when it gives one) marks
  /// the words as probably misheard, so they're shown but not acted on.
  static const minConfidence = 0.3;

  Future<void> start() async {
    speechAvailable = await io.init();
    if (_disposed) {
      return;
    }
    await _say(assistant.greeting());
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
    _set(VoicePhase.listening);
    try {
      await io.listen(onHeard: _onHeard, onEnd: _onListenEnd);
    } on Object {
      _set(VoicePhase.paused);
    }
  }

  /// What was said before a pause that left the sentence hanging ("add a
  /// ring and…"); the next stretch of speech is added to it.
  String _carry = '';
  int _carries = 0;

  void _onHeard(VoiceHeard heard) {
    if (_disposed) {
      return;
    }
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
    if (_disposed || _busy) {
      return;
    }
    // Nothing more after a hanging sentence: take what was said.
    if (_carry.isNotEmpty) {
      final words = _carry;
      _carry = '';
      _carries = 0;
      unawaited(handle(words));
      return;
    }
    // Silence: keep listening in hands-free mode, else wait for a tap.
    if (handsFree && phase == VoicePhase.listening) {
      unawaited(_listen());
    } else {
      _set(VoicePhase.paused);
    }
  }

  /// Handles one utterance, spoken or typed.
  Future<void> handle(String heard, {bool misheard = false}) async {
    final words = heard.trim();
    if (words.isEmpty || _busy || _disposed) {
      return;
    }
    _busy = true;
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
    if (!speechAvailable) {
      _set(VoicePhase.typing);
    } else if (handsFree) {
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

  /// The mic button: pause while listening, listen while paused.
  Future<void> toggleMic() async {
    if (!speechAvailable) {
      return;
    }
    if (phase == VoicePhase.listening) {
      await io.stopListening();
      _set(VoicePhase.paused);
    } else if (phase == VoicePhase.speaking) {
      await io.stopSpeaking();
      await _listen();
    } else if (phase == VoicePhase.paused) {
      await _listen();
    }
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
    unawaited(io.stopListening());
    unawaited(io.stopSpeaking());
    super.dispose();
  }
}
