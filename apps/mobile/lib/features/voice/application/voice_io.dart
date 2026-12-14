import 'dart:async';

import 'package:compass/features/voice/application/apple_speech_analyzer.dart';
import 'package:compass/features/voice/application/cloud_speaker.dart';
import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:compass/features/voice/application/voice_voices.dart';
import 'package:compass/features/voice/domain/voice_style.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// One thing heard: the words so far, whether the recogniser is done with
/// them, and how sure it is (0 when it doesn't say).
class VoiceHeard {
  const VoiceHeard(this.words, {required this.isFinal, this.confidence = 0});

  final String words;
  final bool isFinal;
  final double confidence;
}

/// The microphone and the speaker, behind an interface so tests and
/// platforms without speech can stand in.
abstract class VoiceIO {
  /// Asks for the microphone and speech permissions. False when speech
  /// can't run on this device (no on-device model, denied, web), with
  /// [unavailableReason] saying why. Voice mode never falls back to a
  /// server.
  Future<bool> init();

  /// Why speech is off, for the screen; null when it works.
  String? get unavailableReason;

  /// Whether recognition is held to the device (Settings › Voice).
  bool get onDeviceOnly;

  /// Listens for one utterance. [onHeard] gets partial and final results;
  /// [onEnd] fires when the recogniser stops without a final result
  /// (silence, timeout or an error). [hints] are words to expect (your
  /// place, container and item names, the pack's terms), which make the
  /// recogniser likelier to hear them right.
  Future<void> listen({
    required void Function(VoiceHeard heard) onHeard,
    required void Function() onEnd,
    List<String> hints = const [],
  });

  Future<void> stopListening();

  /// Speaks [text]; completes when it has been said.
  Future<void> speak(String text);

  /// Whether the recogniser is running right now.
  bool get isListening;

  Future<void> stopSpeaking();

  Future<void> dispose();
}

/// The phone's recogniser and built-in voice. With [onDeviceOnly] (the
/// default) iOS sets `requiresOnDeviceRecognition`, so no audio goes to
/// Apple's servers, and a phone without an on-device model for its language
/// gets typing instead. Turned off in Settings, the speech service may use
/// its servers (Apple's, or Google's on Android).
class PlatformVoiceIO implements VoiceIO {
  PlatformVoiceIO({
    this.onDeviceOnly = true,
    this.style = VoiceStyle.normal,
    this.voiceId,
    this.newerEngine = false,
    this.cloudSpeaker,
  });

  @override
  final bool onDeviceOnly;

  /// Sets the speaking rate and how long a pause ends a turn.
  final VoiceStyle style;

  /// The voice picked in Settings › Voice; null picks the best installed.
  final String? voiceId;

  /// Listen with iOS 26's SpeechTranscriber where the phone has it
  /// (Settings › Voice › Newer speech engine).
  final bool newerEngine;

  /// Speaks replies in the cloud voice picked in Settings › Voice › Voice;
  /// null uses the phone's voice. The phone's voice still speaks whenever
  /// the cloud one can't (offline, slow, over the allowance).
  final CloudSpeaker? cloudSpeaker;

  /// Set when [newerEngine] is on and the phone can run it; null means the
  /// classic recogniser.
  AppleSpeechAnalyzer? _analyzer;

  final _speech = SpeechToText();
  final _tts = FlutterTts();
  void Function()? _onEnd;
  bool _gotFinal = false;
  bool _ready = false;
  bool _disposed = false;
  String? _unavailableReason;

  static const _onDeviceCheck = MethodChannel('compass/on_device_speech');

  @override
  String? get unavailableReason => _unavailableReason;

  @override
  Future<bool> init() async {
    if (_ready) {
      return true;
    }
    // Checked before asking for any permission, so nothing is prompted for
    // when speech can't stay on the phone anyway.
    var onDevice = !onDeviceOnly;
    try {
      if (!onDevice) {
        onDevice =
            await _onDeviceCheck.invokeMethod<bool>(
              'supportsOnDeviceRecognition',
            ) ??
            false;
      }
    } on Object {
      onDevice = false;
    }
    if (!onDevice) {
      _unavailableReason =
          'This iPhone can’t recognise speech on the device for its '
          'language, and Compass won’t send your voice anywhere, so type '
          'instead. Turning on Dictation in Settings › General › Keyboard '
          'usually downloads the on-device model, or you can turn off '
          '“Keep voice on this phone” in Compass settings.';
      return false;
    }
    try {
      final ok = await _speech.initialize(
        onStatus: _onStatus,
        onError: _onError,
      );
      if (!ok) {
        _unavailableReason =
            'Voice mode needs microphone and speech recognition access. '
            'You can allow both in Settings › Compass, or type instead.';
        return false;
      }
      await _tts.awaitSpeakCompletion(true);
      await _tts.setVolume(1);
      await _tts.setSpeechRate(style.speechRate);
      await _useBestVoice();
      if (newerEngine &&
          await AppleSpeechAnalyzer.isAvailable() &&
          await AppleSpeechAnalyzer.prepare()) {
        _analyzer = AppleSpeechAnalyzer();
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // The session is handed back and forth with the recogniser, so
        // the voice re-claims it before each reply (see [speak]).
        await _tts.autoStopSharedSession(false);
      }
      _ready = true;
      return true;
    } on Object {
      return false;
    }
  }

