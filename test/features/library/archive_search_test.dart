import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/library/archive_search.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

/// Over a real FTS5 index, because what is being asked is what it answers.
void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late ArchiveSearch search;
  var made = 0;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    search = ArchiveSearch(db);
    made = 0;
  });

  tearDown(() => db.close());

  /// Each one newer than the last.
  Future<int> record(
    String title, {
    List<String> said = const [],
    Map<NoteKind, (String, String)> written = const {},
  }) async {
    made++;
    final recording = await repo.startRecording(
      uuid: 'r$made',
      title: title,
      startedAt: DateTime(2026, 7, made),
      asrModelId: 'm',
      effectiveSampleRate: 16000,
    );
    await repo.appendSegments(recording.id, [
      for (final (i, line) in said.indexed)
        NewSegment(
          idx: i,
          start: Duration(seconds: 65 * i),
          end: Duration(seconds: 65 * i + 5),
          text: line,
        ),
    ]);
    for (final MapEntry(key: kind, value: (heading, body))
        in written.entries) {
      await repo.upsertNote(
        recordingId: recording.id,
        kind: kind,
        title: heading,
        body: body,
      );
    }
    return recording.id;
  }

  Future<ArchiveResults> find(String query) async =>
      search.search(query, among: await repo.watchAll().first);

  Future<List<String>> titles(String query) async => [
    for (final found in (await find(query)).recordings) found.recording.title,
  ];

  String shown(FoundExcerpt excerpt) => excerpt.spans
      .map((span) => span.matched ? '*${span.text}*' : span.text)
      .join();

  test('finds what was said, and where', () async {
    await record('Tuesday', said: ['Good morning.', 'The wall comes out.']);
    final found = (await find('wall')).recordings.single;

    final excerpt = found.excerpts.single as SaidExcerpt;
    expect(excerpt.source, '1:05');
    expect(shown(excerpt), 'The *wall* comes out.');
    expect(found.more, 0);
    final segments = await repo.watchSegments(found.recording.id).first;
    expect(excerpt.segmentId, segments.last.id);
  });

  test('finds every kind of note, and says which', () async {
    await record(
      'Tuesday',
      written: {
        NoteKind.summary: ('Summary', 'They agreed on the chimney.'),
      },
    );
    await record(
      'Wednesday',
      written: {
        NoteKind.keyPoints: ('Decided', 'Paint\nThe chimney stays'),
        NoteKind.actionItems: ('To do', 'Sweep the chimney\nPay'),
        NoteKind.userNote: ('My note', 'Ask about the chimney.'),
      },
    );

    final results = await find('chimney');
    final excerpts = {
      for (final found in results.recordings)
        for (final excerpt in found.excerpts) excerpt.source: shown(excerpt),
    };
    expect(excerpts, {
      'summary': 'They agreed on the *chimney*.',
      'decided': 'The *chimney* stays',
      'to do': 'Sweep the *chimney*',
      'note': 'Ask about the *chimney*.',
    });
  });

  group('people and topics', () {
    late IndexRepository index;
    setUp(() => index = IndexRepository(db));

    Future<int> entry(
      String name, {
      required List<int> mentionedIn,
      List<String> aliases = const [],
      WikiKind kind = WikiKind.person,
      String prose = '',
    }) async {
      final id = await index.createEntry(kind: kind, canonicalName: name);
      for (final alias in aliases) {
        await index.addAlias(id, alias);
      }
      if (prose.isNotEmpty) {
        await index.writeGenerated(
          entryId: id,
          summary: prose,
          body: '',
          generatedBy: 'm',
          sourceWatermark: 1,
        );
      }
      for (final recording in mentionedIn) {
        await index.replaceLinksFor(
          entryId: id,
          recordingId: recording,
          links: [
            PendingLink(recordingId: recording, occurredAt: 1, excerpt: ''),
          ],
        );
      }
      return id;
    }

    test('are found by name as it is typed, with how many recordings mention '
        'them', () async {
      final one = await record('Tuesday');
      final two = await record('Wednesday');
      final maya = await entry('Maya Okonkwo', mentionedIn: [one, two]);

      final found = (await find('maya oko')).entries.single;
      expect(
        (found.id, found.kind, found.name, found.recordings, found.alias),
        (maya, WikiKind.person, 'Maya Okonkwo', 2, null),
      );
    });

    test('are found once by another name, and say which', () async {
      final one = await record('Tuesday');
      await entry(
        'Maya Okonkwo',
        mentionedIn: [one],
        aliases: ['M.O.', 'Maya O'],
      );

      expect((await find('m.o.')).entries.single.alias, 'M.O.');
      // By its name as well as by another one.
      expect((await find('maya')).entries.single.alias, isNull);
    });

    test('are the four that come up the most, those named before those only '
        'written about', () async {
      final recordings = [
        for (var i = 0; i < 6; i++) await record('Day $i'),
      ];
      for (var i = 0; i < 5; i++) {
        await entry(
          'Harbour $i',
          mentionedIn: recordings.take(i + 1).toList(),
          kind: WikiKind.topic,
        );
      }
      await entry(
        'Amaranta',
        mentionedIn: recordings,
        prose: 'Runs the harbour archive.',
      );
      expect(
        (await find('harbour')).entries.map((e) => e.name),
        ['Harbour 4', 'Harbour 3', 'Harbour 2', 'Harbour 1'],
      );
      expect((await find('runs')).entries.single.name, 'Amaranta');
    });

    test('are gone with their last recording, and back with it', () async {
      final one = await record('Tuesday');
      await entry('Maya', mentionedIn: [one]);
      await entry('Nobody', mentionedIn: const []);
      expect((await find('nobody')).entries, isEmpty);

      await repo.softDelete(one);
      expect((await find('maya')).entries, isEmpty);
      await repo.restore(one);
      expect((await find('maya')).entries, hasLength(1));
    });
  });

  test('a heading the app wrote is not something to find', () async {
    await record(
      'Tuesday',
      written: {NoteKind.summary: ('Summary', 'They agreed on the wall.')},
    );
    expect(await titles('summary'), isEmpty);
  });

  test('a note about no recording is not in a recording', () async {
    await db.into(db.notes).insert(
      NotesCompanion.insert(
        uuid: 'loose',
        recordingId: const Value(null),
        title: 'Loose',
        body: 'The chimney.',
        kind: NoteKind.userNote,
        createdAt: 1,
        updatedAt: 1,
      ),
    );
    await record('Tuesday');
    expect(await titles('chimney'), isEmpty);
  });

  test('a title is found by any part of it, whatever the case or accents',
      () async {
    await record('Interview with Devrim Şahin');
    for (final query in ['devrim', 'SAHIN', 'şah', 'view dev', 'with inter']) {
      expect(await titles(query), hasLength(1), reason: query);
    }
    expect(await titles('devrim kitchen'), isEmpty);

    final found = (await find('devrim')).recordings.single;
    expect(found.excerpts, isEmpty);
    expect(found.more, 0);
  });

  test('a title comes first, then the better match, then the newer', () async {
    await record('Kitchen wall');
    await record('Rambling', said: [
      'We talked about the garden and the fence and the wall and the gate and '
          'the shed and everything else around the whole house that day.',
    ]);
    await record('Older', said: ['The wall.']);
    await record('Newer', said: ['The wall.']);

    expect(await titles('wall'), [
      'Kitchen wall',
      'Newer',
      'Older',
      'Rambling',
    ]);
  });

  test('three lines each, and how many more there are', () async {
    await record(
      'Tuesday',
      said: [for (var i = 0; i < 6; i++) 'The wall, number $i.'],
      written: {NoteKind.summary: ('Summary', 'The wall.')},
    );
    final found = (await find('wall')).recordings.single;
    expect(found.excerpts, hasLength(3));
    expect(found.more, 4);
  });

  test('thirty recordings, and how many there were', () async {
    for (var i = 0; i < 33; i++) {
      await record('Day $i', said: ['The wall.']);
    }
    final results = await find('wall');
    expect(results.recordings, hasLength(30));
    expect(results.total, 33);
    expect(results.recordings.every((f) => f.excerpts.length == 1), isTrue);
  });

  test('a deleted recording is gone from all of it', () async {
    final id = await record(
      'The wall',
      said: ['The wall.'],
      written: {NoteKind.summary: ('Summary', 'The wall.')},
    );
    expect(await titles('wall'), hasLength(1));
    final before = await repo.watchAll().first;
    await repo.softDelete(id);
    expect(await titles('wall'), isEmpty);

    // Also through a list that has not heard yet: only the title is left of it.
    final late = await search.search('wall', among: before);
    expect(late.recordings.single.excerpts, isEmpty);
  });

  test('only what it was asked to look through', () async {
    await record('One', said: ['The wall.']);
    await record('Two', said: ['The wall.']);
    final all = await repo.watchAll().first;
    final results = await search.search('wall', among: [all.first]);
    expect(results.recordings.single.recording.title, 'Two');
    expect(results.total, 1);
  });

  test('a corrected line is found by what it says now', () async {
    await record('Tuesday', said: ['The load baring wall.']);
    final segment = await db.select(db.transcriptSegments).getSingle();
    await (db.update(db.transcriptSegments)
          ..where((s) => s.id.equals(segment.id)))
        .write(
      const TranscriptSegmentsCompanion(
        cleanedText: Value('The load-bearing wall.'),
      ),
    );
    expect(await titles('baring'), isEmpty);
    expect(await titles('load-bearing'), hasLength(1));
  });

  test('a word stays found while its last letters are typed', () async {
    await record('Tuesday', said: [
      'The meetings about renovations happened before the measurements.',
    ]);
    for (final word in [
      'meetings',
      'renovations',
      'happened',
      'measurements',
    ]) {
      for (var typed = 2; typed <= word.length; typed++) {
        final query = word.substring(0, typed);
        expect(await titles(query), hasLength(1), reason: query);
      }
    }
  });

  test('nothing that can be typed is a syntax error', () async {
    await record('Tuesday', said: ['He said "stop" at 10:30, load-bearing.']);
    for (final query in const [
      '"', '""', '"stop', 'stop"', "it's", '*', 'st*', '*op', '-', '-stop', //
      ':', 'body:stop', '10:30', '(', ')', '(stop', 'stop)', 'AND', 'OR',
      'NOT', 'NOT stop', 'stop AND', 'NEAR(stop, 2)', 'NEAR', '^stop', '+',
      'stop + at', '{body} : stop', r'\', '%', '_', ';', '--', "'; DROP TABLE",
      '\u{0}', '\u{2}stop\u{3}', '戸田', '🙂', '🙂🙂', 'é', '  ', '…', '« stop »',
    ]) {
      await expectLater(find(query), completes, reason: query);
    }
    for (final query in ['"stop"', '10:30', 'load-bearing', '-stop', 'st*']) {
      expect(await titles(query), hasLength(1), reason: query);
    }
  });
}
