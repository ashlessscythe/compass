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
