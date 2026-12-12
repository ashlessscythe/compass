import 'package:compass/features/voice/domain/voice_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
