// DESIGN BRIEF: someone with an archive full of times, whose meetings all have
// names already, in the calendar on the same phone.
// LANGUAGE: instrument · live · candid → the row says whether it is on, and
// when it is on and cannot work it says that too; the sheet says what is read.

// Framework: Flutter
// Screen: Settings → Names from calendar

/// **Job:** let a new recording take the name of the meeting it is of.
///
/// The only setting that needs a permission of its own, so it is the only one
/// that can be on and do nothing. Access is taken away on a page of the
/// system's, long after anybody thought about this row.
///
/// STATES: off, on. Refused — off, and why. Refused for good — off, why, and
/// the way to the phone's settings; allowed there, it is on when they come
/// back. Withdrawn — on, what that costs, and the way to allow it again.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../shared/system_settings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../calendar/calendar_names_controller.dart';
import '../../calendar/calendar_port.dart';
import '../../calendar/meeting_name.dart';
import 'settings_parts.dart';

class CalendarNamesRow extends ConsumerWidget {
  const CalendarNamesRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(calendarNamesProvider);
    final controller = ref.read(calendarNamesProvider.notifier);

    final action = switch (names) {
      CalendarNames(missing: CalendarAccess.blocked) => QuietAction(
        label: 'Open phone settings',
        onTap: () =>
            unawaited(openSystemSettings(context, toAllow: 'the calendar')),
      ),
      CalendarNames(on: true, missing: CalendarAccess.denied) => QuietAction(
        label: 'Allow the calendar',
        onTap: () => unawaited(controller.turnOn()),
      ),
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModeRow(
          label: 'Names from calendar',
          answer: names.on ? 'On' : 'Off',
          note: noteFor(names),
          onTap: () => unawaited(_choose(context, controller, on: names.on)),
        ),
        if (action != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MinuteSpace.lg,
              0,
              MinuteSpace.lg,
              MinuteSpace.md,
            ),
            child: action,
          ),
      ],
    );
  }

  /// Why it does not do what it says, or nothing when it does. Public for the
  /// widget test.
  static String? noteFor(CalendarNames names) => switch (names) {
    CalendarNames(missing: null) => null,
    CalendarNames(on: true) =>
      'Minute has no access to the calendar, so new recordings are named by '
          'their time',
    CalendarNames(missing: CalendarAccess.blocked) =>
      "Minute has no access to the calendar. Allow it in the phone's settings "
          'to turn this on.',
    CalendarNames() =>
      'Minute has no access to the calendar, so this stays off',
  };

  static Future<void> _choose(
    BuildContext context,
    CalendarNamesController controller, {
    required bool on,
  }) async {
    final chosen = await showSettingsSheet<bool>(
      context,
      title: 'Names from calendar',
      blurb: 'Applies to recordings from now on.',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<bool>(
            title: 'On',
            detail:
                'A recording you start in a meeting, or up to '
                '${earliestBeforeMeeting.inMinutes} minutes before it, takes '
                'its name. With two meetings at that time it takes neither. '
                'The calendar is read on this phone and never sent.',
            selected: on,
            value: true,
          ),
          SheetOption<bool>(
            title: 'Off',
            detail:
                'A recording is named by its time until it has a summary, and '
                'the calendar is not read',
            selected: !on,
            value: false,
          ),
        ],
      ),
    );

    if (chosen == null) return;
    await (chosen ? controller.turnOn() : controller.turnOff());
  }
}
