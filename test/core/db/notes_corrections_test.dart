/// The schema v2 surface: cleaned text, notes, and correction hints.
///
/// The rules being defended here are product rules, not storage details.
/// Cleanup may never lose the record; a re-run replaces rather than stacks; a
/// hint list that says the same thing twice steals room from the prefix.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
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

  Future<Recording> newRecording() => repo.startRecording(
    uuid: 'r1',
    title: 'Platform sync',
    startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
    asrModelId: 'sensevoice-small-int8-2025-09-09',
    effectiveSampleRate: 16000,
  );

  Future<Recording> withOneSegment(String text) async {
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      NewSegment(
        idx: 0,
        start: Duration.zero,
        end: const Duration(milliseconds: 2400),
        text: text,
      ),
    ]);
    return rec;
  }

  group('cleaned text', () {
    test('is what displayText prefers once it exists', () async {
      final rec = await withOneSegment('SO UM THE AUDIT CLOSES ON THE TWENTY THIRD');

      var segment = (await repo.segmentsOf(rec.id)).single;
      expect(segment.displayText, 'SO UM THE AUDIT CLOSES ON THE TWENTY THIRD');

      await repo.setCleanedText(rec.id, 0, 'The audit closes on the 23rd.');

      segment = (await repo.segmentsOf(rec.id)).single;
      expect(segment.displayText, 'The audit closes on the 23rd.');
      expect(segment.text, 'SO UM THE AUDIT CLOSES ON THE TWENTY THIRD');
    });

    test('an empty result leaves the raw transcript standing', () async {
      // The single most important rule in the cleanup path: cleanup is an
      // enhancement and must never be able to lose the record.
      final rec = await withOneSegment('THE AUDIT CLOSES');

      await repo.setCleanedText(rec.id, 0, '   \n  ');

      final segment = (await repo.segmentsOf(rec.id)).single;
      expect(segment.cleanedText, isNull);
      expect(segment.displayText, 'THE AUDIT CLOSES');
    });

    test('writes only the addressed segment', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'FIRST',
        ),
        const NewSegment(
          idx: 1,
          start: Duration(seconds: 2),
          end: Duration(seconds: 4),
          text: 'SECOND',
        ),
      ]);

      await repo.setCleanedText(rec.id, 1, 'Second.');

      final segments = await repo.segmentsOf(rec.id);
      expect(segments[0].cleanedText, isNull);
      expect(segments[1].cleanedText, 'Second.');
    });
  });

  group('a line a person corrected', () {
    Future<TranscriptSegment> line(Recording rec) async =>
        (await repo.segmentsOf(rec.id)).single;

    Future<void> correct(Recording rec, String text) async =>
        repo.correctSegment(
          recordingId: rec.id,
          segmentId: (await line(rec)).id,
          text: text,
        );

    test('shows their words, and keeps what was recognised', () async {
      final rec = await withOneSegment('FOR HUNDRED EUROS');
      await correct(rec, ' Four hundred\n euros. ');

      final segment = await line(rec);
      expect(segment.displayText, 'Four hundred euros.');
      expect(segment.text, 'FOR HUNDRED EUROS');
      expect(segment.isCorrected, isTrue);
      expect(correctedLines([segment]), 1);
    });

    test('no cleanup replaces it, and they can correct it again', () async {
      final rec = await withOneSegment('FOR HUNDRED EUROS');
      await correct(rec, 'Four hundred euros.');
      await repo.setCleanedText(rec.id, 0, 'For hundred euros.');
      expect((await line(rec)).displayText, 'Four hundred euros.');

      await correct(rec, 'Four hundred euros, then.');
      expect((await line(rec)).displayText, 'Four hundred euros, then.');
    });

    test('is never blank, and never quietly nowhere', () async {
      final rec = await withOneSegment('FOR HUNDRED EUROS');
      await expectLater(correct(rec, '  \n '), throwsArgumentError);
      expect((await line(rec)).isCorrected, isFalse);

      // Transcribe again replaced the rows while the sheet was open.
      await expectLater(
        repo.correctSegment(recordingId: rec.id, segmentId: 999, text: 'x'),
        throwsStateError,
      );
    });

    test('leaves the summary as it was', () async {
      final rec = await withOneSegment('FOR HUNDRED EUROS');
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'It costs for hundred euros.',
        generatedBy: 'gemma-4-e2b',
      );
      await correct(rec, 'Four hundred euros.');

      expect(
        (await repo.notesOf(rec.id)).single.body,
        'It costs for hundred euros.',
      );
      expect((await repo.byId(rec.id))?.summaryPending, isFalse);
    });

    test('has the recording embedded for search again', () async {
      final rec = await withOneSegment('FOR HUNDRED EUROS');
      Future<int?> embeddedAt() async => (await db
              .customSelect('SELECT embedded_at FROM recordings')
              .getSingle())
          .read<int?>('embedded_at');
      await db.customStatement('UPDATE recordings SET embedded_at = 1');
      expect(await embeddedAt(), 1);

      await correct(rec, 'Four hundred euros.');
      expect(await embeddedAt(), isNull);
    });
  });

  group('notes', () {
    test('a re-run replaces rather than stacks', () async {
      final rec = await newRecording();

      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'First pass.',
        generatedBy: 'qwen3-1.7b-q4-k-m',
      );
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'Second pass.',
        generatedBy: 'qwen3-4b-q4-k-m',
      );

      final notes = await repo.notesOf(rec.id);
      expect(notes, hasLength(1));
      expect(notes.single.body, 'Second pass.');
      expect(notes.single.generatedBy, 'qwen3-4b-q4-k-m');
    });

    test('summary and action items coexist', () async {
      final rec = await newRecording();

      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'The audit closes on the 23rd.',
        generatedBy: 'qwen3-1.7b-q4-k-m',
      );
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.actionItems,
        title: 'Actions',
        body: 'Devrim — confirm audit close date (Thu)\nMaya — brief the team',
        generatedBy: 'qwen3-1.7b-q4-k-m',
      );

      final notes = await repo.notesOf(rec.id);
      expect(notes.map((n) => n.kind), [
        NoteKind.summary,
        NoteKind.actionItems,
      ]);

      final actions = notes.firstWhere((n) => n.kind == NoteKind.actionItems);
      expect(actions.lines, hasLength(2));
      expect(actions.lines.first, startsWith('Devrim'));
    });

    test('notes come in reading order, whenever each was written', () async {
      final rec = await newRecording();
      for (final kind in [
        NoteKind.userNote,
        NoteKind.actionItems,
        NoteKind.keyPoints,
        NoteKind.summary,
      ]) {
        await repo.upsertNote(
          recordingId: rec.id,
          kind: kind,
          title: kind.name,
          body: 'x',
        );
      }

      expect(
        [for (final note in await repo.notesOf(rec.id)) note.kind],
        [
          NoteKind.summary,
          NoteKind.keyPoints,
          NoteKind.actionItems,
          NoteKind.userNote,
        ],
      );
    });

    test('a human note is not marked as generated', () async {
      final rec = await newRecording();

      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.userNote,
        title: 'Note',
        body: 'Ask about the vendor contract.',
      );

      final note = (await repo.notesOf(rec.id)).single;
      expect(note.isGenerated, isFalse);
      expect(note.generatedAt, isNull);
    });

    test('watchNotes re-emits when a note is replaced', () async {
      final rec = await newRecording();
      final bodies = <String>[];
      final sub = repo
          .watchNotes(rec.id)
          .listen((notes) => bodies.addAll(notes.map((n) => n.body)));

      await pumpEventQueue();
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'First.',
        generatedBy: 'qwen3-1.7b-q4-k-m',
      );
      await pumpEventQueue();
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'Second.',
        generatedBy: 'qwen3-1.7b-q4-k-m',
      );
      await pumpEventQueue();
      await sub.cancel();

      expect(bodies, ['First.', 'Second.']);
    });
  });

  group('corrections', () {
    test('the misheard form is normalized so hints do not duplicate', () async {
      await repo.upsertCorrection(wrong: 'Dev Rim', right: 'Devrim');
      await repo.upsertCorrection(wrong: '  dev rim ', right: 'Devrim Şahin');

      final all = await repo.corrections();
      expect(all, hasLength(1));
      expect(all.single.wrong, 'dev rim');
      expect(all.single.right, 'Devrim Şahin');
    });

    test('the intended casing survives', () async {
      await repo.upsertCorrection(wrong: 'open telemetry', right: 'OpenTelemetry');
      expect((await repo.corrections()).single.right, 'OpenTelemetry');
    });

    test('most-used first, so a bounded prefix keeps the useful ones', () async {
      await repo.upsertCorrection(wrong: 'a', right: 'Alpha');
      await repo.upsertCorrection(wrong: 'b', right: 'Beta');
      await db.customStatement(
        "UPDATE corrections SET hit_count = 7 WHERE wrong = 'b'",
      );

      expect(
        (await repo.corrections()).map((c) => c.right),
        ['Beta', 'Alpha'],
      );
    });
  });

  group('taking a correction back', () {
    Future<List<String>> wrongs() async =>
        [for (final c in await repo.corrections()) c.wrong];

    test('removes that one, and Undo puts it back where it stood', () async {
      for (final wrong in ['a', 'b', 'c']) {
        await repo.upsertCorrection(wrong: wrong, right: wrong.toUpperCase());
      }
      final removed = await repo.deleteCorrection('b');
      expect(await wrongs(), ['a', 'c']);

      await repo.restoreCorrection(removed!);
      expect(await wrongs(), ['a', 'b', 'c']);
      expect((await repo.corrections())[1].right, 'B');
    });

    test('is nothing when it is not there', () async {
      expect(await repo.deleteCorrection('b'), isNull);
    });

    test('and Undo does not undo a newer decision', () async {
      await repo.upsertCorrection(wrong: 'b', right: 'Beta');
      final removed = await repo.deleteCorrection('b');
      await repo.upsertCorrection(wrong: 'b', right: 'Bee');
      await repo.restoreCorrection(removed!);

      expect((await repo.corrections()).single.right, 'Bee');
    });

    test('the live list follows', () async {
      final seen = <List<String>>[];
      final sub = repo.watchCorrections().listen(
        (all) => seen.add([for (final c in all) c.wrong]),
      );
      await pumpEventQueue();
      await repo.upsertCorrection(wrong: 'a', right: 'Alpha');
      await pumpEventQueue();
      await repo.deleteCorrection('a');
      await pumpEventQueue();
      await sub.cancel();

      expect(seen, [
        <String>[],
        ['a'],
        <String>[],
      ]);
    });

    test('and is newest first, whatever order cleanup reads them in', () async {
      for (final wrong in ['a', 'b', 'c']) {
        await repo.upsertCorrection(wrong: wrong, right: wrong.toUpperCase());
      }
      expect(
        [for (final c in await repo.watchCorrections().first) c.wrong],
        ['c', 'b', 'a'],
      );
      expect(await wrongs(), ['a', 'b', 'c']);
    });
  });

  group('a note someone wrote', () {
    Future<List<Note>> notes(Recording rec) => repo.notesOf(rec.id);

    test('is kept trimmed, replaced, and marked as nobody else\'s', () async {
      final rec = await newRecording();
      await repo.writeUserNote(rec.id, '  Ask again Thursday.\n');
      await repo.writeUserNote(rec.id, 'Ask again Friday.');

      final note = (await notes(rec)).single;
      expect(note.kind, NoteKind.userNote);
      expect(note.body, 'Ask again Friday.');
      expect(note.title, 'My note');
      expect(note.isGenerated, isFalse);
    });

    test('is deleted by emptying it, and nothing else is', () async {
      final rec = await newRecording();
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'The audit closes.',
        generatedBy: 'q',
      );
      await repo.writeUserNote(rec.id, 'Ask again.');
      await repo.writeUserNote(rec.id, ' \n ');
      expect((await notes(rec)).map((n) => n.kind), [NoteKind.summary]);

      // Emptying what was never written is not an error.
      await repo.writeUserNote(rec.id, '');
      expect(await notes(rec), hasLength(1));
    });
  });
}