  /// Replies use the voice picked in Settings, or else the best Enhanced or
  /// Premium voice installed for the phone's language, instead of the
  /// small default one.
  Future<void> _useBestVoice() async {
    try {
      final voices = parseSystemVoices(await _tts.getVoices);
      final voice = pickVoice(voices, deviceLocaleTag(), chosenId: voiceId);
      if (voice != null) {
        await _tts.setVoice(voice.toTts());
      }
    } on Object {
      // The default voice still works.
    }
  }

  void _onStatus(String status) {
    if ((status == SpeechToText.doneStatus ||
            status == SpeechToText.notListeningStatus) &&
        !_gotFinal) {
      final onEnd = _onEnd;
      _onEnd = null;
      onEnd?.call();
    }
  }

  void _onError(SpeechRecognitionError error) {
    final onEnd = _onEnd;
    _onEnd = null;
    onEnd?.call();
  }

  @override
  Future<void> listen({
    required void Function(VoiceHeard heard) onHeard,
    required void Function() onEnd,
    List<String> hints = const [],
  }) async {
    final analyzer = _analyzer;
    if (analyzer != null) {
      try {
        await analyzer.listen(
          pauseFor: style.endOfSpeechPause,
          onWords: (words, {required isFinal}) =>
              onHeard(VoiceHeard(words, isFinal: isFinal)),
          onEnd: onEnd,
        );
        return;
      } on Object {
        // The newer engine wouldn't start: use the classic one from now on.
        _analyzer = null;
      }
    }
    _gotFinal = false;
    _onEnd = onEnd;
    final joiner = TranscriptJoiner();
    await _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        if (result.finalResult) {
          _gotFinal = true;
          _onEnd = null;
        }
        onHeard(
          VoiceHeard(
            joiner.add(result.recognizedWords),
            isFinal: result.finalResult,
            confidence: result.confidence,
          ),
        );
      },
      listenOptions: SpeechListenOptions(
        // When held to the device, listening fails rather than leaving
        // the phone.
        onDevice: onDeviceOnly,
        autoPunctuation: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        listenFor: const Duration(seconds: 60),
        // Short, so replies come quickly; a pause that leaves a sentence
        // hanging ("add a ring and…") keeps listening (VoiceSession).
        pauseFor: style.endOfSpeechPause,
        // Your own names, so "the jewelry armoire" isn't "jury armour".
        contextualPhrases: hints.isEmpty ? null : hints,
      ),
    );
  }

  @override
  bool get isListening =>
      (_analyzer?.isListening ?? false) || _speech.isListening;

  @override
  Future<void> stopListening() async {
    _onEnd = null;
    await _analyzer?.cancel();
    if (_speech.isListening) {
      await _speech.stop();
    }
  }

  @override
  Future<void> speak(String text) async {
    if (_disposed) {
      // A session that's being replaced must never talk over the new one.
      return;
    }
    // Replies were silent on iPhone: when listening stops, the recogniser
    // restores the old audio category and deactivates the shared audio
    // session, sometimes just after the reply started. So make sure it
    // has finished, then take the session back.
    await _analyzer?.cancel();
    if (_speech.isListening) {
      await _speech.stop();
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    // Exactly one voice per reply: the cloud voice when it plays, the
    // phone's voice only when the cloud one said it couldn't (it gives up
    // before playing anything, never part-way through).
    final cloud = cloudSpeaker;
    if (cloud != null && await cloud.speak(text)) {
      return;
    }
    if (_disposed) {
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // Plain playback, like music: replies follow the media volume and go
      // to AirPods over A2DP. play-and-record routed them through the
      // headset's call profile, at call volume, which was far too loud.
      // The recogniser sets its own category when it listens again.
      await _tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
        IosTextToSpeechAudioCategoryOptions.duckOthers,
      ]);
      await _tts.setSharedInstance(true);
    }
    await _tts.speak(text);
  }

  @override
  Future<void> stopSpeaking() async {
    await cloudSpeaker?.stop();
    await _tts.stop();
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _onEnd = null;
    try {
      await _analyzer?.cancel();
      await _speech.cancel();
      await _tts.stop();
      await cloudSpeaker?.dispose();
    } on Object {
      // Nothing was started, or the plugin is gone already.
    }
  }
}

