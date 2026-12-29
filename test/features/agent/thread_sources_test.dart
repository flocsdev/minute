/// Which recording a path in a kept answer meant.
///
/// What this finds is deleted, so both directions matter: an answer that read
/// the recording must be found, and one that may have read another must not.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/agent/thread_sources.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

void main() {
  late AppDatabase db;
  late RecordingRepository repo;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
  });

  tearDown(() => db.close());

  /// A recording as the app makes one: called by its time until it gets
  /// [title], if it ever does.
  Future<int> record(
    String? title, {
    DateTime? at,
    String? importedFrom,
  }) async {
    final startedAt = at ?? DateTime(2026, 7, 21, 14, 5, 40);
    final recording = await repo.startRecording(
      uuid: '$title-$at-$importedFrom',
      title: timestampTitle(startedAt),
      startedAt: startedAt,
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
      importedFrom: importedFrom,
    );
    if (title != null) await repo.rename(recording.id, title);
    return recording.id;
  }

  SavedAskTurn turn({
    String answer = '',
    List<AskStep> trail = const [],
    DateTime? askedAt,
  }) => SavedAskTurn(
    id: 1,
    threadId: 1,
    position: 0,
    question: 'When does the audit close?',
    answer: answer,
    provenance: 'ANSWER · WRITTEN ON THIS DEVICE',
    offDevice: false,
    askedAt: askedAt ?? DateTime(2026, 7, 30),
    trail: trail,
  );

  Future<Set<int>> readBy(
    SavedAskTurn turn, {
    List<NamedNote> notes = const [],
  }) async => ThreadSources(
    recordings: await db.select(db.recordings).get(),
    notes: notes,
  ).readBy(turn);

  Future<Set<int>> cited(String path, {DateTime? askedAt}) =>
      readBy(turn(answer: 'On Thursday ($path:4).', askedAt: askedAt));

  test('finds what the answer cites and what its steps showed', () async {
    final sync = await record('Platform sync');
    final review = await record('Design review');
    final retro = await record('Retro');
    final unread = await record('Unread');

    final found = await readBy(
      turn(
        answer: 'Thursday (/recordings/2026-07-21/platform-sync.md:4).',
        trail: const [
          AskStep(
            summary: 'read_file "/recordings/2026-07-21/design-review.md"',
          ),
          // The way a grep prints them.
          AskStep(
            summary: 'grep "audit"',
            output: 'recordings/2026-07-21/retro.md:34: the audit',
          ),
          AskStep(
            summary: 'read_file "/recordings/2026-07-21/unread.md"',
            output: 'no such file',
            isError: true,
          ),
        ],
      ),
    );

    expect(found, {sync, review, retro});
    expect(found, isNot(contains(unread)));
  });

  test('two of a name on one day are told apart by the id', () async {
    final first = await record('Standup');
    final second = await record('Standup', at: DateTime(2026, 7, 21, 16));
    const day = '/recordings/2026-07-21';
    expect(await cited('$day/standup-$first.md'), {first});
    expect(await cited('$day/standup-$second.md'), {second});
    expect(
      await cited('$day/standup.md'),
      isEmpty,
      reason: 'it could have meant either',
    );
    // Before the second one there was nothing else it could have meant.
    expect(await cited('$day/standup.md', askedAt: DateTime(2026, 7, 21, 15)), {
      first,
    });
  });

  test('the same name on another day is another recording', () async {
    await record('Standup');
    final next = await record('Standup', at: DateTime(2026, 7, 22, 9));
    expect(await cited('/recordings/2026-07-22/standup.md'), {next});
    expect(await cited('/recordings/2026-07-23/standup.md'), isEmpty);
  });

  test('a deleted recording still counts as one a path could mean', () async {
    final first = await record('Standup');
    await record('Standup', at: DateTime(2026, 7, 21, 16));
    await repo.softDelete(first);
    expect(await cited('/recordings/2026-07-21/standup.md'), isEmpty);
  });

  test('knows the timestamp a recording was called before its title', () async {
    final named = await record('Platform sync');
    await record('Design review', at: DateTime(2026, 7, 21, 16));
    const day = '/recordings/2026-07-21';
    expect(await cited('$day/2026-07-21-14-05.md'), {named});
    // Named at the tap, started a slow model load later.
    expect(await cited('$day/2026-07-21-14-04.md'), {named});
  });

  test('knows the timestamp a recording was called before the calendar named '
      'it', () async {
    final at = DateTime(2026, 7, 21, 14, 5, 40);
    final named = await record(null, at: at);
    final unnamed = await record(null, at: DateTime(2026, 7, 21, 16));
    // What an answer written in the seconds before it was named cites.
    const before = '/recordings/2026-07-21/2026-07-21-14-05.md';
    expect(await cited(before), {named});

    await repo.nameIfUnnamed(named, 'Harbour project: weekly');
    expect(await cited(before), {named});
    expect(await cited('/recordings/2026-07-21/harbour-project-weekly.md'), {
      named,
    });
    expect(await cited('/recordings/2026-07-21/2026-07-21-16-00.md'), {
      unnamed,
    });
  });

  test('knows the file name an import came with', () async {
    final imported = await record(
      'Interview with Dana',
      importedFrom: 'New_Recording_7.m4a',
    );
    await record('Design review');
    expect(await cited('/recordings/2026-07-21/new-recording-7.md'), {
      imported,
    });
  });

  group('a name nobody has any more', () {
    test('is the only recording of the day it can have been', () async {
      final only = await record('Platform sync');
      await record('Standup', at: DateTime(2026, 7, 22, 9));
      expect(await cited('/recordings/2026-07-21/weekly.md'), {only});
    });

    test('is nobody\'s when there are two', () async {
      await record('Platform sync');
      final second = await record('Design review');
      expect(await cited('/recordings/2026-07-21/weekly.md'), isEmpty);
      expect(await cited('/recordings/2026-07-21/weekly-$second.md'), {
        second,
      }, reason: 'an id outlives a title');
    });

    test('is not one that still has its first title', () async {
      final named = await record('Platform sync');
      await record(null, at: DateTime(2026, 7, 21, 16));
      expect(await cited('/recordings/2026-07-21/weekly.md'), {named});
    });
  });

  group('a note', () {
    NamedNote note(
      int id,
      int recordingId, {
      NoteKind kind = NoteKind.summary,
      DateTime? at,
    }) => (
      id: id,
      recordingId: recordingId,
      title: 'Summary',
      kind: kind,
      createdAt: (at ?? DateTime(2026, 7, 21)).millisecondsSinceEpoch,
    );

    test('stands for its recording', () async {
      final sync = await record('Platform sync');
      final review = await record('Design review');
      final notes = [
        note(8, sync),
        note(9, review),
        note(10, review, kind: NoteKind.actionItems),
      ];
      Future<Set<int>> read(String path) =>
          readBy(turn(answer: '($path:3)'), notes: notes);

      expect(await read('/notes/summary-summary-8.md'), {sync});
      expect(await read('/notes/summary-actions.md'), {review});
      expect(await read('/notes/summary-summary.md'), isEmpty);
    });

    test('written after the answer was not what it read', () async {
      final sync = await record('Platform sync');
      final review = await record('Design review');
      final found = await readBy(
        turn(answer: '(/notes/summary-summary.md:3)'),
        notes: [
          note(8, sync),
          note(9, review, at: DateTime(2026, 8)),
        ],
      );
      expect(found, {sync});
    });
  });
}
