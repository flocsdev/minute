/// The phone's calendar (`docs/eng/04-audio-capture.md` §8).
///
/// Read, never written, and only the events around the start of a recording.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import 'meeting_name.dart';

/// Whether Minute may read the calendar. The names are the channel's.
enum CalendarAccess {
  granted,

  /// Not given, and the phone can be asked for it.
  denied,

  /// Not given, and the phone does not ask again: only its settings can.
  blocked,
}

abstract interface class CalendarPort {
  /// Asks nobody. Android does not say here whether it would still ask, so a
  /// [CalendarAccess.blocked] may come back as [CalendarAccess.denied].
  Future<CalendarAccess> access();

  /// Shows the system's question, if the system still shows it.
  Future<CalendarAccess> requestAccess();

  /// Every event that overlaps the time between [from] and [to], a recurring
  /// one as it falls there.
  Future<List<CalendarEvent>> eventsBetween(DateTime from, DateTime to);
}

/// `permission_handler` asks on iOS and cannot on Android. The only permission
/// it has for reading a calendar is `calendarFullAccess`, which it refuses
/// without asking unless the manifest declares `WRITE_CALENDAR` as well, and
/// Minute has no business changing anybody's calendar. So Android's question is
/// asked by `Calendar.kt`, for `READ_CALENDAR` alone.
class PlatformCalendarPort implements CalendarPort {
  const PlatformCalendarPort({
    this.channel = const MethodChannel('dev.flocs.minute/calendar'),
  });

  final MethodChannel channel;

  static bool get _onAndroid => defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<CalendarAccess> access() async => _onAndroid
      ? _accessNamed(await channel.invokeMethod<String>('access'))
      : _accessOf(await Permission.calendarFullAccess.status);

  @override
  Future<CalendarAccess> requestAccess() async => _onAndroid
      ? _accessNamed(await channel.invokeMethod<String>('requestAccess'))
      : _accessOf(await Permission.calendarFullAccess.request());

  @override
  Future<List<CalendarEvent>> eventsBetween(DateTime from, DateTime to) async {
    final reply = await channel.invokeListMethod<Map<Object?, Object?>>(
      'events',
      {
        'fromMs': from.millisecondsSinceEpoch,
        'toMs': to.millisecondsSinceEpoch,
      },
    );
    return [
      for (final event in reply ?? const <Map<Object?, Object?>>[])
        ?_eventFrom(event),
    ];
  }

  static CalendarAccess _accessNamed(String? name) =>
      CalendarAccess.values.asNameMap()[name] ?? CalendarAccess.denied;

  static CalendarAccess _accessOf(PermissionStatus status) => switch (status) {
    PermissionStatus.granted => CalendarAccess.granted,
    // Restricted is a parent's or an employer's no. It is in the settings too.
    PermissionStatus.permanentlyDenied ||
    PermissionStatus.restricted => CalendarAccess.blocked,
    _ => CalendarAccess.denied,
  };

  /// Null for one without times, which cannot be placed.
  static CalendarEvent? _eventFrom(Map<Object?, Object?> map) {
    final (begin, end) = (map['beginMs'], map['endMs']);
    if (begin is! int || end is! int) return null;
    return CalendarEvent(
      title: map['title'] as String? ?? '',
      begin: DateTime.fromMillisecondsSinceEpoch(begin),
      end: DateTime.fromMillisecondsSinceEpoch(end),
      allDay: map['allDay'] == true,
      declined: map['declined'] == true,
      cancelled: map['cancelled'] == true,
    );
  }
}

final calendarPortProvider = Provider<CalendarPort>(
  (ref) => const PlatformCalendarPort(),
);