/// Keeps everything said in one turn. After a pause, iOS's recogniser can
/// start its transcript over with only the newest words, which made voice
/// mode act on the second half of a sentence; this keeps the earlier part.
class TranscriptJoiner {
  String _committed = '';
  String _latest = '';

  /// Takes the recogniser's latest transcript; returns the whole turn.
  String add(String words) {
    final next = words.trim();
    if (_latest.isNotEmpty && next.isNotEmpty && !_revises(_latest, next)) {
      _committed = '$_committed$_latest ';
    }
    if (next.isNotEmpty) {
      _latest = next;
    }
    return '$_committed$_latest'.trim();
  }

  /// Whether [next] is a newer reading of [previous] rather than a fresh
  /// segment. iOS revises words as they come in ("Un" → "Unk" →
  /// "Unknown", "No" → "Non-" → "Non-foil", "There is" → "There a" →
  /// "There's a little scuff", "10 and a" → "10 1/2"), and none of those
  /// are new speech.
  static bool _revises(String previous, String next) {
    List<String> words(String s) => s
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll('-', '')
        .replaceAll(RegExp(r"[^a-z0-9'\s]"), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final a = words(previous);
    final b = words(next);
    if (a.isEmpty || b.isEmpty) {
      return true;
    }
    bool same(String x, String y) {
      if (x == y) {
        return true;
      }
      // A word still being heard: one starts the other ("unk",
      // "unknown"; "there", "there's").
      final x2 = x.replaceAll("'", '');
      final y2 = y.replaceAll("'", '');
      return x2.startsWith(y2) || y2.startsWith(x2);
    }

    // Readings of the same speech start the same way, even when later
    // words are revised ("10 and a" → "10 1/2"); a transcript that iOS
    // restarts after a pause starts with the newest words instead.
    return same(a.first, b.first);
  }
}

/// Where speech can't stay on the device (web, Android for now, tests):
/// type instead, and replies are shown but not spoken.
class SilentVoiceIO implements VoiceIO {
  SilentVoiceIO([this.unavailableReason]);

  @override
  final String? unavailableReason;

  @override
  bool get onDeviceOnly => true;

  @override
  Future<bool> init() async => false;

  @override
  Future<void> listen({
    required void Function(VoiceHeard heard) onHeard,
    required void Function() onEnd,
    List<String> hints = const [],
  }) async => onEnd();

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> speak(String text) async {}

  @override
  bool get isListening => false;

  @override
  Future<void> stopSpeaking() async {}

  @override
  Future<void> dispose() async {}
}

/// A fresh speech pair for each voice session.
final AutoDisposeProvider<VoiceIO> voiceIOProvider =
    Provider.autoDispose<VoiceIO>((ref) {
      final onDeviceOnly = ref.watch(voiceOnDeviceOnlyProvider);
      final style = ref.watch(voiceStyleProvider);
      final voiceId = ref.watch(voiceVoiceIdProvider);
      final newerEngine = ref.watch(voiceNewerEngineProvider);
      final cloudVoice = ref.watch(voiceCloudVoiceProvider);
      // Cloud voices only when voice may leave the phone at all.
      CloudSpeaker? cloudSpeaker() {
        if (onDeviceOnly || cloudVoice == null) {
          return null;
        }
        return ref.read(cloudSpeakerFactoryProvider)(cloudVoice);
      }

      final VoiceIO io;
      if (kIsWeb) {
        io = SilentVoiceIO(
          'Voice mode can’t listen in a browser. Type instead.',
        );
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        io = PlatformVoiceIO(
          onDeviceOnly: onDeviceOnly,
          style: style,
          voiceId: voiceId,
          newerEngine: newerEngine,
          cloudSpeaker: cloudSpeaker(),
        );
      } else if (!onDeviceOnly) {
        io = PlatformVoiceIO(
          onDeviceOnly: false,
          style: style,
          voiceId: voiceId,
          cloudSpeaker: cloudSpeaker(),
        );
      } else {
        // Android's recogniser can quietly use Google's servers, so it only
        // listens once the person has said that's fine.
        io = SilentVoiceIO(
          'Android can’t promise speech stays on the phone, so voice mode '
          'only listens here when “Keep voice on this phone” is off in '
          'Settings. Type instead.',
        );
      }
      ref.onDispose(io.dispose);
      return io;
    });
