import AppIntents
import Flutter
import UIKit

/// Record, pressed outside the app: the action on a long press of the icon, and
/// the App Intent behind Shortcuts, Spotlight, Siri and the Action button. See
/// docs/eng/04-audio-capture.md §7.
///
/// Neither of them records. They leave a request here, and iOS brings the app to
/// the front. Dart takes the request and presses Record.
///
/// It is here and not in the bridge because an intent can run before there is
/// an engine to make a bridge for. It is a flag and not a count: pressed twice
/// before it is taken, it is one recording. And it is never written to disk,
/// where it would wait for whoever opens the app next.
///
/// Main thread only: scenes, plain method channels and the intent all run
/// there, so nothing here is locked.
enum QuickStart {
  private(set) static var hasRequest = false

  /// The bridge, once there is an engine. Until then a request has no one to
  /// tell, and waits.
  static var onRequest: (() -> Void)?

  static func request() {
    hasRequest = true
    onRequest?()
  }

  /// A request is good for one recording.
  static func takeRequest() -> Bool {
    defer { hasRequest = false }
    return hasRequest
  }
}

/// `dev.flocs.minute/quick_start` — requests on their way to Dart.
///
/// It also hears the action on the icon. A cold start brings that with the
/// scene's connection and not as an action, and Flutter hands both to a
/// registered scene delegate. The engine and this bridge are made while the
/// scene's storyboard loads, which is before the scene connects.
final class QuickStartBridge: NSObject, FlutterSceneLifeCycleDelegate {
  /// Also written out in `Info.plist`.
  private static let recordAction = "dev.flocs.minute.record"

  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.flocs.minute/quick_start", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    QuickStart.onRequest = { [weak self] in
      // On its way to the front the app is not there yet, and
      // `sceneDidBecomeActive` follows.
      if UIApplication.shared.applicationState == .active { self?.announce() }
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "takeRequest":
      result(QuickStart.takeRequest())
    case "report":
      // Accepted and dropped. Nothing outside the app shows the recorder's state
      // on iOS: that takes a widget or a control, and there is neither.
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Tells Dart about a request, and not before the app is in front: iOS opens
  /// the microphone only for an app that is.
  ///
  /// By then Dart has been told that the app is coming back, on
  /// `sceneWillEnterForeground`, so App lock has already fallen if it was going
  /// to. A request that launched the app usually finds nobody listening yet. It
  /// stays until Dart asks for it.
  private func announce() {
    if QuickStart.hasRequest { channel.invokeMethod("requested", arguments: nil) }
  }

  // MARK: The action on the icon

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let item = connectionOptions?.shortcutItem else { return false }
    return receive(item)
  }

  func windowScene(
    _ windowScene: UIWindowScene,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) -> Bool {
    guard receive(shortcutItem) else { return false }
    completionHandler(true)
    return true
  }

  func sceneDidBecomeActive(_ scene: UIScene) {
    announce()
  }

  private func receive(_ item: UIApplicationShortcutItem) -> Bool {
    guard item.type == Self.recordAction else { return false }
    QuickStart.request()
    return true
  }
}

/// *Start recording*, for Shortcuts, Spotlight, Siri and the Action button.
///
/// It has no parameters, returns nothing and is never donated, so the system
/// learns that the action exists and nothing about any recording.
struct StartRecordingIntent: AppIntent {
  static let title: LocalizedStringResource = "Start recording"
  static let description = IntentDescription("Opens Minute and starts recording.")

  static let openAppWhenRun = true

  /// Recording is something the phone's owner does, not whoever holds it.
  static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

  @MainActor
  func perform() async throws -> some IntentResult {
    QuickStart.request()
    return .result()
  }
}

/// Puts the intent in Shortcuts, Spotlight and Siri without anybody setting it
/// up. Siri takes a phrase only with the app's name in it.
struct MinuteShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: StartRecordingIntent(),
      phrases: [
        "Start recording in \(.applicationName)",
        "Start recording with \(.applicationName)",
        "Record with \(.applicationName)",
      ],
      shortTitle: "Record",
      systemImageName: "record.circle"
    )
  }
}
