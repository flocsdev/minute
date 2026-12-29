import Flutter
import UIKit
import os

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
    registerMemoryProbe(with: engineBridge.pluginRegistry)
    registerAudioFiles(with: engineBridge.pluginRegistry)
    registerBackupExclusion(with: engineBridge.pluginRegistry)
    registerCalendar(with: engineBridge.pluginRegistry)
    registerQuickStart(with: engineBridge.pluginRegistry)
  }

  /// Held for the life of the app; its channel handler captures it weakly.
  private var audioFiles: AudioFilesBridge?
  private let audioDecoder = AudioDecoderBridge()

  /// Import: the picker and *Open in Minute* on the main thread, decoding on a
  /// background task queue (docs/eng/10-import-export.md §3).
  private func registerAudioFiles(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "MinuteAudioFiles") else { return }
    let messenger = registrar.messenger()

    let files = AudioFilesBridge(messenger: messenger)
    registrar.addSceneDelegate(files)
    audioFiles = files

    let decoder = FlutterMethodChannel(
      name: "dev.flocs.minute/audio_decoder",
      binaryMessenger: messenger,
      codec: FlutterStandardMethodCodec.sharedInstance(),
      taskQueue: messenger.makeBackgroundTaskQueue?()
    )
    decoder.setMethodCallHandler { [audioDecoder] call, result in
      audioDecoder.handle(call, result: result)
    }
  }

  /// Held for the life of the app; its channel handler captures it weakly.
  private var calendar: CalendarBridge?

  private func registerCalendar(with registry: FlutterPluginRegistry) {
    guard let messenger = registry.registrar(forPlugin: "MinuteCalendar")?.messenger()
    else { return }
    calendar = CalendarBridge(messenger: messenger)
  }

  /// Held for the life of the app; its channel handler captures it weakly.
  private var quickStart: QuickStartBridge?

  /// Record from the icon and from Shortcuts (docs/eng/04-audio-capture.md §7).
  private func registerQuickStart(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "MinuteQuickStart") else { return }
    let bridge = QuickStartBridge(messenger: registrar.messenger())
    registrar.addSceneDelegate(bridge)
    quickStart = bridge
  }

  /// `dev.flocs.minute/backup`: marks files and directories as not for iCloud
  /// backup, a directory with everything in it. `exclude` takes a list of
  /// absolute paths.
  ///
  /// The recordings' audio, which never leaves the phone, and the caches the
  /// language engine writes into Application Support, which can be made again.
  /// Downloaded model files are marked by the downloader.
  private func registerBackupExclusion(with registry: FlutterPluginRegistry) {
    guard let messenger = registry.registrar(forPlugin: "MinuteBackupExclusion")?.messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "dev.flocs.minute/backup",
      binaryMessenger: messenger
    )

    channel.setMethodCallHandler { call, result in
      guard call.method == "exclude", let paths = call.arguments as? [String] else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        for path in paths {
          var url = URL(fileURLWithPath: path)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try url.setResourceValues(values)
        }
        result(nil)
      } catch {
        result(
          FlutterError(code: "exclude_failed", message: error.localizedDescription, details: nil)
        )
      }
    }
  }

  /// `dev.flocs.minute/memory` — what `InferenceScheduler` reads before every
  /// model load.
  ///
  /// `os_proc_available_memory()` is the only number that matters on iOS. It
  /// reports what *this process* may still allocate under its jetsam limit,
  /// already accounting for the `increased-memory-limit` entitlement, which is
  /// exactly the question being asked before a 1.1 GB GGUF is opened. Free
  /// system RAM is not that question — iOS will happily evict other apps and
  /// still kill this one for crossing its own limit.
  ///
  /// Both calls are field reads, so this stays on the platform thread rather
  /// than a background task queue.
  private func registerMemoryProbe(with registry: FlutterPluginRegistry) {
    guard let messenger = registry.registrar(forPlugin: "MinuteMemoryProbe")?.messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "dev.flocs.minute/memory",
      binaryMessenger: messenger
    )

    channel.setMethodCallHandler { call, result in
      if call.method == "power" {
        // For the search backfill (docs/eng/11-semantic-search-plan.md §0.9).
        // Monitoring has to be on for the level to read as anything but -1;
        // turning it on costs nothing and needs no entitlement.
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel < 0 ? -1 : Int(device.batteryLevel * 100)
        result([
          "level": level,
          "charging": device.batteryState == .charging || device.batteryState == .full,
        ])
        return
      }
      if call.method == "storage" {
        // What the system would free for something the user asked for, which is
        // more than what is empty right now.
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [
          .volumeAvailableCapacityForImportantUsageKey
        ])
        result(values?.volumeAvailableCapacityForImportantUsage.map { Int($0) })
        return
      }
      guard call.method == "read" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result([
        "totalBytes": Int(ProcessInfo.processInfo.physicalMemory),
        "availableBytes": Int(os_proc_available_memory()),
      ])
    }
  }
}
