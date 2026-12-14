import 'package:compass/features/voice/domain/voice_style.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferences read once at startup ([preloadVoicePrefs]), so the voice
/// settings have their saved values from the first frame. Without it each
/// setting started at its default and changed a moment later, which built a
/// second voice session mid-greeting: two voices talking at once.
SharedPreferences? _preloaded;

Future<void> preloadVoicePrefs() async {
  try {
    _preloaded = await SharedPreferences.getInstance();
  } on Object {
    // Settings then load a moment later, as before.
  }
}

@visibleForTesting
void resetVoicePrefsPreload() => _preloaded = null;

const _onDeviceOnlyKey = 'voice.on_device_only';

/// "Keep voice on this phone" (default on): speech is recognised only on
/// the device. Off lets the phone's speech service send audio to Apple or
/// Google, which works on more phones and on Android.
final voiceOnDeviceOnlyProvider =
    NotifierProvider<VoiceOnDeviceOnlyController, bool>(
      VoiceOnDeviceOnlyController.new,
    );

class VoiceOnDeviceOnlyController extends Notifier<bool> {
  @override
  bool build() {
    final p = _preloaded;
    if (p != null) {
      return p.getBool(_onDeviceOnlyKey) ?? true;
    }
    _load();
    return true;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getBool(_onDeviceOnlyKey) ?? true;
  }

  Future<void> setOnDeviceOnly(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onDeviceOnlyKey, value);
  }
}

const _styleKey = 'voice.style';

/// Settings › Voice › Speaking style: Slow, Normal (default) or Fast.
final voiceStyleProvider = NotifierProvider<VoiceStyleController, VoiceStyle>(
  VoiceStyleController.new,
);

class VoiceStyleController extends Notifier<VoiceStyle> {
  @override
  VoiceStyle build() {
    final p = _preloaded;
    if (p != null) {
      return VoiceStyle.fromName(p.getString(_styleKey));
    }
    _load();
    return VoiceStyle.normal;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = VoiceStyle.fromName(prefs.getString(_styleKey));
  }

  Future<void> setStyle(VoiceStyle value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_styleKey, value.name);
  }
}

const _voiceIdKey = 'voice.voice_id';

/// Settings › Voice › Voice: the system voice replies are spoken in, by its
/// identifier. Null picks the best one installed for the phone's language
/// (Premium, then Enhanced, then the default).
final voiceVoiceIdProvider = NotifierProvider<VoiceVoiceIdController, String?>(
  VoiceVoiceIdController.new,
);

class VoiceVoiceIdController extends Notifier<String?> {
  @override
  String? build() {
    final p = _preloaded;
    if (p != null) {
      return p.getString(_voiceIdKey);
    }
    _load();
    return null;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getString(_voiceIdKey);
  }

  Future<void> setVoiceId(String? value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(_voiceIdKey);
    } else {
      await prefs.setString(_voiceIdKey, value);
    }
  }
}

const _newerEngineKey = 'voice.newer_engine';

/// Settings › Voice › "Newer speech engine" (iOS 26 and later, off by
/// default): listen with Apple's SpeechTranscriber instead of the classic
/// recogniser. Both stay on the phone. The classic one is the default
/// because only it can be told your place and item names.
final voiceNewerEngineProvider =
    NotifierProvider<VoiceNewerEngineController, bool>(
      VoiceNewerEngineController.new,
    );

class VoiceNewerEngineController extends Notifier<bool> {
  @override
  bool build() {
    final p = _preloaded;
    if (p != null) {
      return p.getBool(_newerEngineKey) ?? false;
    }
    _load();
    return false;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getBool(_newerEngineKey) ?? false;
  }

  Future<void> setNewerEngine(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_newerEngineKey, value);
  }
}

const _cloudVoiceKey = 'voice.cloud_voice';

/// Settings › Voice › Voice › Cloud voices: the Aura voice replies are
/// spoken in, by id (see cloud_voices.dart). Null (the default) keeps the
/// phone's own voice. Only used while "Keep voice on this phone" is off;
/// the phone's voice still speaks when offline or over the allowance.
final voiceCloudVoiceProvider =
    NotifierProvider<VoiceCloudVoiceController, String?>(
      VoiceCloudVoiceController.new,
    );

class VoiceCloudVoiceController extends Notifier<String?> {
  @override
  String? build() {
    final p = _preloaded;
    if (p != null) {
      return p.getString(_cloudVoiceKey);
    }
    _load();
    return null;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getString(_cloudVoiceKey);
  }

  Future<void> setCloudVoice(String? value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(_cloudVoiceKey);
    } else {
      await prefs.setString(_cloudVoiceKey, value);
    }
  }
}
