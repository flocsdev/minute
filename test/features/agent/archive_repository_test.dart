import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

/// The archive as a filesystem, against real SQLite.
///
/// The collision rule and the path→row resolution are where the subtle bugs
/// live, and neither can be tested without rows: a slug is only ambiguous
/// relative to its neighbours.
void main() {
  late AppDatabase db;
  late RecordingRepository library;
  late ArchiveRepository archive;

  setUp(() {
    db = AppDatabase.memory();
    library = DriftRecordingRepository(db);
    archive = ArchiveRepository(db);
  });

  tearDown(() => db.close());

  var uuidCounter = 0;

  Future<Recording> record({
    required String title,
    DateTime? at,
    List<String> lines = const [],
  }) async {
    final recording = await library.startRecording(
      uuid: 'rec-${uuidCounter++}',
      title: title,
      startedAt: at ?? DateTime(2026, 7, 21, 10),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    if (lines.isNotEmpty) {
      await library.appendSegments(recording.id, [
        for (final (i, line) in lines.indexed)
          NewSegment(
            idx: i,
            start: Duration(seconds: i * 5),
            end: Duration(seconds: i * 5 + 4),
            text: line,
          ),
      ]);
    }
    return recording;
  }

  group('listing the namespace', () {
    test('the root names the three directories', () async {
      final entries = await archive.list(parseArchivePath('/'));
      expect(
        [for (final e in entries) e.name],
        ['recordings/', 'notes/', 'wiki/'],
      );
      expect(entries.every((e) => e.isDirectory), isTrue);
    });

    test('/wiki lists all four sections even when every one is empty', () async {
      // Phase 5 populates these. The agent still has to be able to walk the
      // namespace before then, without it being special-cased out.
      final entries = await archive.list(parseArchivePath('/wiki'));
      expect(
        [for (final e in entries) e.name],
        ['people/', 'projects/', 'topics/', 'orgs/'],
      );
    });

    test('an empty wiki section lists nothing rather than failing', () async {
      expect(await archive.list(parseArchivePath('/wiki/people')), isEmpty);
    });

    test('/recordings groups by local day, newest first', () async {
      await record(title: 'Older', at: DateTime(2026, 7, 19, 9));
      await record(title: 'Platform sync', at: DateTime(2026, 7, 21, 10));
      await record(title: 'Retro', at: DateTime(2026, 7, 21, 15));

      final entries = await archive.list(parseArchivePath('/recordings'));
      expect([for (final e in entries) e.name], ['2026-07-21/', '2026-07-19/']);
      expect(entries.first.detail, '2 recordings');
      expect(entries.last.detail, '1 recording');
    });

    test('a day lists its recordings with a readable descriptor', () async {
      await record(title: 'Platform sync');
      final entries = await archive.list(
        parseArchivePath('/recordings/2026-07-21'),
      );

      expect(entries.single.name, 'platform-sync.md');
      expect(entries.single.detail, contains('Platform sync'));
      expect(entries.single.isDirectory, isFalse);
    });

    test('a failed recording says so in the listing', () async {
      // The model should be able to see that a transcript is missing because
      // transcription failed, not because nothing was said.
      final recording = await record(title: 'Platform sync');
      await library.markFailed(recording.id, 'model load failed');

      final entries = await archive.list(
        parseArchivePath('/recordings/2026-07-21'),
      );
      expect(entries.single.detail, contains('transcription failed'));
    });

    test('a soft-deleted recording leaves the namespace entirely', () async {
      final recording = await record(title: 'Platform sync');
      await record(title: 'Retro');
      await library.softDelete(recording.id);

      final entries = await archive.list(
        parseArchivePath('/recordings/2026-07-21'),
      );
      expect([for (final e in entries) e.name], ['retro.md']);
    });

    test('an empty day directory lists nothing', () async {
      expect(
        await archive.list(parseArchivePath('/recordings/2026-01-01')),
        isEmpty,
      );
    });
  });

  group('the collision rule', () {
    test('a unique slug keeps the plain name', () async {
      await record(title: 'Platform sync');
      final entries = await archive.list(
        parseArchivePath('/recordings/2026-07-21'),
      );
      expect(entries.single.name, 'platform-sync.md');
    });

    test('two recordings sharing a slug both carry their row id', () async {
      final first = await record(title: 'Platform sync', at: DateTime(2026, 7, 21, 9));
      final second = await record(title: 'Platform sync', at: DateTime(2026, 7, 21, 14));

      final entries = await archive.list(
        parseArchivePath('/recordings/2026-07-21'),
      );
      expect(
        [for (final e in entries) e.name]..sort(),
        ['platform-sync-${first.id}.md', 'platform-sync-${second.id}.md']..sort(),
      );
    });

    test('titles differing only in punctuation still collide, and are handled',
        () async {
      // `Platform sync` and `Platform-sync!` slug identically. The rule has to
      // fire on the slug, not on the title.
      await record(title: 'Platform sync');
      await record(title: 'Platform-sync!');

      final entries = await archive.list(
        parseArchivePath('/recordings/2026-07-21'),
      );
      expect(entries, hasLength(2));
      expect(entries.every((e) => RegExp(r'-\d+\.md$').hasMatch(e.name)), isTrue);
    });

    test('the same slug on different days does not collide', () async {
      // A weekly meeting is the common case, and it should keep pretty paths.
      await record(title: 'Platform sync', at: DateTime(2026, 7, 21, 10));
      await record(title: 'Platform sync', at: DateTime(2026, 7, 28, 10));

      for (final day in ['2026-07-21', '2026-07-28']) {
        final entries = await archive.list(
          parseArchivePath('/recordings/$day'),
        );
        expect(entries.single.name, 'platform-sync.md', reason: 'on $day');
      }
    });

    test('a disambiguated name is stable when a neighbour is deleted', () async {
      // The reason the row id is used rather than an ordinal. With `-1`, `-2`
      // numbering, deleting the first recording renumbers the second — which
      // would silently repoint a citation the model already emitted at a
      // different recording.
      final first = await record(title: 'Platform sync', at: DateTime(2026, 7, 21, 9));
      final second = await record(title: 'Platform sync', at: DateTime(2026, 7, 21, 14));

      final before = '/recordings/2026-07-21/platform-sync-${second.id}.md';
      expect(await archive.document(parseArchivePath(before)), isNotNull);

      await library.softDelete(first.id);

      // The survivor's id-form path still resolves to the same recording.
      final document = await archive.document(parseArchivePath(before));
      expect(document, isNotNull);
      expect(document!.lines.first.anchor, RecordingAnchor(second.id));
    });
  });

  group('resolving a path to a document', () {
    test('the plain form resolves', () async {
      await record(title: 'Platform sync', lines: ['We cannot ship yet.']);
      final document = await archive.document(
        parseArchivePath('/recordings/2026-07-21/platform-sync.md'),
      );
      expect(document, isNotNull);
      expect(document!.line(1)!.text, '# Platform sync');
    });

    test('the id form resolves even when the slug is unique', () async {
      // list_dir emits the plain form here, but grep or an earlier turn may
      // have produced the id form. Both have to work, or a citation breaks
      // depending on which tool produced it.
      final recording = await record(title: 'Platform sync');
      final document = await archive.document(
        parseArchivePath(
          '/recordings/2026-07-21/platform-sync-${recording.id}.md',
        ),
      );
      expect(document, isNotNull);
    });

    test('a slug genuinely ending in a number resolves', () async {
      // `q3-review-3.md` parses as slug `q3-review` plus id 3. No such row
      // exists, so resolution has to fall back to the literal slug — which is
      // the ambiguity archive_paths deliberately defers to this layer.
      await record(title: 'Q3 review 3');
      final document = await archive.document(
        parseArchivePath('/recordings/2026-07-21/q3-review-3.md'),
      );
      expect(document, isNotNull);
      expect(document!.line(1)!.text, '# Q3 review 3');
    });

    test('a missing path is null rather than an exception', () async {
      expect(
        await archive.document(
          parseArchivePath('/recordings/2026-07-21/nothing-here.md'),
        ),
        isNull,
      );
    });

    test('a soft-deleted recording is unreadable', () async {
      final recording = await record(title: 'Platform sync');
      await library.softDelete(recording.id);
      expect(
        await archive.document(
          parseArchivePath('/recordings/2026-07-21/platform-sync.md'),
        ),
        isNull,
      );
    });

    test('a directory path yields no document', () async {
      expect(await archive.document(parseArchivePath('/recordings')), isNull);
      expect(await archive.document(parseArchivePath('/')), isNull);
    });

    test('speaker attribution reaches the document', () async {
      final recording = await record(title: 'Platform sync', lines: ['We cannot ship.']);
      final speakerId = await library.enrollSpeaker(
        name: 'Maya',
        embedding: Float32List(192),
        embeddingModelId: 'campplus-sv-en-voxceleb-16k',
      );
      await library.attributeSegment(
        recordingId: recording.id,
        idx: 0,
        speakerId: speakerId,
      );

      final document = await archive.document(
        parseArchivePath('/recordings/2026-07-21/platform-sync.md'),
      );
      expect(document!.lines.last.text, contains('Maya: We cannot ship.'));
    });
  });

  group('notes in the namespace', () {
    test('a summary is addressable by title and kind', () async {
      // The §4 example is `/notes/platform-sync-summary.md`, so the kind is part
      // of the name — one recording produces a summary and an action list under
      // the same title, and they are different files.
      final recording = await record(title: 'Platform sync');
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
      );

      final entries = await archive.list(parseArchivePath('/notes'));
      expect(entries.single.name, 'platform-sync-summary.md');

      final document = await archive.document(
        parseArchivePath('/notes/platform-sync-summary.md'),
      );
      expect(document!.lines.last.text, 'The audit closes Thursday.');
    });

    test('a summary and an action list from one recording are separate files',
        () async {
      final recording = await record(title: 'Platform sync');
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'Summary body.',
      );
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.actionItems,
        title: 'Platform sync',
        body: 'Devrim confirms with compliance.',
      );

      final entries = await archive.list(parseArchivePath('/notes'));
      expect(
        [for (final e in entries) e.name]..sort(),
        ['platform-sync-actions.md', 'platform-sync-summary.md'],
      );
    });

    test('a note whose recording is soft-deleted leaves the namespace', () async {
      final recording = await record(title: 'Platform sync');
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
      );
      await library.softDelete(recording.id);

      expect(await archive.list(parseArchivePath('/notes')), isEmpty);
      expect(
        await archive.document(
          parseArchivePath('/notes/platform-sync-summary.md'),
        ),
        isNull,
      );
    });

    test('a generated note is marked as such in the listing', () async {
      final recording = await record(title: 'Platform sync');
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
        generatedBy: 'qwen3-4b-instruct-2507-q4-k-m',
      );

      final entries = await archive.list(parseArchivePath('/notes'));
      expect(entries.single.detail, contains('generated'));
    });
  });

  group('wiki entries in the namespace', () {
    Future<int> wiki({
      required String name,
      required String slug,
      WikiKind kind = WikiKind.project,
      String body = '',
      String? summary,
    }) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final row = await db.into(db.wikiEntries).insertReturning(
            WikiEntriesCompanion.insert(
              uuid: 'wiki-${kind.name}-$slug',
              kind: kind,
              canonicalName: name,
              slug: slug,
              body: Value(body),
              summary: Value(summary),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return row.id;
    }

    test('an entry is listed under its section and readable', () async {
      await wiki(
        name: 'Platform migration',
        slug: 'platform-migration',
        summary: 'The Q3 platform work.',
        body: 'Blocked on the audit.',
      );

      final entries = await archive.list(parseArchivePath('/wiki/projects'));
      expect(entries.single.name, 'platform-migration.md');
      expect(entries.single.detail, 'The Q3 platform work.');

      final document = await archive.document(
        parseArchivePath('/wiki/projects/platform-migration.md'),
      );
      expect(document!.lines.last.text, 'Blocked on the audit.');
    });

    test('the same slug under two sections does not collide', () async {
      // wiki_entries.slug is unique per kind, not globally — a person and a
      // project may share a name.
      await wiki(name: 'Atlas', slug: 'atlas');
      await wiki(name: 'Atlas', slug: 'atlas', kind: WikiKind.person);

      expect(
        (await archive.list(parseArchivePath('/wiki/projects'))).single.name,
        'atlas.md',
      );
      expect(
        (await archive.list(parseArchivePath('/wiki/people'))).single.name,
        'atlas.md',
      );
      expect(
        await archive.document(parseArchivePath('/wiki/people/atlas.md')),
        isNotNull,
      );
    });
  });

  group('search across the three corpora', () {
    test('a segment hit is addressed and timecoded', () async {
      await record(
        title: 'Platform sync',
        lines: ['Nothing here.', 'We cannot ship before the audit closes.'],
      );

      final results = await archive.search('audit');
      expect(results.segments, hasLength(1));

      final hit = results.segments.single;
      expect(hit.path, '/recordings/2026-07-21/platform-sync.md');
      expect(hit.label, '00:00:05');
      expect(hit.snippet, contains('«audit»'));
      expect(hit.rank, 1);
      expect((hit.anchor! as SegmentAnchor).startMs, 5000);
    });

    test('ranks are 1-based and per corpus, which is what fusion needs',
        () async {
      // bm25 values are not comparable across three corpora with different
      // average document lengths, so the fusion interleaves on rank position.
      // Each list therefore has to start at 1 independently.
      final recording = await record(
        title: 'Platform sync',
        lines: ['The audit closes.', 'Audit, audit, audit.'],
      );
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
      );

      final results = await archive.search('audit');
      expect([for (final h in results.segments) h.rank], [1, 2]);
      expect([for (final h in results.notes) h.rank], [1]);
    });

    test('a note hit resolves to its own path', () async {
      final recording = await record(title: 'Platform sync');
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'Devrim owns the compliance sign-off.',
      );

      final results = await archive.search('compliance');
      expect(results.notes.single.path, '/notes/platform-sync-summary.md');
      expect(results.notes.single.anchor, RecordingAnchor(recording.id));
    });

    test('a wiki hit resolves to its section path', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.into(db.wikiEntries).insert(
            WikiEntriesCompanion.insert(
              uuid: 'wiki-1',
              kind: WikiKind.project,
              canonicalName: 'Platform migration',
              slug: 'platform-migration',
              body: const Value('Blocked on the Q3 audit.'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final results = await archive.search('audit');
      expect(
        results.wiki.single.path,
        '/wiki/projects/platform-migration.md',
      );
      expect(results.wiki.single.label, 'projects');
    });

    test('a soft-deleted recording contributes nothing to any corpus', () async {
      final recording = await record(
        title: 'Platform sync',
        lines: ['The audit closes Thursday.'],
      );
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
      );
      await library.softDelete(recording.id);

      final results = await archive.search('audit');
      expect(results.segments, isEmpty);
      expect(results.notes, isEmpty);
    });

    test('every returned path resolves back to a document', () async {
      // The invariant the whole citation chain rests on: a path search emits
      // must be one read_file can open.
      final recording = await record(
        title: 'Platform sync',
        lines: ['The audit closes Thursday.'],
      );
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
      );

      final results = await archive.search('audit');
      final paths = [
        for (final hit in [...results.segments, ...results.notes, ...results.wiki])
          hit.path,
      ];
      expect(paths, isNotEmpty);
      for (final path in paths) {
        expect(
          await archive.document(parseArchivePath(path)),
          isNotNull,
          reason: '$path was returned by search but does not resolve',
        );
      }
    });
  });

  group('grep targets', () {
    test('a matching recording is a target exactly once', () async {
      await record(
        title: 'Platform sync',
        lines: ['The audit closes.', 'Audit again.'],
      );

      final targets = await archive.grepTargets('audit*');
      expect(targets, hasLength(1));
      expect(targets.single.path.kind, ArchiveKind.recording);
    });

    test('a note attached to a recording is not a separate target', () async {
      // Its text is already inside the recording document. Returning both would
      // report every summary match twice under two different paths.
      final recording = await record(
        title: 'Platform sync',
        lines: ['Unrelated chatter.'],
      );
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
      );

      final targets = await archive.grepTargets('audit*');
      expect(targets, hasLength(1));
      expect(targets.single.path.kind, ArchiveKind.recording);

      // And the match is genuinely reachable through that one document.
      final document = await targets.single.load();
      expect(
        document!.lines.map((l) => l.text).join('\n'),
        contains('The audit closes Thursday.'),
      );
    });

    test('an archive-level note is its own target', () async {
      // It has no recording to live inside, so it has to be reachable directly.
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.into(db.notes).insert(
            NotesCompanion.insert(
              uuid: 'note-orphan',
              title: 'Standing agenda',
              body: 'Review the audit status weekly.',
              kind: NoteKind.userNote,
              createdAt: now,
              updatedAt: now,
            ),
          );

      final targets = await archive.grepTargets('audit*');
      expect(targets.single.path.kind, ArchiveKind.note);
    });

    test('a null match query makes every document a target', () async {
      // The fallback for a regex with no extractable literal. It has to be
      // exhaustive, or a valid pattern silently returns nothing.
      await record(title: 'Platform sync', lines: ['Room 4021 at 09:30.']);
      await record(title: 'Retro', at: DateTime(2026, 7, 22), lines: ['No numbers.']);

      final targets = await archive.grepTargets(null);
      expect(targets, hasLength(2));
    });

    test('every target path resolves to a document', () async {
      await record(title: 'Platform sync', lines: ['The audit closes.']);

      for (final target in await archive.grepTargets(null)) {
        expect(
          await target.load(),
          isNotNull,
          reason: '${target.path} was a grep target but does not resolve',
        );
      }
    });
  });
}
