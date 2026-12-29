import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/calendar/calendar_namer.dart';
import 'package:minute/features/calendar/meeting_name.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

import '../../support/fakes.dart';
import '../../support/log_capture.dart';

void main() {
  final startedAt = DateTime(2026, 7, 21, 14, 5, 12);
  const meeting = 'Harbour project';

  late AppDatabase db;
  late RecordingRepository repo;
  late FakeCalendarPort calendar;
  late CalendarNamer namer;

  setUp(() {
    db = AppDatabase.memory();
    addTearDown(db.close);
    repo = DriftRecordingRepository(db);
    calendar = FakeCalendarPort(
      events: [
        CalendarEvent(
          title: meeting,
          begin: DateTime(2026, 7, 21, 14),
          end: DateTime(2026, 7, 21, 15),
        ),
      ],
    );
    namer = CalendarNamer(
      calendar: calendar,
      repository: repo,
      patience: const Duration(milliseconds: 20),
    );
  });

  Future<int> record({String? importedFrom}) async =>
      (await repo.startRecording(
        uuid: 'one',
        title: timestampTitle(startedAt),
        startedAt: startedAt,
        asrModelId: 'sensevoice-small-int8-2025-09-09',
        effectiveSampleRate: 16000,
        importedFrom: importedFrom,
      )).id;

  test('names an unnamed recording by when it began', () async {
    final id = await record();
    await namer.name(id);

    final recording = await repo.byId(id);
    expect(recording?.title, meeting);
    expect(recording?.titleIsAuto, isFalse);
    expect(calendar.reads, [
      (startedAt, startedAt.add(const Duration(minutes: 10))),
    ]);
  });

  test('a summary does not rename it afterwards', () async {
    final id = await record();
    await namer.name(id);
    await repo.replaceSummary(
      id,
      const NewSummary(
        title: 'Photographs without dates',
        prose: 'Four hundred photographs came without dates.',
        generatedBy: 'gemma',
        shape: SummaryShape.meeting,
      ),
    );

    expect((await repo.byId(id))?.title, meeting);
    final row = (await repo.watchAll().first).single;
    expect(row.lead, meeting);
    expect(row.gistUnderLead, 'Four hundred photographs came without dates.');
  });

  test('a name somebody gave it stays, also one given while the calendar was '
      'being read', () async {
    final id = await record();
    calendar.busy = Completer<void>();
    final naming = namer.name(id);
    await repo.rename(id, 'Boats');
    calendar.busy?.complete();
    await naming;
    expect((await repo.byId(id))?.title, 'Boats');

    await namer.name(id);
    expect((await repo.byId(id))?.title, 'Boats');
    expect(calendar.reads, hasLength(1), reason: 'nothing to look for');
  });

  test('an import, or a recording that is gone, is not looked up', () async {
    await namer.name(await record(importedFrom: 'harbour.m4a'));
    await namer.name(404);
    expect(calendar.reads, isEmpty);
  });

  group('the time stays, and the log does not say what was read', () {
    Future<String> attempt(int id) async =>
        (await printedBy(() => namer.name(id))).join('\n');

    test('when the platform fails', () async {
      final id = await record();
      calendar.failure = PlatformException(code: 'calendar', message: meeting);
      expect(
        await attempt(id),
        allOf(
          contains('recording $id not named from the calendar'),
          contains('PlatformException(calendar)'),
          isNot(contains(meeting)),
        ),
      );
      expect((await repo.byId(id))?.titleIsAuto, isTrue);
    });

    test('when the calendar does not answer in time, whatever it says '
        'later', () async {
      final id = await record();
      calendar.busy = Completer<void>();
      expect(await attempt(id), contains('TimeoutException'));

      calendar.busy?.complete();
      await pumpEventQueue();
      expect((await repo.byId(id))?.titleIsAuto, isTrue);
    });

    test('when there are two meetings', () async {
      final id = await record();
      calendar.events = [
        ...calendar.events,
        CalendarEvent(
          title: 'Budget review',
          begin: startedAt,
          end: startedAt.add(const Duration(hours: 1)),
        ),
      ];
      expect(
        await attempt(id),
        allOf(contains('no single meeting'), isNot(contains('Budget'))),
      );
      expect((await repo.byId(id))?.titleIsAuto, isTrue);
    });
  });
}
