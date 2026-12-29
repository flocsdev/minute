import AVFoundation
import Flutter
import UIKit
import UniformTypeIdentifiers

/// `dev.flocs.minute/audio_files` — the system picker and files opened in
/// Minute from another app. See docs/eng/10-import-export.md §3.
///
/// Every file is copied into staging before Dart hears about it, as a `.part`
/// renamed when complete. A file arriving through *Open in* lands first in
/// `Documents/Inbox`, which is user-visible and backed up — decision D5 keeps
/// recordings out of there — so it is moved out and the Inbox copy removed.
/// `takeShared` also sweeps the Inbox, so a file whose URL was lost to a
/// killed process is still found the next time.
final class AudioFilesBridge: NSObject, FlutterSceneLifeCycleDelegate, UIDocumentPickerDelegate {
  private let channel: FlutterMethodChannel
  private let io = DispatchQueue(label: "dev.flocs.minute.import", qos: .userInitiated)
  private var pendingPick: (result: FlutterResult, dest: URL)?
  private var shared: [URL] = []

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.flocs.minute/audio_files", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let dest = args["destDir"] as? String else {
      result(FlutterError(code: "io", message: "no destination", details: nil))
      return
    }
    let root = URL(fileURLWithPath: dest, isDirectory: true)
    switch call.method {
    case "pick":
      // Audio and video: a meeting often arrives as a Zoom or Teams .mp4, and
      // its soundtrack is the meeting.
      pick([.audio, .movie], several: true, into: root, result: result)
    case "pickBackup":
      // A backup's extension is Minute's own and declared to nobody, so the
      // system knows such a file only as data.
      pick([.data], several: false, into: root, result: result)
    case "takeShared":
      var urls = shared
      shared = []
      let known = Set(urls.map(\.standardizedFileURL.path))
      urls += inboxLeftovers().filter { !known.contains($0.standardizedFileURL.path) }
      copyAll(urls, into: root, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Open in Minute

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let contexts = connectionOptions?.urlContexts else { return false }
    return receive(contexts)
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    receive(URLContexts)
  }

  private func receive(_ contexts: Set<UIOpenURLContext>) -> Bool {
    let files = contexts.map(\.url).filter(\.isFileURL)
    guard !files.isEmpty else { return false }
    shared += files
    channel.invokeMethod("sharedAvailable", arguments: nil)
    return true
  }

  private func inboxLeftovers() -> [URL] {
    let fm = FileManager.default
    guard let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return [] }
    let inbox = documents.appendingPathComponent("Inbox", isDirectory: true)
    return (try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []
  }

  // MARK: Picker

  private func pick(
    _ types: [UTType], several: Bool, into root: URL, result: @escaping FlutterResult
  ) {
    guard pendingPick == nil else {
      result(FlutterError(code: "busy", message: "a picker is already open", details: nil))
      return
    }
    guard let presenter = Self.topViewController() else {
      result(FlutterError(code: "io", message: "nothing to present from", details: nil))
      return
    }
    // `asCopy` hands back files this app owns, with no security scope to hold
    // open.
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.allowsMultipleSelection = several
    picker.delegate = self
    pendingPick = (result, root)
    presenter.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let pending = pendingPick else { return }
    pendingPick = nil
    copyAll(urls, into: pending.dest, result: pending.result)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingPick?.result([])
    pendingPick = nil
  }

  // MARK: Copying

  private func copyAll(_ urls: [URL], into root: URL, result: @escaping FlutterResult) {
    guard !urls.isEmpty else {
      result([])
      return
    }
    io.async {
      let copied: [[String: Any]] = urls.map { url in
        do {
          return try Self.copy(url, into: root)
        } catch {
          // One unreadable file does not cost the others, and it is reported
          // rather than dropped: a share that silently does nothing is the
          // worst answer to "did that work?".
          // The path and the error's description both hold the file's name,
          // which the device log may not.
          let cause = error as NSError
          NSLog("minute.import: copy failed: %@ %ld", cause.domain, cause.code)
          return ["name": url.lastPathComponent, "failed": true]
        }
      }
      DispatchQueue.main.async { result(copied) }
    }
  }

  private static func copy(_ url: URL, into root: URL) throws -> [String: Any] {
    let fm = FileManager.default
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }

    let name = url.lastPathComponent
    let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate

    let dir = root.appendingPathComponent(UUID().uuidString.lowercased(), isDirectory: true)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let target = dir.appendingPathComponent(safeFileName(name))
    let part = dir.appendingPathComponent(target.lastPathComponent + ".part")
    do {
      try fm.copyItem(at: url, to: part)
      try fm.moveItem(at: part, to: target)
    } catch {
      try? fm.removeItem(at: dir)
      throw error
    }

    // Ours to remove: the Inbox copy iOS made for *Open in*, and the temporary
    // copy the picker made with `asCopy`. Never anything else — a URL outside
    // both is the user's own file.
    let path = url.standardizedFileURL.path
    if path.contains("/Documents/Inbox/") || path.hasPrefix(fm.temporaryDirectory.standardizedFileURL.path) {
      try? fm.removeItem(at: url)
    }

    var reply: [String: Any] = ["path": target.path, "name": name]
    if let modified { reply["modifiedAtMs"] = Int(modified.timeIntervalSince1970 * 1000) }
    return reply
  }

  /// The file system's view of a display name: no separators, no dot files.
  static func safeFileName(_ name: String) -> String {
    let banned = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
    var cleaned = name.unicodeScalars.map { banned.contains($0) ? "_" : String($0) }.joined()
      .trimmingCharacters(in: .whitespaces)
    if cleaned.isEmpty || cleaned.hasPrefix(".") { cleaned = "audio" + cleaned }
    return String(cleaned.prefix(120))
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}

