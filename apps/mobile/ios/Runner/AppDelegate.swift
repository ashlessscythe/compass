import Flutter
import Speech
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerOnDeviceSpeechCheck(engineBridge.pluginRegistry)
    OnDeviceLanguageModelChannel.register(with: engineBridge.pluginRegistry)
  }

  /// Voice mode only listens when iOS can recognise speech on the phone, so
  /// no audio ever goes to Apple's servers. The speech plugin can't answer
  /// that question, so this channel does.
  private func registerOnDeviceSpeechCheck(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "CompassOnDeviceSpeech") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "compass/on_device_speech",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "supportsOnDeviceRecognition" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let recognizer = SFSpeechRecognizer(locale: Locale.current)
      result(recognizer?.supportsOnDeviceRecognition ?? false)
    }
  }
}
