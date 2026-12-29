/// The index's writes, against real SQLite.
///
/// The rules worth pinning here are the ones that are invisible until they go
/// wrong on a second run: slug allocation under collision, link replacement
/// that does not accumulate duplicates, and a merge that leaves no dangling
/// half-state.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

void main() {
  late AppDatabase db;
  late IndexRepository index;
  late RecordingRepository library;

  setUp(() {
    db = AppDatabase.memory();
    index = IndexRepository(db);
    library = DriftRecordingRepository(db);
  });

  tearDown(() => db.close());

  Future<Recording> newRecording({
    String uuid = 'r1',
    String title = 'Platform sync',
    int startedAt = 1764000000000,
  }) => library.startRecording(
    uuid: uuid,
    title: title,
    startedAt: DateTime.fromMillisecondsSinceEpoch(startedAt),
    asrModelId: 'sensevoice-small-int8-2025-09-09',
    effectiveSampleRate: 16000,
  );

  group('createEntry', () {
    test('registers the canonical name as an alias of itself', () async {
      // What makes resolution one indexed equality instead of a UNION with
      // wiki_entries.canonical_name.
      final id = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      final entries = await index.existingEntries();
      expect(entries.single.normalizedAliases, contains('maya okonkwo'));
      expect(await index.aliasesOf(id), ['Maya Okonkwo']);
    });

    test('disambiguates a slug collision within a kind', () async {
      await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya  Okonkwo',
      );

      final rows = await db.select(db.wikiEntries).get();
      expect(rows.map((r) => r.slug).toSet(), hasLength(2));
    });

    test('lets a person and a project share a slug', () async {
      // The unique index is (kind, slug), and the resolver is kind-scoped for
      // the same reason: a project named after a person is not a collision.
      await index.createEntry(kind: WikiKind.person, canonicalName: 'Atlas');
      await index.createEntry(kind: WikiKind.project, canonicalName: 'Atlas');

      final rows = await db.select(db.wikiEntries).get();
      expect(rows.map((r) => r.slug).toList(), ['atlas', 'atlas']);
    });
  });

  group('addAlias', () {
    test('a name another entry already claims is left alone', () async {
      // normalizedAlias is unique archive-wide. Stealing it would silently
      // re-point every future mention of that name at the wrong entry.
      final first = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      final second = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Devrim Şahin',
      );

      await index.addAlias(second, 'Maya Okonkwo');

      expect(await index.aliasesOf(second), ['Devrim Şahin']);
      expect(await index.aliasesOf(first), ['Maya Okonkwo']);
    });
  });

  group('watchPeopleIn', () {
    test('is the people of that recording by name, once it is read', () async {
      final here = await newRecording();
      final elsewhere = await newRecording(uuid: 'r2');
      Future<void> mention(
        WikiKind kind,
        String name,
        Recording recording,
      ) async => index.replaceLinksFor(
        entryId: await index.createEntry(kind: kind, canonicalName: name),
        recordingId: recording.id,
        links: [
          // Twice, which is still one person.
          for (final at in [0, 1])
            PendingLink(recordingId: recording.id, occurredAt: at),
        ],
      );

      final heard = <List<String>>[];
      final watching = index
          .watchPeopleIn(here.id)
          .listen(
            (people) =>
                heard.add([for (final p in people) p.entry.canonicalName]),
          );
      addTearDown(watching.cancel);
      await pumpEventQueue();
      expect(heard, [isEmpty]);

      await index.transaction(() async {
        await mention(WikiKind.person, 'Tomasz', here);
        await mention(WikiKind.person, 'Dana', here);
        await mention(WikiKind.project, 'Atlas', here);
        await mention(WikiKind.person, 'Ines', elsewhere);
      });
      await pumpEventQueue();
      expect(heard.last, ['Dana', 'Tomasz']);
    });

    test('is each of them once, with every name they answer to', () async {
      final recording = await newRecording();
      final ids = <String, int>{};
      // The second is in a script that is kept without an alias of its own.
      for (final name in ['Dana Whitfield', '戴娜']) {
        final id = ids[name] = await index.createEntry(
          kind: WikiKind.person,
          canonicalName: name,
        );
        await index.replaceLinksFor(
          entryId: id,
          recordingId: recording.id,
          links: [PendingLink(recordingId: recording.id, occurredAt: 0)],
        );
      }

      var people = const <EntryWithAliases>[];
      final watching = index
          .watchPeopleIn(recording.id)
          .listen((now) => people = now);
      addTearDown(watching.cancel);
      await pumpEventQueue();
      expect(
        {for (final p in people) p.entry.canonicalName: p.aliases},
        {
          'Dana Whitfield': ['Dana Whitfield'],
          '戴娜': isEmpty,
        },
      );

      // A name learned while somebody is looking.
      await index.addAlias(ids['Dana Whitfield'] ?? 0, 'Dana');
      await pumpEventQueue();
      expect(people, hasLength(2));
      expect(people.first.aliases, ['Dana Whitfield', 'Dana']);
    });
  });

  group('replaceLinksFor', () {
    test('is idempotent across runs', () async {
      // The trap wiki_links.dart documents: a UNIQUE index over the natural
      // key would let recording-level links (segment_id IS NULL) duplicate on
      // every run, because SQLite treats NULLs as distinct.
      final recording = await newRecording();
      final entryId = await index.createEntry(
        kind: WikiKind.topic,
        canonicalName: 'Audit',
      );

      for (var run = 0; run < 3; run++) {
        await index.replaceLinksFor(
          entryId: entryId,
          recordingId: recording.id,
          links: [
            PendingLink(
              recordingId: recording.id,
              occurredAt: 1764000000000,
              excerpt: 'The audit closes Thursday.',
            ),
          ],
        );
      }

      expect(await db.select(db.wikiLinks).get(), hasLength(1));
    });

    test('does not disturb another recording links', () async {
      final first = await newRecording();
      final second = await newRecording(uuid: 'r2', title: 'Standup');
      final entryId = await index.createEntry(
        kind: WikiKind.topic,
        canonicalName: 'Audit',
      );

      for (final recording in [first, second]) {
        await index.replaceLinksFor(
          entryId: entryId,
          recordingId: recording.id,
          links: [
            PendingLink(
              recordingId: recording.id,
              occurredAt: 1764000000000,
            ),
          ],
        );
      }
      await index.replaceLinksFor(
        entryId: entryId,
        recordingId: first.id,
        links: [PendingLink(recordingId: first.id, occurredAt: 1764000000000)],
      );

      expect(await db.select(db.wikiLinks).get(), hasLength(2));
    });
  });

  group('mergeEntries', () {
    test('moves links and keeps the absorbed name reachable', () async {
      final recording = await newRecording();
      final target = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      final source = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'M.O.',
      );
      await index.replaceLinksFor(
        entryId: source,
        recordingId: recording.id,
        links: [
          PendingLink(recordingId: recording.id, occurredAt: 1764000000000),
        ],
      );

      await index.mergeEntries(fromId: source, intoId: target);

      expect(await db.select(db.wikiEntries).get(), hasLength(1));
      final links = await db.select(db.wikiLinks).get();
      expect(links.single.entryId, target);
      // Every citation already written against "M.O." has to keep resolving.
      expect(await index.aliasesOf(target), contains('M.O.'));
    });

    test('survives an alias both entries already claim', () async {
      final target = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      final source = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya O',
      );
      await index.addAlias(source, 'Maya O.');

      await index.mergeEntries(fromId: source, intoId: target);

      expect(await db.select(db.wikiEntries).get(), hasLength(1));
    });

    test('nulls the survivor watermark so its prose gets rewritten', () async {
      // The merged entry's prose was written without the absorbed evidence, so
      // it is stale by definition.
      final target = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      final source = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'M.O.',
      );
      await index.writeGenerated(
        entryId: target,
        summary: 'Owns the rollout.',
        body: '- Owns the rollout.',
        generatedBy: 'qwen3-1.7b-q4-k-m',
        sourceWatermark: 9,
      );

      await index.mergeEntries(fromId: source, intoId: target);

      final row = await (db.select(
        db.wikiEntries,
      )..where((w) => w.id.equals(target))).getSingle();
      expect(row.sourceWatermark, isNull);
      expect(row.body, '- Owns the rollout.');
    });

    test('inherits a voice binding but never overwrites one', () async {
      final target = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      final source = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'M.O.',
      );
      final speakerId = await library.enrollSpeaker(
        name: 'Maya Okonkwo',
        embedding: Float32List.fromList(const [1, 0, 0, 0]),
        embeddingModelId: 'cam++',
      );
      await index.bindSpeaker(entryId: source, speakerId: speakerId);

      await index.mergeEntries(fromId: source, intoId: target);

      final row = await (db.select(
        db.wikiEntries,
      )..where((w) => w.id.equals(target))).getSingle();
      expect(row.speakerId, speakerId);
    });
  });

  group('suggestions', () {
    Future<int> raise() async {
      final target = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      await index.suggestMerge(
        targetEntryId: target,
        candidateName: 'M.O.',
        score: 0.9,
        reason: 'initials',
      );
      return target;
    }

    test('raising the same question twice leaves one row', () async {
      final target = await raise();
      await index.suggestMerge(
        targetEntryId: target,
        candidateName: 'M.O.',
        score: 0.9,
        reason: 'initials',
      );
      expect(await db.select(db.wikiSuggestions).get(), hasLength(1));
    });

    test('a rejection is durable and silences the pairing', () async {
      // The single most annoying failure this feature can have is re-asking a
      // question the user already answered.
      await raise();
      final suggestion = await db.select(db.wikiSuggestions).getSingle();
      await index.resolveSuggestion(suggestion.id, accepted: false);

      expect(await index.rejectedNamesFor('m o'), contains('maya okonkwo'));

      // The row stays, so insertOrIgnore declines to raise it again.
      final target = suggestion.targetEntryId;
      await index.suggestMerge(
        targetEntryId: target,
        candidateName: 'M.O.',
        score: 0.9,
        reason: 'initials',
      );
      final rows = await db.select(db.wikiSuggestions).get();
      expect(rows, hasLength(1));
      expect(rows.single.status, WikiSuggestionStatus.rejected);
      expect(await index.pendingSuggestions(), isEmpty);
    });

    test('accepting merges the two entries', () async {
      final target = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      final source = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'M.O.',
      );
      await index.suggestMerge(
        targetEntryId: target,
        sourceEntryId: source,
        candidateName: 'M.O.',
        score: 0.9,
        reason: 'initials',
      );

      final suggestion = await db.select(db.wikiSuggestions).getSingle();
      await index.resolveSuggestion(suggestion.id, accepted: true);

      expect(await db.select(db.wikiEntries).get(), hasLength(1));
    });
  });

  group('staleness', () {
    test('counts recordings past the watermark, not segments', () async {
      // "3 new mentions" means three conversations, not three utterances — a
      // name said nine times in one meeting is one new thing to know.
      final first = await newRecording();
      await library.appendSegments(first.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'Maya owns the rollout.',
        ),
        const NewSegment(
          idx: 1,
          start: Duration(seconds: 2),
          end: Duration(seconds: 4),
          text: 'Maya said Thursday.',
        ),
      ]);

      final entryId = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      await index.writeGenerated(
        entryId: entryId,
        summary: 'Owns the rollout.',
        body: '- Owns the rollout.',
        generatedBy: 'qwen3-1.7b-q4-k-m',
        // Written before the recording above existed.
        sourceWatermark: 0,
      );

      final detail = await index.detail(entryId);
      expect(detail!.newMentionCount, 1);
      expect(detail.isStale, isTrue);
    });

    test('an entry written from everything is not stale', () async {
      final recording = await newRecording();
      await library.appendSegments(recording.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'Maya owns the rollout.',
        ),
      ]);
      final entryId = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      await index.writeGenerated(
        entryId: entryId,
        summary: 'Owns the rollout.',
        body: '- Owns the rollout.',
        generatedBy: 'qwen3-1.7b-q4-k-m',
        sourceWatermark: recording.id,
      );

      expect((await index.detail(entryId))!.newMentionCount, 0);
    });

    test('mentions of a name in any script are counted', () async {
      final recording = await newRecording();
      const lines = [
        'Анна Петрова ведёт проект.',
        'Η Ελένη έρχεται αύριο.',
        // The index has one word per unbroken run, so a Chinese name is found
        // where punctuation or a space sets it apart.
        '王伟，预算今天定稿。',
        'Nguyễn Văn An gửi báo cáo.',
      ];
      await library.appendSegments(recording.id, [
        for (final (i, text) in lines.indexed)
          NewSegment(
            idx: i,
            start: Duration(seconds: i),
            end: Duration(seconds: i + 1),
            text: text,
          ),
      ]);

      for (final name in ['Анна Петрова', 'Ελένη', '王伟', 'Nguyễn Văn An']) {
        final entryId = await index.createEntry(
          kind: WikiKind.person,
          canonicalName: name,
        );
        expect(
          (await index.detail(entryId))!.newMentionCount,
          1,
          reason: name,
        );
      }
    });
  });

  group('detail', () {
    test('excludes the canonical name from the aliases line', () async {
      final entryId = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      await index.addAlias(entryId, 'M.O.');

      final detail = await index.detail(entryId);
      expect(detail!.aliases, ['M.O.']);
    });

    test('first-seen comes from the earliest mention, not the row', () async {
      // An entry created today from a March recording was not first seen
      // today, and the screen says "first 3 Mar".
      final march = DateTime(2026, 3, 3).millisecondsSinceEpoch;
      final recording = await newRecording(startedAt: march);
      final entryId = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      await index.replaceLinksFor(
        entryId: entryId,
        recordingId: recording.id,
        links: [PendingLink(recordingId: recording.id, occurredAt: march)],
      );

      final detail = await index.detail(entryId);
      expect(detail!.firstSeenAt, DateTime.fromMillisecondsSinceEpoch(march));
    });

    test('caps mentions and returns the most recent', () async {
      final recording = await newRecording();
      final entryId = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      await index.replaceLinksFor(
        entryId: entryId,
        recordingId: recording.id,
        links: [
          for (var i = 0; i < 60; i++)
            PendingLink(
              recordingId: recording.id,
              occurredAt: 1764000000000 + i,
              excerpt: 'mention $i',
            ),
        ],
      );

      final detail = await index.detail(entryId);
      expect(detail!.mentions, hasLength(50));
      expect(detail.mentions.first.excerpt, 'mention 59');
    });
  });

  group('the hand-edit guard', () {
    test('saveByHand clears both autoGenerated and generatedBy', () async {
      // renderWikiDocument reads generatedBy to decide between "generated on
      // device" and "written by hand"; leaving it set would make the entry
      // claim a machine wrote text a person did.
      final entryId = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      await index.writeGenerated(
        entryId: entryId,
        summary: 'Generated.',
        body: '- Generated.',
        generatedBy: 'qwen3-1.7b-q4-k-m',
        sourceWatermark: 1,
      );

      await index.saveByHand(
        entryId: entryId,
        canonicalName: 'Maya Okonkwo',
        summary: 'Runs platform.',
        body: '- Runs platform.',
      );

      final detail = await index.detail(entryId);
      expect(detail!.entry.autoGenerated, isFalse);
      expect(detail.entry.generatedBy, isNull);
      expect(detail.entry.isGenerated, isFalse);
    });

    /// There is only something to write about what a recording mentions.
    Future<void> mention(List<int> entries) async {
      final recording = await newRecording();
      for (final id in entries) {
        await index.replaceLinksFor(
          entryId: id,
          recordingId: recording.id,
          links: [
            PendingLink(
              recordingId: recording.id,
              occurredAt: 1764000000000,
              excerpt: 'It came up.',
            ),
          ],
        );
      }
    }

    test('entriesNeedingProse skips hand-written entries entirely', () async {
      final auto = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      final byHand = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Devrim',
      );
      await index.saveByHand(
        entryId: byHand,
        canonicalName: 'Devrim',
        summary: 'Mine.',
        body: 'Mine.',
      );

      await mention([auto, byHand]);

      final needing = await index.entriesNeedingProse(10);
      expect(needing.map((e) => e.id), [auto]);
    });

    test('entriesNeedingProse orders people before everything else', () async {
      await mention([
        await index.createEntry(kind: WikiKind.topic, canonicalName: 'Audit'),
        await index.createEntry(kind: WikiKind.person, canonicalName: 'Maya'),
        await index.createEntry(kind: WikiKind.project, canonicalName: 'Atlas'),
      ]);

      final needing = await index.entriesNeedingProse(10);
      expect(needing.first.kind, WikiKind.person);
    });
  });

  group('what a deleted recording takes with it', () {
    Future<void> link(int entryId, int recordingId) => index.replaceLinksFor(
      entryId: entryId,
      recordingId: recordingId,
      links: [
        PendingLink(
          recordingId: recordingId,
          occurredAt: 1764000000000 + recordingId,
          excerpt: 'Maya owns it.',
        ),
      ],
    );

    test('entries nothing else mentions leave every list, and come back with '
        'Undo', () async {
      final one = await newRecording();
      final two = await newRecording(uuid: 'r2');
      final maya = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      final devrim = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Devrim',
      );
      await link(maya, one.id);
      await link(devrim, one.id);
      await link(devrim, two.id);
      await index.suggestMerge(
        targetEntryId: devrim,
        sourceEntryId: maya,
        candidateName: 'Maya',
        score: 0.8,
        reason: 'test',
        evidenceRecordingId: one.id,
        excerpt: '',
      );

      final names = <List<String>>[];
      final subscription = index
          .watchEntries({WikiKind.person})
          .listen((rows) => names.add([for (final r in rows) r.canonicalName]));
      await pumpEventQueue();
      expect(names.last, ['Devrim', 'Maya']);
      expect(await index.watchPendingSuggestionCount().first, 1);

      await library.softDelete(one.id);
      await pumpEventQueue();
      expect(names.last, ['Devrim'], reason: 'the list is told');
      expect(await index.watchPendingSuggestionCount().first, 0);
      expect(await index.pendingSuggestions(), isEmpty);
      expect((await index.detail(maya))?.mentions, isEmpty);
      expect((await index.detail(devrim))?.recordingCount, 1);
      expect(await index.watchHasEntries().first, isTrue);
      expect(
        (await index.entriesNeedingProse(9)).map((e) => e.canonicalName),
        ['Devrim'],
      );

      await library.softDelete(two.id);
      expect(await index.watchHasEntries().first, isFalse);

      await library.restore(one.id);
      await pumpEventQueue();
      expect(names.last, ['Devrim', 'Maya']);
      await subscription.cancel();
    });

    test('an open entry is told', () async {
      final one = await newRecording();
      final maya = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      await link(maya, one.id);
      final counts = <int?>[];
      final subscription = index
          .watchDetail(maya)
          .listen((detail) => counts.add(detail?.mentions.length));
      await pumpEventQueue();
      await library.softDelete(one.id);
      await pumpEventQueue();
      expect(counts.first, 1);
      expect(counts.last, 0);
      await subscription.cancel();
    });
  });

  test('prose is behind a recording read after it was written, however old '
      'the recording is', () async {
    final older = await newRecording();
    final newer = await newRecording(uuid: 'r2');
    final maya = await index.createEntry(
      kind: WikiKind.person,
      canonicalName: 'Maya',
    );
    Future<void> link(int recordingId) => index.replaceLinksFor(
      entryId: maya,
      recordingId: recordingId,
      links: [
        PendingLink(
          recordingId: recordingId,
          occurredAt: 1764000000000,
          excerpt: 'Maya owns it.',
        ),
      ],
    );
    await link(newer.id);
    await index.writeGenerated(
      entryId: maya,
      summary: 'Owns it.',
      body: '',
      generatedBy: 'm',
      sourceWatermark: newer.id,
    );
    expect((await index.detail(maya))?.newMentionCount, 0);
    expect(await index.entriesNeedingProse(newer.id), isEmpty);

    // The clock is in milliseconds.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await link(older.id);
    expect((await index.detail(maya))?.newMentionCount, 1);
    expect(await index.entriesNeedingProse(newer.id), hasLength(1));
  });

  group('unindexedRecordingIds', () {
    test('is the work queue, and markIndexed empties it', () async {
      final recording = await newRecording();
      await library.finishRecording(
        recordingId: recording.id,
        endedAt: DateTime.fromMillisecondsSinceEpoch(1764000060000),
        duration: const Duration(minutes: 1),
      );
      await library.setState(recording.id, RecordingLifecycle.ready);

      expect(await index.unindexedRecordingIds(), [recording.id]);
      await index.markIndexed(recording.id);
      expect(await index.unindexedRecordingIds(), isEmpty);
    });

    test('ignores recordings still being transcribed or cleaned', () async {
      // Indexing mid-pipeline would read the recognizer's raw output and miss
      // the summary entirely — and then mark the recording done, so the good
      // text would never be read at all.
      final recording = await newRecording();
      for (final state in [
        RecordingLifecycle.recording,
        RecordingLifecycle.transcribing,
        RecordingLifecycle.cleaning,
      ]) {
        await library.setState(recording.id, state);
        expect(await index.unindexedRecordingIds(), isEmpty, reason: '$state');
      }

      await library.setState(recording.id, RecordingLifecycle.ready);
      expect(await index.unindexedRecordingIds(), [recording.id]);
    });

    test('ignores deleted recordings', () async {
      final recording = await newRecording();
      await library.setState(recording.id, RecordingLifecycle.ready);
      await library.softDelete(recording.id);
      expect(await index.unindexedRecordingIds(), isEmpty);
    });
  });
}
