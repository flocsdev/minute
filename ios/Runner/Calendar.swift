import EventKit
import Flutter

/// `dev.flocs.minute/calendar` — the events around the start of a recording, to
/// name it after the meeting it is of. See docs/eng/04-audio-capture.md §8.
///
/// What goes to Dart of an event is its title, its times, and whether it was
/// cancelled or declined. The attendees are looked at for that last one only,
/// because EventKit says nowhere else what the phone's owner answered.
///
/// Access is asked for by `permission_handler`, not here.
final class CalendarBridge: NSObject {
  private let channel: FlutterMethodChannel
  private let io = DispatchQueue(
    label: "dev.flocs.minute.calendar", qos: .userInitiated, attributes: .concurrent
  )

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.flocs.minute/calendar", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "events" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
      let from = args["fromMs"] as? NSNumber,
      let to = args["toMs"] as? NSNumber
    else {
      result(FlutterError(code: "arguments", message: "no window", details: nil))
      return
    }
    // Without access EventKit has no events and no error. That is not a free
    // calendar, so it is said.
    guard Self.mayRead else {
      result(FlutterError(code: "calendar", message: "no access", details: nil))
      return
    }
    // The search is synchronous, and EventKit asks not to be kept waiting for on
    // the main thread. A store made here also sees access given a moment ago.
    io.async {
      let store = EKEventStore()
      let window = store.predicateForEvents(
        withStart: Self.date(from), end: Self.date(to), calendars: nil
      )
      let events = store.events(matching: window).map(Self.describe)
      DispatchQueue.main.async { result(events) }
    }
  }

  private static var mayRead: Bool {
    let status = EKEventStore.authorizationStatus(for: .event)
    if #available(iOS 17.0, *) { return status == .fullAccess }
    return status == .authorized
  }

  /// One entry per time a recurring event takes place, as EventKit returns them.
  private static func describe(_ event: EKEvent) -> [String: Any] {
    let me = event.attendees?.first { $0.isCurrentUser }
    return [
      "title": event.title ?? "",
      "beginMs": milliseconds(event.startDate),
      "endMs": milliseconds(event.endDate),
      "allDay": event.isAllDay,
      "declined": me?.participantStatus == .declined,
      "cancelled": event.status == .canceled,
    ]
  }

  private static func date(_ milliseconds: NSNumber) -> Date {
    Date(timeIntervalSince1970: milliseconds.doubleValue / 1000)
  }

  private static func milliseconds(_ date: Date) -> Int {
    Int((date.timeIntervalSince1970 * 1000).rounded())
  }
}
