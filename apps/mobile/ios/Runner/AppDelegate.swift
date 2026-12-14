import AVFoundation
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CompassSpeechAnalyzer") {
      speechAnalyzerChannel = SpeechAnalyzerChannel(messenger: registrar.messenger())
    }
    OnDeviceLanguageModelChannel.register(with: engineBridge.pluginRegistry)
  }

  /// iOS 26's newer speech engine for voice mode (Settings › Voice).
  private var speechAnalyzerChannel: SpeechAnalyzerChannel?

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

/// The `compass/speech_analyzer` channel: listens with iOS 26's
/// SpeechTranscriber, Apple's newer on-device speech model. Audio stays on
/// the phone; iOS downloads the model once. Words are sent to Dart on
/// `compass/speech_analyzer/events` as `{type: words|final|error, text}`.
/// Dart decides when a pause ends the turn and calls `stop`.
final class SpeechAnalyzerChannel: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private var session: AnyObject?

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    let methods = FlutterMethodChannel(name: "compass/speech_analyzer", binaryMessenger: messenger)
    let events = FlutterEventChannel(
      name: "compass/speech_analyzer/events", binaryMessenger: messenger)
    events.setStreamHandler(self)
    methods.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func send(_ event: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.sink?(event)
    }
  }

  private func reply(_ result: @escaping FlutterResult, _ value: Any?) {
    DispatchQueue.main.async { result(value) }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard #available(iOS 26.0, *) else {
      switch call.method {
      case "isAvailable", "prepare": result(false)
      case "start":
        result(FlutterError(code: "unavailable", message: "Needs iOS 26", details: nil))
      default: result(nil)
      }
      return
    }
    switch call.method {
    case "isAvailable":
      Task {
        let locale = await AnalyzerSession.locale()
        self.reply(result, locale != nil)
      }
    case "prepare":
      Task {
        do {
          try await AnalyzerSession.prepare()
          self.reply(result, true)
        } catch {
          self.reply(result, false)
        }
      }
    case "start":
      (session as? AnalyzerSession)?.cancel()
      let next = AnalyzerSession { [weak self] event in self?.send(event) }
      session = next
      Task {
        do {
          try await next.start()
          self.reply(result, nil)
        } catch {
          next.cancel()
          self.reply(
            result,
            FlutterError(code: "start_failed", message: error.localizedDescription, details: nil))
        }
      }
    case "stop":
      guard let current = session as? AnalyzerSession else {
        result(nil)
        return
      }
      session = nil
      Task {
        await current.stop()
        self.reply(result, nil)
      }
    case "cancel":
      (session as? AnalyzerSession)?.cancel()
      session = nil
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

enum AnalyzerError: Error {
  case unsupportedLocale
  case noAudioFormat
}

/// One turn of listening with SpeechTranscriber: microphone → converter →
/// analyzer, with the transcript so far sent after every change.
@available(iOS 26.0, *)
final class AnalyzerSession: @unchecked Sendable {
  private let sink: ([String: Any]) -> Void
  private let engine = AVAudioEngine()
  private var analyzer: SpeechAnalyzer?
  private var input: AsyncStream<AnalyzerInput>.Continuation?
  private var results: Task<Void, Never>?
  private let lock = NSLock()
  private var finalized = ""
  private var volatile = ""
  private var tapped = false
  /// Set once stopping or cancelled: a cancelled turn must not send
  /// anything that the next turn would take as its own.
  private var stopping = false
  private var cancelled = false

  init(send: @escaping ([String: Any]) -> Void) {
    self.sink = send
  }

  private func send(_ event: [String: Any]) {
    lock.lock()
    let quiet = cancelled
    lock.unlock()
    if !quiet {
      sink(event)
    }
  }

  static func locale() async -> Locale? {
    await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current)
  }

  static func transcriber(_ locale: Locale) -> SpeechTranscriber {
    SpeechTranscriber(
      locale: locale,
      transcriptionOptions: [],
      reportingOptions: [.volatileResults],
      attributeOptions: [])
  }

  /// Downloads the model for the phone's language if it isn't there yet.
  static func prepare() async throws {
    guard let locale = await locale() else { throw AnalyzerError.unsupportedLocale }
    if let request = try await AssetInventory.assetInstallationRequest(
      supporting: [transcriber(locale)])
    {
      try await request.downloadAndInstall()
    }
  }

  private var transcript: String {
    lock.lock()
    defer { lock.unlock() }
    return "\(finalized) \(volatile)"
      .split(whereSeparator: { $0.isWhitespace })
      .joined(separator: " ")
  }

  private func take(_ text: String, isFinal: Bool) {
    lock.lock()
    if isFinal {
      finalized += " " + text
      volatile = ""
    } else {
      volatile = text
    }
    lock.unlock()
    send(["type": "words", "text": transcript])
  }

  func start() async throws {
    guard let locale = await Self.locale() else { throw AnalyzerError.unsupportedLocale }
    let transcriber = Self.transcriber(locale)
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    guard
      let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
    else {
      throw AnalyzerError.noAudioFormat
    }
    let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
    self.analyzer = analyzer
    self.input = continuation

    results = Task { [weak self] in
      do {
        for try await result in transcriber.results {
          self?.take(String(result.text.characters), isFinal: result.isFinal)
        }
      } catch {
        if let self, !self.stopping {
          self.send(["type": "error", "message": error.localizedDescription])
        }
      }
    }
    try await analyzer.start(inputSequence: stream)

    let audio = AVAudioSession.sharedInstance()
    try audio.setCategory(
      .playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
    try audio.setActive(true, options: .notifyOthersOnDeactivation)

    let node = engine.inputNode
    let micFormat = node.outputFormat(forBus: 0)
    guard let converter = AVAudioConverter(from: micFormat, to: format) else {
      throw AnalyzerError.noAudioFormat
    }
    node.installTap(onBus: 0, bufferSize: 4096, format: micFormat) { buffer, _ in
      if let converted = Self.convert(buffer, with: converter, to: format) {
        continuation.yield(AnalyzerInput(buffer: converted))
      }
    }
    tapped = true
    engine.prepare()
    try engine.start()
  }

  private static func convert(
    _ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat
  ) -> AVAudioPCMBuffer? {
    if buffer.format == format {
      return buffer
    }
    let ratio = format.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
    guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
      return nil
    }
    var consumed = false
    var error: NSError?
    let status = converter.convert(to: out, error: &error) { _, inputStatus in
      if consumed {
        inputStatus.pointee = .noDataNow
        return nil
      }
      consumed = true
      inputStatus.pointee = .haveData
      return buffer
    }
    if status == .error || error != nil || out.frameLength == 0 {
      return nil
    }
    return out
  }

  private func stopMicrophone() {
    if tapped {
      engine.inputNode.removeTap(onBus: 0)
      tapped = false
    }
    if engine.isRunning {
      engine.stop()
    }
    input?.finish()
    input = nil
  }

  /// Ends the turn: finishes the last words, then sends the whole
  /// transcript as final.
  func stop() async {
    stopping = true
    stopMicrophone()
    if let analyzer {
      do {
        try await analyzer.finalizeAndFinishThroughEndOfInput()
      } catch {
        await analyzer.cancelAndFinishNow()
      }
    }
    await results?.value
    analyzer = nil
    send(["type": "final", "text": transcript])
  }

  /// Stops at once without sending anything more.
  func cancel() {
    lock.lock()
    cancelled = true
    lock.unlock()
    stopping = true
    stopMicrophone()
    results?.cancel()
    if let analyzer {
      Task { await analyzer.cancelAndFinishNow() }
    }
    analyzer = nil
  }
}