/// `dev.flocs.minute/audio_decoder` — PCM out of whatever iOS can decode.
///
/// Registered on a background task queue, so calls arrive off the main thread
/// and in order, and blocking here is allowed. `read` is pulled by the Dart
/// side one block at a time, which is the backpressure.
final class AudioDecoderBridge {
  private var sessions: [Int: DecodeSession] = [:]
  private var nextHandle = 1

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    do {
      switch call.method {
      case "open":
        guard let path = args?["path"] as? String else { throw DecodeError("io", "no path") }
        let session = try DecodeSession(path: path)
        let handle = nextHandle
        nextHandle += 1
        sessions[handle] = session
        var reply: [String: Any] = ["handle": handle, "durationMs": session.durationMs]
        if let created = session.createdAtMs { reply["createdAtMs"] = created }
        result(reply)
      case "read":
        guard let handle = args?["handle"] as? Int, let session = sessions[handle] else {
          throw DecodeError("io", "no such handle")
        }
        result(try session.read())
      case "close":
        if let handle = args?["handle"] as? Int { sessions.removeValue(forKey: handle)?.close() }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    } catch let error as DecodeError {
      result(FlutterError(code: error.code, message: error.detail, details: nil))
    } catch {
      result(FlutterError(code: "io", message: String(describing: error), details: nil))
    }
  }
}

struct DecodeError: Error {
  let code: String
  let detail: String?
  init(_ code: String, _ detail: String?) {
    self.code = code
    self.detail = detail
  }
}

/// One file: `AVAssetReader` with a linear PCM16 output.
///
/// Rate and channel count are left to the source and reported per block, so
/// the Dart side runs the one resampler the capture path uses rather than
/// AVFoundation's — two resamplers would be two things to be wrong.
final class DecodeSession {
  let durationMs: Int
  let createdAtMs: Int?
  private let reader: AVAssetReader
  private let output: AVAssetReaderTrackOutput
  private var pending: CMSampleBuffer?

  /// About half a second of 48 kHz stereo.
  private static let blockBytes = 192 * 1024

