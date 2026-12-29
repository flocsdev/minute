import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';
import 'package:minute/features/agent/tools/grep_tool.dart';
import 'package:minute/features/agent/tools/list_dir_tool.dart';
import 'package:minute/features/agent/tools/read_file_tool.dart';
import 'package:minute/features/agent/tools/search_tool.dart';
import 'package:minute/features/agent/tools/tool_registry.dart';
import 'package:minute/features/agent/tools/write_file_tool.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

void main() {
  late AppDatabase db;
  late RecordingRepository library;
  late ArchiveRepository archive;
  late ToolRegistry registry;

  setUp(() {
    db = AppDatabase.memory();
    library = DriftRecordingRepository(db);
    archive = ArchiveRepository(db);
    registry = ToolRegistry([
      SearchTool(archive),
      GrepTool(archive),
      ReadFileTool(archive),
      ListDirTool(archive),
      WriteFileTool(library),
    ]);
  });

  tearDown(() => db.close());

  var counter = 0;

  Future<Recording> record({
    required String title,
    DateTime? at,
    List<String> lines = const [],
    String? summary,
  }) async {
    final recording = await library.startRecording(
      uuid: 'rec-${counter++}',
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
    if (summary != null) {
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: title,
        body: summary,
        generatedBy: 'qwen3-4b-instruct-2507-q4-k-m',
      );
    }
    return recording;
  }

  Future<String> run(String tool, Map<String, Object?> args) async =>
      (await registry.run(tool, args)).output;

  // ==========================================================================
  // The invariant everything else depends on.
  // ==========================================================================

  group('grep and read_file agree on line numbers', () {
    test('every path:line grep reports holds the same text in read_file',
        () async {
      // If this drifts, a citation becomes a confident falsehood — the worst
      // failure available to a product whose claim is an honest record. Nothing
      // else in the suite would notice.
      await record(
        title: 'Platform sync',
        summary: 'The audit closes Thursday. Devrim owns the sign-off.',
        lines: [
          'We cannot ship before the audit closes.',
          'Maya flagged the migration first.',
          'Devrim is confirming with compliance.',
          'The audit deadline is the twenty third.',
        ],
      );
      await record(
        title: 'Q3 audit readiness review',
        at: DateTime(2026, 7, 22, 14),
        lines: ['The audit needs the migration signed off.'],
      );

      final output = await run('grep', {'pattern': 'audit'});
      final reported = RegExp(r'^(\S+\.md):(\d+): (.*)$', multiLine: true)
          .allMatches(output);
      expect(reported, isNotEmpty, reason: 'grep found nothing to check');

      for (final match in reported) {
        final path = '/${match.group(1)!}';
        final line = int.parse(match.group(2)!);
        final text = match.group(3)!;

        final document = await archive.document(parseArchivePath(path));
        expect(document, isNotNull, reason: '$path did not resolve');
        expect(
          document!.line(line)?.text,
          text,
          reason: 'grep said $path:$line was "$text"',
        );
      }
    });

    test('read_file prints the same numbers grep does', () async {
      await record(
        title: 'Platform sync',
        summary: 'The audit closes Thursday.',
        lines: ['Nothing.', 'The audit closes.', 'Nothing again.'],
      );

      final grepped = await run('grep', {'pattern': r'audit\s+closes'});
      final hit = RegExp(r'platform-sync\.md:(\d+): (.*)').allMatches(grepped)
          .firstWhere((m) => m.group(2)!.contains('audit closes'));
      final line = hit.group(1)!;

      final read = await run('read_file', {
        'path': '/recordings/2026-07-21/platform-sync.md',
      });
      expect(read, contains('$line: ${hit.group(2)}'));
    });
  });

  // ==========================================================================
  // §6 output contract
  // ==========================================================================

  group('grep output is the §6 contract', () {
    test('path:line: text, with the path relative to the virtual root',
        () async {
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      final output = await run('grep', {'pattern': 'audit'});

      // Never absolute — §6 is explicit about it.
      expect(output, contains('recordings/2026-07-21/platform-sync.md:'));
      expect(output, isNot(contains('/recordings/2026-07-21')));
      expect(output, matches(RegExp(r'\S+\.md:\d+: ')));
    });

    test('two lines of context either side', () async {
      await record(
        title: 'Platform sync',
        lines: [
          'One.',
          'Two.',
          'Three.',
          'The audit closes.',
          'Five.',
          'Six.',
          'Seven.',
        ],
      );

      final output = await run('grep', {'pattern': 'audit'});
      // The match plus two either side, and no more. This saves the model a
      // follow-up read_file, which is why §6 specifies it.
      expect(output, contains('Two.'));
      expect(output, contains('Three.'));
      expect(output, contains('The audit closes.'));
      expect(output, contains('Five.'));
      expect(output, contains('Six.'));
      expect(output, isNot(contains('One.')));
      expect(output, isNot(contains('Seven.')));
    });

    test('context clamps at the top of the file rather than going negative',
        () async {
      await record(title: 'Audit review', lines: ['Body.']);
      final output = await run('grep', {'pattern': 'Audit review'});

      expect(output, isNot(contains(':-')));
      expect(output, isNot(contains(':0:')));
    });

    test('groups are separated by a line containing exactly --', () async {
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      await record(
        title: 'Retro',
        at: DateTime(2026, 7, 22),
        lines: ['The audit again.'],
      );

      final output = await run('grep', {'pattern': 'audit'});
      expect(output.split('\n'), contains('--'));
    });

    test('max_results caps the group count and says it did', () async {
      await record(
        title: 'Platform sync',
        lines: [for (var i = 0; i < 20; i++) 'Audit mention $i.'],
      );

      final output = await run('grep', {
        'pattern': 'Audit mention',
        'max_results': 3,
      });
      expect(output, contains('showing the first 3'));
      expect(
        output.split('\n').where((l) => l == '--').length,
        2,
        reason: '3 groups means 2 separators',
      );
    });

    test('max_results is clamped to the 200-group hard cap', () async {
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      final outcome = await registry.run('grep', {
        'pattern': 'audit',
        'max_results': 100000,
      });
      expect(outcome.isError, isFalse);
    });
  });

  group('grep falls back rather than lying', () {
    test('a pattern with no extractable literal still finds its match',
        () async {
      // `\d{4}` yields no atom, so the prefilter is skipped and the scan is
      // exhaustive. Without the fallback this returns a confident "no matches"
      // for a pattern that hits.
      await record(title: 'Platform sync', lines: ['Room 40210 at 09:30.']);

      final output = await run('grep', {'pattern': r'\d{5}'});
      expect(output, contains('40210'));
    });

    test('and says the search was exhaustive when it finds nothing', () async {
      await record(title: 'Platform sync', lines: ['No long numbers here.']);
      final outcome = await registry.run('grep', {'pattern': r'\d{5}'});

      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('document'));
    });

    test('a bare four-digit pattern matches every file, via the year', () async {
      // Not a bug — a consequence of the metadata line carrying the date. Worth
      // pinning because it will surprise whoever writes an eval question
      // expecting \d{4} to find a room number, and because a future change to
      // the header format would silently alter what grep matches.
      await record(title: 'Platform sync', lines: ['No numbers here at all.']);

      final output = await run('grep', {'pattern': r'\d{4}'});
      expect(output, contains('2026'));
    });

    test('a narrowed miss says what it narrowed to', () async {
      // So the model can tell "your pattern is wrong" from "the archive does
      // not contain this".
      await record(title: 'Platform sync', lines: ['Nothing relevant.']);
      final outcome = await registry.run('grep', {'pattern': r'\bcompliance\b'});

      expect(outcome.output, contains('compliance'));
      expect(outcome.output, contains('narrowed'));
    });

    test('a summary match is found through the recording document', () async {
      await record(
        title: 'Platform sync',
        summary: 'Devrim owns the compliance sign-off.',
        lines: ['Unrelated chatter.'],
      );

      final output = await run('grep', {'pattern': 'compliance'});
      expect(output, contains('platform-sync.md'));
      // Once, not twice — the note is not a separate target.
      expect(output.split('\n').where((l) => l == '--'), isEmpty);
    });
  });

  group('grep refuses what it should refuse', () {
    test('a nested quantifier is declined with a rewrite suggestion', () async {
      // The deadline is checked between lines and cannot interrupt a single
      // match in progress, so this is refused rather than run.
      final outcome = await registry.run('grep', {'pattern': r'(\w+\s?)+audit'});

      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('exponential'));
      expect(outcome.output, contains(r'\w+\s+audit'));
    });

    test('an unparseable pattern explains JSON escaping', () async {
      // The most common real cause: the model wrote \d and JSON ate the slash.
      final outcome = await registry.run('grep', {'pattern': '[unclosed'});

      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('escaped in JSON'));
    });
  });

  // ==========================================================================
  // search
  // ==========================================================================

  group('search, narrowed', () {
    Future<int> speaker(String? name) => db
        .into(db.speakers)
        .insert(
          SpeakersCompanion.insert(
            uuid: 'spk-${counter++}',
            displayName: Value(name),
            embedding: Uint8List(0),
            embeddingDim: 0,
            embeddingModelId: 'test',
            createdAt: 0,
            lastSeenAt: 0,
          ),
        );

    /// Says who spoke each line of [recording], in order.
    Future<void> spokenBy(Recording recording, List<int?> speakers) async {
      for (final (idx, id) in speakers.indexed) {
        await (db.update(db.transcriptSegments)..where(
              (s) => s.recordingId.equals(recording.id) & s.idx.equals(idx),
            ))
            .write(TranscriptSegmentsCompanion(speakerId: Value(id)));
      }
    }

    Future<void> entry() => db
        .into(db.wikiEntries)
        .insert(
          WikiEntriesCompanion.insert(
            uuid: 'wiki-${counter++}',
            slug: 'audit',
            kind: WikiKind.topic,
            canonicalName: 'Audit',
            createdAt: 0,
            updatedAt: 0,
          ),
        );

    test('after takes in the day it names, from its first moment', () async {
      await record(
        title: 'Late on Monday',
        at: DateTime(2026, 7, 20, 23, 59, 59, 999),
        lines: ['The audit.'],
      );
      await record(
        title: 'Midnight',
        at: DateTime(2026, 7, 21),
        lines: ['The audit.'],
      );
      final output = await run('search', {
        'query': 'audit',
        'after': '2026-07-21',
      });
      expect(output, contains('/midnight.md'));
      expect(output, isNot(contains('late-on-monday')));
      expect(output, startsWith('1 result for "audit" (from 2026-07-21),'));
    });

    test('before leaves out the day it names, from its first moment', () async {
      await record(
        title: 'Late on Monday',
        at: DateTime(2026, 7, 20, 23, 59, 59, 999),
        lines: ['The audit.'],
      );
      await record(
        title: 'Midnight',
        at: DateTime(2026, 7, 21),
        lines: ['The audit.'],
      );
      final output = await run('search', {
        'query': 'audit',
        'before': '2026-07-21',
      });
      expect(output, contains('/late-on-monday.md'));
      expect(output, isNot(contains('midnight')));
      expect(output, startsWith('1 result for "audit" (before 2026-07-21),'));
    });

    test('the dates hold for summaries too', () async {
      for (final day in [20, 21, 22]) {
        await record(
          title: 'Day $day',
          at: DateTime(2026, 7, day, 10),
          summary: 'The audit moved.',
        );
      }
      final output = await run('search', {
        'query': 'audit',
        'after': '2026-07-21',
        'before': '2026-07-22',
      });
      expect(output, startsWith('1 result '));
      expect(output, contains('day-21'));
    });

    test('index entries are left out by any of them', () async {
      final maya = await speaker('Maya Okonkwo');
      final recording = await record(title: 'Sync', lines: ['The audit.']);
      await spokenBy(recording, [maya]);
      await entry();

      expect(await run('search', {'query': 'audit'}), contains('/wiki/'));
      for (final filter in [
        {'after': '2026-01-01'},
        {'before': '2027-01-01'},
        {'speaker': 'Maya Okonkwo'},
      ]) {
        final output = await run('search', {'query': 'audit', ...filter});
        expect(output, startsWith('1 result '), reason: '$filter');
        expect(output, isNot(contains('/wiki/')), reason: '$filter');
      }
    });

    test('speaker keeps what that person said, and no summary', () async {
      final maya = await speaker('Maya Okonkwo');
      final devrim = await speaker('Devrim Şahin');
      final recording = await record(
        title: 'Platform sync',
        summary: 'The audit moved.',
        lines: ['The audit is late.', 'The audit is fine.', 'What audit?'],
      );
      await spokenBy(recording, [maya, devrim, null]);

      final output = await run('search', {
        'query': 'audit',
        'speaker': 'devrim  SAHIN',
      });
      expect(
        output,
        startsWith('1 result for "audit" (spoken by Devrim Şahin),'),
      );
      expect(output, contains('is fine'));
    });

    test('two voices of one name are both that person', () async {
      final first = await speaker('Maya');
      final second = await speaker('Maya');
      final recording = await record(
        title: 'Sync',
        lines: ['The audit one.', 'The audit two.'],
      );
      await spokenBy(recording, [first, second]);
      expect(
        await run('search', {'query': 'audit', 'speaker': 'Maya'}),
        startsWith('2 results '),
      );
    });

    test('all three at once', () async {
      final maya = await speaker('Maya');
      final devrim = await speaker('Devrim');
      for (final day in [20, 21, 22]) {
        final recording = await record(
          title: 'Day $day',
          at: DateTime(2026, 7, day, 10),
          lines: ['The audit, says Maya.', 'The audit, says Devrim.'],
        );
        await spokenBy(recording, [maya, devrim]);
      }
      final output = await run('search', {
        'query': 'audit',
        'after': '2026-07-21',
        'before': '2026-07-22',
        'speaker': 'maya',
      });
      expect(
        output,
        startsWith(
          '1 result for "audit" (from 2026-07-21, before 2026-07-22, spoken '
          'by Maya), most relevant first:',
        ),
      );
      expect(output, contains('day-21'));
      expect(output, contains('says Maya'));
    });

    test('is narrowed before the limit and not after it', () async {
      // Shorter lines rank higher, so the best twelve are all in July.
      await record(
        title: 'July',
        at: DateTime(2026, 7),
        lines: [for (var i = 0; i < 20; i++) 'Audit.'],
      );
      await record(
        title: 'June',
        at: DateTime(2026, 6),
        lines: ['Somewhere in a long line about other things is the audit.'],
      );
      final output = await run('search', {
        'query': 'audit',
        'before': '2026-07-01',
        'limit': 3,
      });
      expect(output, startsWith('1 result '));
      expect(output, contains('june'));
    });

    test('nothing found says what it was narrowed to', () async {
      await record(title: 'Sync', lines: ['The audit.']);
      final outcome = await registry.run('search', {
        'query': 'audit',
        'after': '2027-01-01',
      });
      expect(outcome.isError, isTrue);
      // How the thread tells it from a search that failed.
      expect(outcome.output, startsWith('No matches for "audit"'));
      expect(outcome.output, contains('from 2027-01-01'));
      expect(outcome.output, contains('without the filter'));
    });

    test('a date that is none is refused with the way to write one', () async {
      for (final date in [
        'last week',
        '21/07/2026',
        '2026-7-1',
        '2026-02-30',
        '2026-13-01',
        20260721,
      ]) {
        for (final name in ['after', 'before']) {
          final outcome = await registry.run('search', {
            'query': 'audit',
            name: date,
          });
          expect(outcome.isError, isTrue, reason: '$name $date');
          expect(outcome.output, contains('"$name"'), reason: '$date');
          expect(outcome.output, contains(date is int ? 'string' : 'YYYY-MM-DD'));
        }
      }
    });

    test('a period that ends before it begins is refused', () async {
      for (final before in ['2026-07-20', '2026-07-21']) {
        final outcome = await registry.run('search', {
          'query': 'audit',
          'after': '2026-07-21',
          'before': before,
        });
        expect(outcome.isError, isTrue, reason: before);
        expect(outcome.output, contains('earlier day'));
      }
    });

    test('a name nobody has is refused with the closest ones', () async {
      for (final name in [
        'Maya Okonkwo',
        'Devrim Şahin',
        'Mary',
        'Ines',
        'Bartholomew',
        'Priya',
        'Tomas',
      ]) {
        await speaker(name);
      }
      await speaker(null);
      final outcome = await registry.run('search', {
        'query': 'audit',
        'speaker': 'Maia',
      });
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('Nobody in the archive is called "Maia"'));
      expect(outcome.output, contains('are "Maya Okonkwo", "Mary"'));
      expect(RegExp('"[A-Z]').allMatches(outcome.output), hasLength(6));

      // A first name alone is a miss too, and the full one leads the list.
      final first = await run('search', {'query': 'audit', 'speaker': 'maya'});
      expect(first, contains('are "Maya Okonkwo"'));
    });

    test('with nobody named, it says to search without', () async {
      await speaker(null);
      final outcome = await registry.run('search', {
        'query': 'audit',
        'speaker': 'Maya',
      });
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('Search without "speaker"'));
    });

    test('an empty filter is none', () async {
      await record(title: 'Sync', lines: ['The audit.']);
      final output = await run('search', {
        'query': 'audit',
        'after': '',
        'before': null,
        'speaker': ' ',
      });
      expect(output, startsWith('1 result for "audit", most relevant first:'));
    });
  });

  group('search', () {
    test('returns ranked hits with paths and excerpts', () async {
      await record(
        title: 'Platform sync',
        lines: ['We cannot ship before the audit closes.'],
      );

      final output = await run('search', {'query': 'audit'});
      expect(output, contains('1 result'));
      expect(output, contains('/recordings/2026-07-21/platform-sync.md'));
      expect(output, contains('«audit»'));
    });

    test('a segment hit carries its timecode so it can be cited', () async {
      await record(
        title: 'Platform sync',
        lines: ['Nothing.', 'The audit closes Thursday.'],
      );
      final output = await run('search', {'query': 'audit'});
      expect(output, contains('platform-sync.md:00:00:05'));
    });

    test('covers notes and wiki entries, not just transcripts', () async {
      // The reason search spans three corpora: a summary is often where the
      // answer is already condensed, and making the model spend an iteration to
      // reach it is the most expensive kind of thrift.
      await record(
        title: 'Platform sync',
        summary: 'Devrim owns the compliance sign-off.',
        lines: ['Unrelated.'],
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.into(db.wikiEntries).insert(
            WikiEntriesCompanion.insert(
              uuid: 'wiki-1',
              kind: WikiKind.project,
              canonicalName: 'Platform migration',
              slug: 'platform-migration',
              body: const Value('Waiting on compliance.'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final output = await run('search', {'query': 'compliance'});
      expect(output, contains('/notes/platform-sync-summary.md'));
      expect(output, contains('/wiki/projects/platform-migration.md'));
    });

    test('interleaves the corpora by rank rather than by raw bm25', () async {
      // bm25 is normalized against the corpus it was computed over, and notes
      // are short where transcripts are long. Sorting the union by raw score
      // would systematically favour one kind of hit for a reason unrelated to
      // relevance, so the top hits must include both.
      await record(
        title: 'Platform sync',
        summary: 'The audit closes Thursday.',
        lines: ['The audit closes.', 'Audit, audit, audit.'],
      );

      final output = await run('search', {'query': 'audit', 'limit': 3});
      expect(output, contains('platform-sync.md:'));
      expect(output, contains('/notes/platform-sync-summary.md'));
    });

    test('one hit is one line, so results can be counted without parsing',
        () async {
      await record(
        title: 'Platform sync',
        lines: ['A line\nwith an embedded newline and the audit in it.'],
      );
      final output = await run('search', {'query': 'audit'});
      // Header plus exactly one result line.
      expect(output.split('\n'), hasLength(2));
    });

    test('a miss suggests a next step rather than stopping dead', () async {
      await record(title: 'Platform sync', lines: ['Nothing relevant.']);
      final outcome = await registry.run('search', {'query': 'zeppelin'});

      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('list_dir'));
    });

    test('an unbalanced quote is searched rather than failing to parse',
        () async {
      // FTS5 would report a parse error; the model rarely intended one.
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      final outcome = await registry.run('search', {'query': 'audit "closes'});
      expect(outcome.isError, isFalse);
      expect(outcome.output, contains('platform-sync.md'));
    });

    test('stray FTS5 syntax does not become a parse error', () async {
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      for (final query in ['audit AND', 'audit^', '(audit)', 'audit:']) {
        final outcome = await registry.run('search', {'query': query});
        expect(
          outcome.output,
          contains('platform-sync.md'),
          reason: 'query "$query" should still find the audit line',
        );
      }
    });

    test('a multi-word query does not require every word in one segment',
        () async {
      // FTS5's implicit operator between bare terms is AND, so this query used
      // to return nothing at all — the words are spread across two segments and
      // two recordings. The model would have concluded the archive does not
      // mention audits, having been told by the tool description that "two or
      // three content words work best".
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      await record(
        title: 'Retro',
        at: DateTime(2026, 7, 22),
        lines: ['The migration is blocked.'],
      );

      final output = await run('search', {'query': 'audit migration deadline'});
      expect(output, contains('platform-sync.md'));
      expect(output, contains('retro.md'));
    });

    test('a segment matching more terms outranks one matching fewer', () async {
      // What makes OR safe: recall goes up, and bm25 keeps precision by putting
      // the fuller match first.
      await record(
        title: 'Platform sync',
        lines: [
          'The migration is mentioned alone here.',
          'The audit and the migration are both discussed here.',
        ],
      );

      final output = await run('search', {'query': 'audit migration'});
      final lines = output.split('\n').skip(1).toList();
      expect(
        lines.first,
        contains('00:00:05'),
        reason: 'the segment containing both terms must rank first',
      );
    });

    test('an explicit operator is left alone', () async {
      // A model that wrote AND meant AND; the OR-joining must not overrule it.
      await record(
        title: 'Platform sync',
        lines: ['The audit closes.', 'The migration is blocked.'],
      );

      final outcome = await registry.run('search', {
        'query': 'audit AND migration',
      });
      expect(
        outcome.isError,
        isTrue,
        reason: 'no single segment holds both, and AND was explicit',
      );
    });

    test('letters inside an accented word are not an operator', () {
      expect(buildFtsQuery('señor'), '"señor"');
      expect(buildFtsQuery('andén norte'), '"andén" OR "norte"');
      expect(buildFtsQuery('DIJO SEÑOR'), '"DIJO" OR "SEÑOR"');
      expect(buildFtsQuery('größe AND straße'), '"größe" AND "straße"');
      expect(buildFtsQuery('größe OR'), '"größe"');
    });

    test('a hyphen or an apostrophe joins its parts into a phrase', () {
      expect(buildFtsQuery('follow-up audit'), '"follow up" OR "audit"');
      expect(buildFtsQuery('follow-up OR audit'), '"follow up" OR "audit"');
      expect(buildFtsQuery("it's OR audit"), '"it s" OR "audit"');
    });

    test('operators are kept only where FTS5 accepts them', () {
      expect(buildFtsQuery('audit AND NOT migration'), '"audit" NOT "migration"');
      expect(buildFtsQuery('NOT audit OR'), '"audit"');
      expect(buildFtsQuery('(audit OR rollback) AND q3'),
          '"audit" OR "rollback" AND "q3"');
      expect(buildFtsQuery('"audit closes" thursday'),
          '"audit closes" "thursday"');
      expect(buildFtsQuery('migrat*'), '"migrat"*');
    });

    test('no character in a query can cause an FTS5 error', () async {
      await record(
        title: 'Platform sync',
        lines: ["It's time for the follow-up on the audit."],
      );
      final characters = [
        for (var code = 0; code < 128; code++) String.fromCharCode(code),
        // Punctuation, a symbol and a lone accent from past ASCII.
        '\u00ad', '\u2019', '\u2014', '\u201c', '\u20ac', '\u0301', '😀',
      ];
      for (final c in characters) {
        for (final query in [
          c,
          '$c$c',
          'follow${c}up',
          'follow$c up',
          'follow ${c}up',
          '${c}follow OR audit$c',
          '"follow${c}up" AND audit',
        ]) {
          final match = buildFtsQuery(query);
          await expectLater(
            db.searchSegments(match, 5).get(),
            completes,
            reason: 'U+${c.runes.first.toRadixString(16)} in "$query" '
                'became $match',
          );
        }
      }
    });

    test('a hyphenated or contracted word finds the line that says it',
        () async {
      await record(
        title: 'Platform sync',
        lines: ["It's settled.", 'Send the follow-up.', 'The audit closes.'],
      );
      Future<List<String>> found(String query) async => [
        for (final hit in await db.searchSegments(buildFtsQuery(query), 5).get())
          hit.snip ?? '',
      ];
      expect(
        await found('follow-up OR audit'),
        unorderedEquals(['Send the «follow-up».', 'The «audit» closes.']),
      );
      expect(
        await found("it's OR audit"),
        unorderedEquals(["«It's» settled.", 'The «audit» closes.']),
      );
      // Two words are still two terms, either of which is enough.
      expect(await found('follow up'), ['Send the «follow»-«up».']);
    });

    test('a failure on the database isolate is logged by its code', () async {
      // The app's database runs on its own isolate, and drift wraps what that
      // isolate throws.
      final directory = await Directory.systemTemp.createTemp('minute_search');
      final background = AppDatabase(
        NativeDatabase.createInBackground(File('${directory.path}/a.sqlite')),
      );
      addTearDown(() async {
        await background.close();
        await directory.delete(recursive: true);
      });
      const malformed = "bartholomew's OR audit";
      Object? thrown;
      try {
        await background
            .customSelect(
              'SELECT rowid FROM segment_search WHERE segment_search MATCH ?',
              variables: [const Variable<String>(malformed)],
            )
            .get();
      } on Object catch (error) {
        thrown = error;
      }
      expect('$thrown', contains('bartholomew'), reason: 'what must not leak');

      final logged = <String>[];
      runZoned(
        () => logSearchFailure(malformed, thrown ?? 'nothing was thrown'),
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => logged.add(line),
        ),
      );
      expect(logged, [
        "minute.search: search failed (SqliteException(1)) for x'x OR x",
      ]);
    });

    test('a query with no word in it finds nothing, and is not an error',
        () async {
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      expect(await db.searchSegments(buildFtsQuery(' -?! '), 5).get(), isEmpty);
    });

    test('a quoted phrase still matches exactly', () async {
      await record(
        title: 'Platform sync',
        lines: ['The audit closes Thursday.', 'Closes the audit loop.'],
      );
      final output = await run('search', {'query': '"audit closes"'});
      expect(output, contains('1 result'));
    });
  });

  // ==========================================================================
  // read_file
  // ==========================================================================

  group('read_file', () {
    test('returns numbered lines with a total', () async {
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      final output = await run('read_file', {
        'path': '/recordings/2026-07-21/platform-sync.md',
      });

      expect(output, contains('lines'));
      expect(output, contains('1: # Platform sync'));
      expect(output, matches(RegExp(r'^\d+: ', multiLine: true)));
    });

    test('pages, and says exactly how to read the rest', () async {
      // Without this the model either stops on a partial answer or pages
      // blindly, and both cost iterations.
      await record(
        title: 'Platform sync',
        lines: [for (var i = 0; i < 200; i++) 'Line $i.'],
      );

      final output = await run('read_file', {
        'path': '/recordings/2026-07-21/platform-sync.md',
        'limit': 10,
      });
      expect(output, contains('more lines'));
      expect(output, contains('"offset": 11'));
    });

    test('the offset in the note actually works', () async {
      await record(
        title: 'Platform sync',
        lines: [for (var i = 0; i < 200; i++) 'Line $i.'],
      );

      final first = await run('read_file', {
        'path': '/recordings/2026-07-21/platform-sync.md',
        'limit': 10,
      });
      final offset = int.parse(
        RegExp(r'"offset": (\d+)').firstMatch(first)!.group(1)!,
      );
      final second = await run('read_file', {
        'path': '/recordings/2026-07-21/platform-sync.md',
        'offset': offset,
        'limit': 10,
      });

      expect(second, contains('$offset: '));
      // No overlap and no gap.
      expect(second, isNot(contains('${offset - 1}: ')));
    });

    test('the last page carries no further-reading note', () async {
      await record(title: 'Platform sync', lines: ['The audit closes.']);
      final output = await run('read_file', {
        'path': '/recordings/2026-07-21/platform-sync.md',
      });
      expect(output, isNot(contains('more line')));
    });

    test('a numeric string offset is accepted', () async {
      // Models emit "offset": "11" often enough that rejecting it would spend
      // an iteration teaching something the tool could simply accept.
      await record(
        title: 'Platform sync',
        lines: [for (var i = 0; i < 50; i++) 'Line $i.'],
      );
      final outcome = await registry.run('read_file', {
        'path': '/recordings/2026-07-21/platform-sync.md',
        'offset': '5',
      });
      expect(outcome.isError, isFalse);
      expect(outcome.output, contains('5: '));
    });

    test('a missing file suggests how to find the right one', () async {
      final outcome = await registry.run('read_file', {
        'path': '/recordings/2026-07-21/nothing.md',
      });
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('list_dir'));
    });

    test('a directory is redirected to list_dir', () async {
      final outcome = await registry.run('read_file', {'path': '/recordings'});
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('list_dir'));
    });

    test('an escape attempt is reported as an escape', () async {
      for (final path in ['../secrets', '/recordings/../../etc/passwd']) {
        final outcome = await registry.run('read_file', {'path': path});
        expect(outcome.isError, isTrue, reason: path);
        expect(outcome.output, contains('outside the archive'), reason: path);
      }
    });

    test('the summary is on the first page without paging', () async {
      // read_file's first page should reach the densest answer in the file.
      await record(
        title: 'Platform sync',
        summary: 'The audit closes Thursday.',
        lines: [for (var i = 0; i < 300; i++) 'Line $i.'],
      );
      final output = await run('read_file', {
        'path': '/recordings/2026-07-21/platform-sync.md',
      });
      expect(output, contains('The audit closes Thursday.'));
    });
  });

  // ==========================================================================
  // list_dir
  // ==========================================================================

  group('list_dir', () {
    test('defaults to the root, because that is the first call a model makes',
        () async {
      final output = await run('list_dir', const {});
      expect(output, contains('recordings/'));
      expect(output, contains('notes/'));
      expect(output, contains('wiki/'));
    });

    test('an empty directory says so rather than returning nothing', () async {
      // An empty result reads to a model as a failure worth retrying.
      final outcome = await registry.run('list_dir', {'path': '/wiki/people'});
      expect(outcome.isError, isFalse);
      expect(outcome.output, contains('is empty'));
    });

    test('lists a day with descriptors', () async {
      await record(title: 'Platform sync', lines: ['x']);
      final output = await run('list_dir', {'path': '/recordings/2026-07-21'});
      expect(output, contains('platform-sync.md'));
      expect(output, contains('Platform sync'));
    });

    test('every name it prints can be read back', () async {
      // The round-trip that keeps list_dir useful: what it prints, read_file
      // must open.
      await record(title: 'Platform sync', lines: ['x']);
      await record(title: 'Platform sync', at: DateTime(2026, 7, 21, 15), lines: ['y']);

      final listing = await run('list_dir', {'path': '/recordings/2026-07-21'});
      final names = RegExp(r'^(\S+\.md)', multiLine: true)
          .allMatches(listing)
          .map((m) => m.group(1)!);
      expect(names, hasLength(2));

      for (final name in names) {
        final outcome = await registry.run('read_file', {
          'path': '/recordings/2026-07-21/$name',
        });
        expect(outcome.isError, isFalse, reason: '$name should be readable');
      }
    });

    test('a file is redirected to read_file', () async {
      await record(title: 'Platform sync', lines: ['x']);
      final outcome = await registry.run('list_dir', {
        'path': '/recordings/2026-07-21/platform-sync.md',
      });
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('read_file'));
    });

    test('an unknown directory names the real ones', () async {
      final outcome = await registry.run('list_dir', {'path': '/secrets'});
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('/recordings'));
    });
  });

  // ==========================================================================
  // write_file
  // ==========================================================================

  group('write_file', () {
    test('saves a note that becomes readable and searchable', () async {
      final outcome = await registry.run('write_file', {
        'name': 'audit-plan.md',
        'title': 'Audit plan',
        'body': 'Confirm the compliance window with Devrim.',
      });
      expect(outcome.isError, isFalse);

      final search = await run('search', {'query': 'compliance'});
      expect(search, contains('/notes/'));
    });

    test('writing the same name twice overwrites rather than duplicating',
        () async {
      for (final body in ['First version.', 'Second version.']) {
        await registry.run('write_file', {
          'name': 'audit-plan.md',
          'title': 'Audit plan',
          'body': body,
        });
      }

      final listing = await run('list_dir', {'path': '/notes'});
      expect(
        RegExp(r'\.md').allMatches(listing),
        hasLength(1),
        reason: 'a file write is an overwrite, not an append',
      );
      expect(await run('search', {'query': 'Second'}), contains('/notes/'));
    });

    test('rejects the four §8 cases', () async {
      const rejected = {
        '../x.md': 'no directories',
        'x.txt': '.md',
        '.hidden.md': "'.' or '_'",
        '_manifest.json': '.md',
      };

      for (final entry in rejected.entries) {
        final outcome = await registry.run('write_file', {
          'name': entry.key,
          'title': 'T',
          'body': 'B',
        });
        expect(outcome.isError, isTrue, reason: entry.key);
        expect(outcome.output, contains(entry.value), reason: entry.key);
      }
    });
  });

  // ==========================================================================
  // The registry
  // ==========================================================================

  group('the registry never throws into the loop', () {
    test('an invented tool name lists the real ones', () async {
      // A 1.7B invents tool names, and an unrecoverable failure costs an
      // iteration outright.
      final outcome = await registry.run('find_file', {'q': 'audit'});
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('No tool named "find_file"'));
      expect(outcome.output, contains('search'));
    });

    test('a missing required argument names it and shows an example', () async {
      final outcome = await registry.run('search', const {});
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('"query"'));
      expect(outcome.output, contains('For example'));
    });

    test('a wrong argument type says what was passed', () async {
      final outcome = await registry.run('search', {'query': 123});
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('string'));
      expect(outcome.output, contains('a number'));
    });

    test('an empty query is refused rather than matching everything', () async {
      await record(title: 'Platform sync', lines: ['x']);
      for (final value in ['', '   ']) {
        final outcome = await registry.run('search', {'query': value});
        expect(outcome.isError, isTrue);
        expect(outcome.output, contains('non-empty'));
      }
    });

    test('a non-numeric limit is explained', () async {
      final outcome = await registry.run('search', {
        'query': 'audit',
        'limit': 'lots',
      });
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('whole number'));
    });

    test('specs are exposed once, for both the prompt and the dispatch',
        () async {
      // One list means the model is never offered a tool the registry cannot
      // run — a divergence that would be diagnosed as the model misbehaving.
      expect(
        registry.names..sort(),
        ['grep', 'list_dir', 'read_file', 'search', 'write_file'],
      );
      expect(registry.specs, hasLength(5));
      for (final spec in registry.specs) {
        expect(spec.description, isNotEmpty);
        expect(spec.parameters['type'], 'object');
      }
    });

    test('restrictedTo builds the reduced tier', () async {
      final reduced = registry.restrictedTo({'search', 'read_file'});
      expect(reduced.names..sort(), ['read_file', 'search']);
      expect(reduced.contains('grep'), isFalse);

      final outcome = await reduced.run('grep', {'pattern': 'audit'});
      expect(outcome.isError, isTrue);
      expect(outcome.output, contains('No tool named'));
    });

    test('restrictedTo refuses an unknown name loudly', () {
      // Called at wiring time with literals, never with model output. Silently
      // dropping one would ship a tier with fewer tools and no signal.
      expect(
        () => registry.restrictedTo({'search', 'nonexistent'}),
        throwsArgumentError,
      );
    });
  });
}
