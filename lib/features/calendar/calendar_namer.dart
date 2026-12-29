/// Names a recording after the meeting it is of.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../library/recording_repository.dart';
import 'calendar_port.dart';
import 'meeting_name.dart';

class CalendarNamer {
  const CalendarNamer({
    required this.calendar,
    required this.repository,
    this.patience = const Duration(seconds: 5),
  });

  final CalendarPort calendar;
  final RecordingRepository repository;

  /// How long the calendar has to answer. A provider that syncs before it
  /// answers can take as long as its server does.
  final Duration patience;

  /// Gives [recordingId] the name of the meeting it began in, if there is one,
  /// and it has no name by then.
  ///
  /// Never throws, and nothing waits for it. Whatever goes wrong, the recording
  /// keeps its time as its name.
  Future<void> name(int recordingId) async {
    try {
      final recording = await repository.byId(recordingId);
      if (recording == null || !recording.titleIsAuto) return;

      final start = recording.startedAt;
      final events = await calendar
          .eventsBetween(start, start.add(earliestBeforeMeeting))
          .timeout(patience);
      final name = meetingNameAt(start, events);
      if (name == null) {
        logInfo('calendar', 'no single meeting for recording $recordingId');
        return;
      }
      await repository.nameIfUnnamed(recordingId, name);
    } on Object catch (error) {
      logWarning(
        'calendar',
        'recording $recordingId not named from the calendar',
        error,
      );
    }
  }
}

final calendarNamerProvider = Provider<CalendarNamer>(
  (ref) => CalendarNamer(
    calendar: ref.watch(calendarPortProvider),
    repository: ref.watch(recordingRepositoryProvider),
  ),
);
