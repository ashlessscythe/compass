import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text_platform_interface/speech_to_text_platform_interface.dart';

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
  /// isn't available here (denied, no recogniser, web).
  Future<bool> init();

  /// Whether recognition stays on this device (no audio leaves it).
  bool get onDevice;

  /// Listens for one utterance. [onHeard] gets partial and final results;
  /// [onEnd] fires when the recogniser stops without a final result
  /// (silence, timeout or an error).
  Future<void> listen({
    required void Function(VoiceHeard heard) onHeard,
    required void Function() onEnd,
  });

  Future<void> stopListening();

  /// Speaks [text]; completes when it has been said.
  Future<void> speak(String text);

  Future<void> stopSpeaking();

  Future<void> dispose();
}

/// iOS and Android speech: Apple's / Google's recogniser, kept on-device
/// where the phone supports it, and the system text-to-speech voice.
class PlatformVoiceIO implements VoiceIO {
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  void Function()? _onEnd;
  bool _gotFinal = false;
  bool _onDevice = true;
  bool _ready = false;

  @override
  bool get onDevice => _onDevice;

  @override
  Future<bool> init() async {
    if (_ready) {
      return true;
    }
    try {
      final ok = await _speech.initialize(
        onStatus: _onStatus,
        onError: _onError,
      );
      if (!ok) {
        return false;
      }
      try {
        _onDevice = await SpeechToTextPlatform.instance.hasOnDeviceSupport();
      } on Object {
        _onDevice = true;
      }
      await _tts.awaitSpeakCompletion(true);
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // Speak through the loudspeaker while the mic stays available.
        await _tts.setSharedInstance(true);
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playAndRecord,
          [
            IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
          ],
          IosTextToSpeechAudioMode.voicePrompt,
        );
      }
      _ready = true;
      return true;
    } on Object {
      return false;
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
    // An on-device request this phone can't serve: use the platform
    // recogniser from now on.
    if (_onDevice && error.errorMsg.contains('error_language_unavailable')) {
      _onDevice = false;
    }
    final onEnd = _onEnd;
    _onEnd = null;
    onEnd?.call();
  }

  @override
  Future<void> listen({
    required void Function(VoiceHeard heard) onHeard,
    required void Function() onEnd,
  }) async {
    _gotFinal = false;
    _onEnd = onEnd;
    await _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        if (result.finalResult) {
          _gotFinal = true;
          _onEnd = null;
        }
        onHeard(
          VoiceHeard(
            result.recognizedWords,
            isFinal: result.finalResult,
            confidence: result.confidence,
          ),
        );
      },
      listenOptions: SpeechListenOptions(
        onDevice: _onDevice,
        autoPunctuation: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        listenFor: const Duration(seconds: 45),
        pauseFor: const Duration(milliseconds: 1800),
      ),
    );
  }

  @override
  Future<void> stopListening() async {
    _onEnd = null;
    if (_speech.isListening) {
      await _speech.stop();
    }
  }

  @override
  Future<void> speak(String text) async {
    await _tts.speak(text);
  }

  @override
  Future<void> stopSpeaking() async {
    await _tts.stop();
  }

  @override
  Future<void> dispose() async {
    _onEnd = null;
    await _speech.cancel();
    await _tts.stop();
  }
}

/// Where there is no speech (web preview, tests): type instead, and replies
/// are shown but not spoken.
class SilentVoiceIO implements VoiceIO {
  @override
  bool get onDevice => true;

  @override
  Future<bool> init() async => false;

  @override
  Future<void> listen({
    required void Function(VoiceHeard heard) onHeard,
    required void Function() onEnd,
  }) async => onEnd();

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> speak(String text) async {}

  @override
  Future<void> stopSpeaking() async {}

  @override
  Future<void> dispose() async {}
}

/// A fresh speech pair for each voice session.
final AutoDisposeProvider<VoiceIO> voiceIOProvider =
    Provider.autoDispose<VoiceIO>((ref) {
      final io = kIsWeb ? SilentVoiceIO() : PlatformVoiceIO();
      ref.onDispose(io.dispose);
      return io;
    });
