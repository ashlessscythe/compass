import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// iOS 26's SpeechTranscriber (Apple's newer on-device speech model),
/// through the `compass/speech_analyzer` channel in AppDelegate.swift.
/// Audio never leaves the phone: the model is downloaded once by iOS, and
/// recognition runs locally.
///
/// It reports the words so far as they change. Ending a turn on a pause
/// is up to the `pauseFor` given to [listen], as with the classic
/// recogniser.
class AppleSpeechAnalyzer {
  static const _methods = MethodChannel('compass/speech_analyzer');
  static const _events = EventChannel('compass/speech_analyzer/events');

  StreamSubscription<Object?>? _sub;
  Timer? _pause;
  Timer? _limit;
  bool _listening = false;
  String _text = '';
  void Function(String words, {required bool isFinal})? _onWords;
  void Function()? _onEnd;

  bool get isListening => _listening;

  /// Whether this phone runs iOS 26 or later with the newer model for its
  /// language (installed or downloadable).
  static Future<bool> isAvailable() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    try {
      return await _methods.invokeMethod<bool>('isAvailable') ?? false;
    } on Object {
      return false;
    }
  }

  /// Makes sure the model is on the phone, downloading it from Apple if
  /// needed (a one-time model download; no audio is sent). False when it
  /// can't be used.
  static Future<bool> prepare() async {
    try {
      return await _methods.invokeMethod<bool>('prepare') ?? false;
    } on Object {
      return false;
    }
  }

  /// Listens until [pauseFor] passes with no new words, or [listenFor]
  /// in all. [onWords] gets the transcript so far, then once with
  /// `isFinal` when the turn ends with words; [onEnd] fires instead when
  /// nothing was said or listening failed.
  Future<void> listen({
    required void Function(String words, {required bool isFinal}) onWords,
    required void Function() onEnd,
    required Duration pauseFor,
    Duration listenFor = const Duration(seconds: 60),
  }) async {
    await cancel();
    _text = '';
    _onWords = onWords;
    _onEnd = onEnd;
    _sub = _events.receiveBroadcastStream().listen(
      (event) => _onEvent(event, pauseFor),
      onError: (Object _) => _end(),
    );
    try {
      await _methods.invokeMethod<void>('start');
    } on Object {
      await _sub?.cancel();
      _sub = null;
      rethrow;
    }
    _listening = true;
    _pause = Timer(pauseFor, stop);
    _limit = Timer(listenFor, stop);
  }

  void _onEvent(Object? event, Duration pauseFor) {
    if (event is! Map) {
      return;
    }
    switch (event['type']) {
      case 'words':
        final text = (event['text'] as String? ?? '').trim();
        if (text != _text) {
          _text = text;
          // Still talking: the pause starts over.
          _pause?.cancel();
          _pause = Timer(pauseFor, stop);
          _onWords?.call(text, isFinal: false);
        }
      case 'final':
        final text = (event['text'] as String? ?? _text).trim();
        final onWords = _onWords;
        final onEnd = _onEnd;
        _clear();
        if (text.isEmpty) {
          onEnd?.call();
        } else {
          onWords?.call(text, isFinal: true);
        }
      case 'error':
        _end();
    }
  }

  /// Ends the turn: iOS finishes the last words, then sends them as final.
  Future<void> stop() async {
    _pause?.cancel();
    _limit?.cancel();
    if (!_listening) {
      return;
    }
    _listening = false;
    try {
      await _methods.invokeMethod<void>('stop');
    } on Object {
      _end();
    }
  }

  /// Stops without reporting anything.
  Future<void> cancel() async {
    final wasListening = _listening;
    _clear();
    await _sub?.cancel();
    _sub = null;
    if (wasListening) {
      try {
        await _methods.invokeMethod<void>('cancel');
      } on Object {
        // Already stopped.
      }
    }
  }

  void _end() {
    final onEnd = _onEnd;
    _clear();
    onEnd?.call();
  }

  void _clear() {
    _pause?.cancel();
    _limit?.cancel();
    _listening = false;
    _onWords = null;
    _onEnd = null;
  }
}

/// Whether Settings › Voice offers the newer speech engine (iOS 26+ with a
/// model for the phone's language).
final FutureProvider<bool> speechAnalyzerAvailableProvider =
    FutureProvider<bool>((ref) => AppleSpeechAnalyzer.isAvailable());
