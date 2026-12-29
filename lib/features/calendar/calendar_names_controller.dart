/// Turning *Names from calendar* on and off, and whether it can do its work.
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import 'calendar_port.dart';

/// The setting, and what is known of the access it needs.
///
/// The two part ways: access can be withdrawn in the phone's settings while the
/// setting is on, and a restored backup turns the setting on where it was never
/// given.
class CalendarNames {
  const CalendarNames({required this.on, this.access});

  final bool on;

  /// Null until there was a reason to look: nothing is asked while the setting
  /// is off and nobody touches it.
  final CalendarAccess? access;

  /// Why it cannot do what it says, or null when nothing is known to be wrong.
  CalendarAccess? get missing =>
      access == CalendarAccess.granted ? null : access;
}

/// Lives as long as the row that shows it, so a refusal is said in the visit it
/// happened in and not again the next time Settings is opened.
class CalendarNamesController extends Notifier<CalendarNames> {
  @override
  CalendarNames build() {
    final on = ref.watch(
      preferencesProvider.select((p) => p.value?.namesFromCalendar ?? false),
    );
    // Access is given and taken on a page of the system's, and coming back from
    // it is the only sign of either.
    final lifecycle = AppLifecycleListener(onResume: () => unawaited(_look()));
    ref.onDispose(lifecycle.dispose);

    if (on) unawaited(Future.microtask(_look));
    return CalendarNames(on: on, access: _access);
  }

  /// Outlives a rebuild, which every change of the setting is.
  CalendarAccess? _access;

  /// Turns it on, once the calendar may be read. Refused, it stays as it was.
  Future<void> turnOn() async {
    CalendarAccess access;
    try {
      access = await ref.read(calendarPortProvider).requestAccess();
    } on Object catch (error, stack) {
      logError('calendar', 'could not ask for access', error, stack);
      access = CalendarAccess.denied;
    }
    await _found(access, turnOn: true);
  }

  Future<void> turnOff() async {
    _access = null;
    state = CalendarNames(on: state.on);
    await _store(on: false);
  }

  /// Reads the access again, where the answer matters.
  Future<void> _look() async {
    if (!ref.mounted) return;
    // Somebody who was sent to the phone's settings to allow this, and did,
    // has turned it on.
    final sentToSettings = _access == CalendarAccess.blocked;
    if (!state.on && !sentToSettings) return;
    try {
      final access = await ref.read(calendarPortProvider).access();
      // Android does not say here that it has stopped asking.
      if (access != CalendarAccess.granted && sentToSettings) return;
      await _found(access, turnOn: sentToSettings);
    } on Object catch (error, stack) {
      logError('calendar', 'could not read the access', error, stack);
    }
  }

  Future<void> _found(CalendarAccess access, {required bool turnOn}) async {
    if (!ref.mounted) return;
    _access = access;
    state = CalendarNames(on: state.on, access: access);
    if (turnOn && access == CalendarAccess.granted && !state.on) {
      await _store(on: true);
    }
  }

  Future<void> _store({required bool on}) => ref
      .read(preferencesStoreProvider)
      .put(PreferenceKey.namesFromCalendar, storedFlag(value: on));
}

final calendarNamesProvider =
    NotifierProvider.autoDispose<CalendarNamesController, CalendarNames>(
      CalendarNamesController.new,
    );