  init(path: String) throws {
    let url = URL(fileURLWithPath: path)
    let asset = AVURLAsset(url: url)

    let loaded: (tracks: [AVAssetTrack], duration: CMTime, created: Date?)
    do {
      loaded = try Self.blocking {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)
        let created = try? await asset.load(.creationDate)?.load(.dateValue)
        return (tracks, duration, created)
      }
    } catch {
      throw DecodeError("unsupported", Self.describe(url))
    }
    guard let track = loaded.tracks.first else {
      // AVFoundation reports a container it cannot parse — Ogg, WebM — as
      // having no tracks at all. Name the format rather than claim the file is
      // silent.
      if let format = Self.describe(url) { throw DecodeError("unsupported", format) }
      throw DecodeError("no_audio", nil)
    }

    durationMs = loaded.duration.isNumeric ? Int(loaded.duration.seconds * 1000) : 0
    // QuickTime's 1904 epoch and zero both mean "never set".
    createdAtMs = loaded.created.flatMap { $0.timeIntervalSince1970 > 31_536_000 ? Int($0.timeIntervalSince1970 * 1000) : nil }

    do {
      reader = try AVAssetReader(asset: asset)
    } catch {
      throw DecodeError("unsupported", Self.describe(url))
    }
    output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { throw DecodeError("unsupported", Self.describe(url)) }
    reader.add(output)
    guard reader.startReading() else { throw DecodeError("unsupported", Self.describe(url)) }
  }

  /// The next block, or nil at the end. A format change ends the block: the
  /// bytes so far are in the old format, and the new one starts the next.
  func read() throws -> [String: Any]? {
    var data = Data()
    var rate = 0
    var channels = 0
    var positionMs = 0

    while data.count < Self.blockBytes {
      guard let sample = pending ?? output.copyNextSampleBuffer() else {
        if reader.status == .failed {
          throw DecodeError("io", reader.error.map(String.init(describing:)))
        }
        break
      }
      pending = nil

      guard let format = CMSampleBufferGetFormatDescription(sample),
        let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee
      else { continue }
      let sampleRate = Int(asbd.mSampleRate)
      let sampleChannels = Int(asbd.mChannelsPerFrame)
      if !data.isEmpty && (sampleRate != rate || sampleChannels != channels) {
        pending = sample
        break
      }
      rate = sampleRate
      channels = sampleChannels

      if let block = CMSampleBufferGetDataBuffer(sample) {
        let length = CMBlockBufferGetDataLength(block)
        var bytes = Data(count: length)
        let status = bytes.withUnsafeMutableBytes { raw -> OSStatus in
          guard let base = raw.baseAddress else { return -1 }
          return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
        }
        if status == kCMBlockBufferNoErr { data.append(bytes) }
      }
      let end = CMTimeAdd(CMSampleBufferGetPresentationTimeStamp(sample), CMSampleBufferGetDuration(sample))
      if end.isNumeric { positionMs = Int(end.seconds * 1000) }
    }

    if data.isEmpty { return nil }
    return [
      "pcm": FlutterStandardTypedData(bytes: data),
      "sampleRate": rate,
      "channels": channels,
      "positionMs": positionMs,
    ]
  }

  func close() {
    reader.cancelReading()
  }

  /// Runs async AVFoundation loading to completion on this thread. Only safe
  /// because the decoder channel's task queue is a plain background queue,
  /// never the main thread and never a Swift concurrency executor.
  private static func blocking<T>(_ operation: @escaping @Sendable () async throws -> T) throws -> T {
    let semaphore = DispatchSemaphore(value: 0)
    var outcome: Result<T, Error> = .failure(DecodeError("io", "not run"))
    Task.detached {
      do {
        outcome = .success(try await operation())
      } catch {
        outcome = .failure(error)
      }
      semaphore.signal()
    }
    semaphore.wait()
    return try outcome.get()
  }

  /// A format AVFoundation does not read, named by its extension.
  private static func describe(_ url: URL) -> String? {
    switch url.pathExtension.lowercased() {
    case "ogg", "oga": return "Ogg"
    case "opus": return "Opus"
    case "webm", "weba": return "WebM"
    case "wma": return "Windows Media"
    case "amr": return nil
    default: return nil
    }
  }
}
