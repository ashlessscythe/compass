import Flutter
import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// The smart fallback's on-device model: Apple's Foundation Models framework
/// (iOS 26, Apple Intelligence). Dart side: lib/features/assist/application/
/// assist_backends.dart (OnDeviceAssist). Nothing leaves the phone.
///
/// Methods on `compass/on_device_llm`:
/// - `status` -> {available: Bool, reason: String?}
/// - `interpret` {instructions, prompt} -> JSON string of the command
enum OnDeviceLanguageModelChannel {
  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "CompassOnDeviceLanguageModel") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "compass/on_device_llm",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "status":
        result(status())
      case "interpret":
        guard
          let args = call.arguments as? [String: Any],
          let instructions = args["instructions"] as? String,
          let prompt = args["prompt"] as? String
        else {
          result(FlutterError(code: "bad_args", message: nil, details: nil))
          return
        }
        interpret(instructions: instructions, prompt: prompt, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func status() -> [String: Any] {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let availability = SystemLanguageModel.default.availability
      if case .available = availability {
        return ["available": true]
      }
      if case .unavailable(let reason) = availability {
        let name: String
        switch reason {
        case .deviceNotEligible:
          name = "deviceNotEligible"
        case .appleIntelligenceNotEnabled:
          name = "appleIntelligenceNotEnabled"
        case .modelNotReady:
          name = "modelNotReady"
        @unknown default:
          name = "unsupported"
        }
        return ["available": false, "reason": name]
      }
    }
    #endif
    return ["available": false, "reason": "unsupported"]
  }

  private static func interpret(
    instructions: String,
    prompt: String,
    result: @escaping FlutterResult
  ) {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      Task {
        do {
          let session = LanguageModelSession(instructions: instructions)
          let response = try await session.respond(
            to: prompt,
            generating: AssistCommandOut.self,
            options: GenerationOptions(temperature: 0.1)
          )
          let json = try response.content.jsonString()
          await MainActor.run { result(json) }
        } catch {
          await MainActor.run {
            result(
              FlutterError(
                code: "generation_failed",
                message: String(describing: type(of: error)),
                details: nil
              )
            )
          }
        }
      }
      return
    }
    #endif
    result(FlutterError(code: "unsupported", message: nil, details: nil))
  }
}

#if canImport(FoundationModels)
/// Mirrors workers/assist/src/command.ts. Guided generation keeps the model
/// to this shape, so the reply always parses.
@available(iOS 26.0, *)
@Generable
struct AssistCommandOut {
  @Guide(
    description: "What the sentence asks for",
    .anyOf([
      "add", "move", "goTo", "look", "whereAmI", "whatsIn", "describe",
      "whereIs", "editDetails", "setDetails", "help", "none",
    ])
  )
  var kind: String

  @Guide(description: "What add makes", .anyOf(["item", "container", "place"]))
  var itemKind: String

  @Guide(description: "Things to add, without articles")
  var items: [AssistItemOut]

  @Guide(description: "Id of a listed item the sentence is about, or empty")
  var subjectId: String

  @Guide(description: "Name of the thing talked about when it has no listed id, or empty")
  var subject: String

  @Guide(description: "Where, innermost first, using listed names")
  var target: [String]

  @Guide(description: "Details to set, using only the listed field keys")
  var fields: [AssistFieldOut]

  @Guide(description: "Other remarks to keep as a short note, or empty")
  var notes: String

  @Guide(description: "0 to 1: how sure this is a command for the app")
  var confidence: Double

  func jsonString() throws -> String {
    let object: [String: Any] = [
      "kind": kind,
      "itemKind": itemKind,
      "items": items.map { ["name": $0.name, "quantity": $0.quantity] },
      "subjectId": subjectId.isEmpty ? NSNull() : subjectId,
      "subject": subject.isEmpty ? NSNull() : subject,
      "target": target,
      "fields": fields.map { ["key": $0.key, "value": $0.value] },
      "notes": notes.isEmpty ? NSNull() : notes,
      "confidence": confidence,
    ]
    let data = try JSONSerialization.data(withJSONObject: object)
    return String(decoding: data, as: UTF8.self)
  }
}

@available(iOS 26.0, *)
@Generable
struct AssistItemOut {
  var name: String
  var quantity: Int
}

@available(iOS 26.0, *)
@Generable
struct AssistFieldOut {
  var key: String
  var value: String
}
#endif
