import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/agent/agent_loop.dart';
import 'package:minute/features/agent/agent_providers.dart';
import 'package:minute/features/agent/archive_answerer.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/follow_up.dart';
import 'package:minute/features/agent/tools/search_tool.dart';
import 'package:minute/features/search/semantic_search.dart';
import 'package:sqlite3/common.dart' show SqliteException;

import '../../support/agent_eval/corpus.dart';
import '../../support/agent_eval/fake_provider.dart';

/// The local Ask route: recent recordings, one or two searches, one answer.
///
/// What it has to guarantee is mostly about what the model is *not* trusted
/// with — no calling convention to hold, no tool call shown as an answer — and
/// about the recency question keyword search cannot answer.
void main() {
  late AppDatabase db;
  late ArchiveRepository archive;
  late FakeLlmProvider provider;

  setUp(() async {
    db = AppDatabase.memory();
    await seedCorpus(db);
    archive = ArchiveRepository(db);
    provider = FakeLlmProvider();
  });

  tearDown(() => db.close());

  ArchiveAnswerer answerer({
    bool rewriteQuery = true,
    int budget = 6000,
    LlmGate? gate,
    SemanticRetriever? semantic,
  }) => ArchiveAnswerer(
    provider: provider,
    archive: archive,
    contextBudgetChars: budget,
    rewriteQuery: rewriteQuery,
    gate: gate ?? <E>(body) => body(),
    semantic: semantic,
    now: () => DateTime(2026, 7, 29, 10),
  );

  String answerTurn() => provider.calls.last.messages.single.text;

  group('recency', () {
    test(
      'the latest recording heads the context, whatever was asked',
      () async {
        // The question from the field. It shares no words with any meeting, so
        // search alone finds nothing — this block is what answers it.
        provider.script([
          const ScriptedTurn(text: 'latest meeting'),
          const ScriptedTurn(text: 'The last meeting was a standup.'),
        ]);

        await answerer().run('what was the last meeting about').drain<void>();

        final turn = answerTurn();
        final recent = turn.substring(
          turn.indexOf('Most recent recordings'),
          turn.indexOf('Search results'),
        );
        expect(recent, contains('/recordings/2026-07-28/standup'));
        expect(recent, contains('rewrite is approved'));
        expect(turn, startsWith('Today is 2026-07-29.'));
      },
    );

    test('the newest recording comes first', () async {
      final paths = await archive.recentRecordingPaths(3);
      expect(paths, hasLength(3));

      final newest = await archive.document(parseArchivePath(paths.first));
      final text = newest!.lines.map((l) => l.text).join('\n');
      // The 17:30 standup, not the 09:15 one on the same day.
      expect(text, contains('rewrite is approved'));
    });

    test('an empty archive says so instead of inventing context', () async {
      // Replaces the seeded database rather than opening a second one beside
      // it; tearDown closes whichever is current.
      await db.close();
      db = AppDatabase.memory();
      provider.script([
        const ScriptedTurn(text: 'x'),
        const ScriptedTurn(text: 'Nothing recorded yet.'),
      ]);

      await ArchiveAnswerer(
        provider: provider,
        archive: ArchiveRepository(db),
        contextBudgetChars: 4000,
      ).run('what was the last meeting about').drain<void>();

      expect(
        answerTurn(),
        contains('Most recent recordings, newest first:\n(none)'),
      );
      expect(answerTurn(), contains('Search results:\n(no matches)'));
    });
  });

  group('searching', () {
    test(
      "searches both the question's words and the model's rewrite",
      () async {
        provider.script([
          const ScriptedTurn(text: 'rehearsal rollback failed'),
          const ScriptedTurn(text: 'It failed on rollback.'),
        ]);

        final events = await answerer()
            .run('did the practice run go well')
            .toList();

        final searches = [
          for (final event in events)
            if (event case AgentToolCall(name: 'search', :final summary))
              summary,
        ];
        expect(searches, [
          'search "practice run well"',
          'search "rehearsal rollback failed"',
        ]);
        // The rewrite is what found it: the transcript says "rehearsal".
        expect(answerTurn(), contains('rollback'));
        expect(answerTurn(), matches(RegExp(r'/recordings/\S+\.md:\d+: ')));
      },
    );

    test('without the rewrite, the model is called exactly once', () async {
      provider.script([const ScriptedTurn(text: 'An answer.')]);

      await answerer(rewriteQuery: false).run('audit evidence').drain<void>();

      expect(provider.calls, hasLength(1));
      expect(provider.calls.single.system, archiveAnswerPrompt);
      expect(provider.calls.single.tools, isEmpty);
    });

    test('the context stays inside its budget', () async {
      provider.script([
        const ScriptedTurn(text: 'audit rollback vendor rehearsal'),
        const ScriptedTurn(text: 'ok'),
      ]);

      await answerer(budget: 900).run('audit rollback vendor').drain<void>();

      final turn = answerTurn();
      final excerpts = turn
          .split('\n')
          .where((l) => RegExp(r'^/\S+:\d+: ').hasMatch(l))
          .join('\n');
      expect(excerpts.length, lessThanOrEqualTo(900));
      expect(excerpts, isNotEmpty);
    });

    test('a line is shown once even when recent and a hit', () async {
      provider.script([
        const ScriptedTurn(text: 'rewrite approved'),
        const ScriptedTurn(text: 'ok'),
      ]);

      await answerer().run('was the rewrite approved').drain<void>();

      final lines = answerTurn()
          .split('\n')
          .where((l) => l.contains('rewrite is approved'))
          .toList();
      expect(lines, hasLength(1));
    });
  });

  group('the answer', () {
    test('streams as text', () async {
      provider.script([
        const ScriptedTurn(text: 'standup'),
        const ScriptedTurn(text: 'It was a standup.'),
      ]);

      final events = await answerer().run('last meeting').toList();

      final text = [
        for (final event in events)
          if (event case AgentText(:final delta)) delta,
      ].join();
      expect(text, 'It was a standup.');
      expect(events.whereType<AgentError>(), isEmpty);
    });

    test('a tool call the model improvises is never shown', () async {
      // What the field screenshot showed: a call in the model's own dialect,
      // rendered as the answer. No tools are offered here, so a call is not
      // an answer and nothing about it reaches the user.
      provider.script([
        const ScriptedTurn(text: 'meeting'),
        const ScriptedTurn(
          text: 'Let me check.',
          toolCalls: [
            (name: 'search', input: {'query': 'meeting'}),
          ],
        ),
      ]);

      final events = await answerer().run('last meeting').toList();

      // The trail is the answerer's own steps — recent, then two searches —
      // and nothing the model emitted.
      expect(events.whereType<AgentToolCall>(), hasLength(3));
      final shown = [
        for (final event in events)
          if (event case AgentText(:final delta)) delta,
      ].join();
      expect(shown, 'Let me check.');
    });

    test('a cut-off answer keeps its text and says so', () async {
      provider.script([
        const ScriptedTurn(text: 'x'),
        const ScriptedTurn(
          text: 'It was a',
          stopReason: LlmStopReason.maxTokens,
        ),
      ]);

      final events = await answerer().run('last meeting').toList();

      expect(events.whereType<AgentError>(), isEmpty);
      expect(
        events.whereType<AgentStatus>().map((e) => e.message),
        contains('The answer was cut off at its length limit'),
      );
    });

    test(
      "a model that cannot load says why, in the failure's own words",
      () async {
        provider.error = const AppFailure(
          FailureKind.outOfMemory,
          'Not enough free memory to load this model right now.',
        );

        final events = await answerer().run('last meeting').toList();

        expect(
          events.whereType<AgentError>().single.message,
          'Not enough free memory to load this model right now.',
        );
      },
    );

    test('excerpts the model cannot hold are asked again, fewer', () async {
      provider
        ..script([const ScriptedTurn(text: 'It was approved.')])
        ..maxInputChars = 2500;

      final events = await answerer(
        rewriteQuery: false,
      ).run('audit rollback vendor rehearsal').toList();

      expect(provider.calls.length, greaterThan(1));
      expect(answerTurn().length, lessThanOrEqualTo(2500));
      expect(answerTurn(), contains('audit rollback vendor rehearsal'));
      expect(events.whereType<AgentError>(), isEmpty);
      expect(events.whereType<AgentText>(), isNotEmpty);
    });

    test('and when not even a few fit, the failure is shown once', () async {
      provider.maxInputChars = 10;

      final events = await answerer(
        rewriteQuery: false,
      ).run('audit rollback').toList();

      expect(
        events.whereType<AgentError>().single.message,
        'This is too long for the model to read in one go.',
      );
      expect(events.whereType<AgentText>(), isEmpty);
    });

    test('every model call goes through the gate', () async {
      var gated = 0;
      provider.script([
        const ScriptedTurn(text: 'standup'),
        const ScriptedTurn(text: 'ok'),
      ]);

      await answerer(
        gate: <E>(body) {
          gated++;
          return body();
        },
      ).run('last meeting').drain<void>();

      expect(gated, provider.calls.length);
      expect(gated, 2);
    });
  });

  group('interruptions', () {
    test('Stop before the answer means no model call at all', () async {
      final interrupter = AgentInterrupter()..stop();

      final events = await answerer()
          .run('last meeting', interrupter: interrupter)
          .toList();

      expect(provider.calls, isEmpty);
      expect(events.whereType<AgentStatus>().single.message, 'Stopped');
    });

    test(
      'a recording starting stops the answer — recording always wins',
      () async {
        final interrupter = AgentInterrupter();
        provider.script([
          const ScriptedTurn(text: 'standup'),
          const ScriptedTurn(text: 'one two three four five'),
        ]);

        final events = <AgentEvent>[];
        await for (final event in answerer().run(
          'last meeting',
          interrupter: interrupter,
        )) {
          events.add(event);
          if (event is AgentText) interrupter.preempt();
        }

        expect(events.whereType<AgentText>(), hasLength(1));
        expect(
          events.last,
          isA<AgentStatus>().having(
            (e) => e.message,
            'message',
            'Stopped — recording started',
          ),
        );
      },
    );
  });

  group('sanitizeRewrittenQuery', () {
    test('keeps plain search terms', () {
      expect(
        sanitizeRewrittenQuery('rehearsal rollback failed'),
        'rehearsal rollback failed',
      );
    });

    test('drops a label, quotes, punctuation and a second line', () {
      expect(
        sanitizeRewrittenQuery('Query: "rehearsal, rollback"\nThis finds…'),
        'rehearsal rollback',
      );
    });

    test('keeps accented names', () {
      expect(sanitizeRewrittenQuery('Şahin attestation'), 'Şahin attestation');
    });

    test('keeps the marks that are part of a word', () {
      // An accent typed as its own code point, and Hindi vowel signs.
      expect(sanitizeRewrittenQuery('zwo\u0308lften Mai'), 'zwo\u0308lften Mai');
      expect(sanitizeRewrittenQuery('हिन्दी बैठक'), 'हिन्दी बैठक');
    });

    test('nothing usable is null, not an empty search', () {
      expect(sanitizeRewrittenQuery(''), isNull);
      expect(sanitizeRewrittenQuery('  \n …  '), isNull);
    });

    test('a rambling reply is capped', () {
      final long = List.filled(30, 'word').join(' ');
      expect(sanitizeRewrittenQuery(long)!.split(' '), hasLength(12));
    });
  });

  group('keywordQuery', () {
    test('keeps content words only', () {
      expect(keywordQuery('did the practice run go well'), 'practice run well');
    });

    test('keeps German umlauts and ß', () {
      expect(
        keywordQuery('Wer räumt am zwölften die Straße?'),
        'wer räumt zwölften die straße',
      );
    });

    test('keeps Spanish ñ and accents', () {
      expect(
        keywordQuery('¿Quién revisará los folletos mañana?'),
        'quién revisará los folletos mañana',
      );
    });

    test('keeps Hungarian ő and ű', () {
      expect(
        keywordQuery('Mikor lesz a szerződés és a tűzriadó?'),
        'mikor lesz szerződés tűzriadó',
      );
    });

    test('keeps an accent typed as a separate code point', () {
      expect(keywordQuery('zwo\u0308lften'), 'zwo\u0308lften');
    });

    test('keeps scripts other than Latin', () {
      expect(
        keywordQuery('Когда закрывается аудит?'),
        'когда закрывается аудит',
      );
      expect(keywordQuery('हिन्दी बैठक'), 'हिन्दी बैठक');
    });

    test('drops English stop words around foreign names', () {
      expect(
        keywordQuery('What did Şahin say about the Übergabe in Q3 2026?'),
        'şahin say übergabe 2026',
      );
    });

    test('keeps digits', () {
      expect(keywordQuery('room 1407, 23rd'), 'room 1407 23rd');
    });

    test('leaves no FTS5 syntax behind', () {
      expect(
        keywordQuery('"zwölften" AND (Straße* OR title:größe^2) -mañana'),
        'zwölften straße title größe mañana',
      );
    });

    test('is words and spaces for every ASCII character', () {
      final wordsOnly = RegExp(r'^[\p{L}\p{M}\p{N} ]*$', unicode: true);
      for (var code = 0; code < 128; code++) {
        final c = String.fromCharCode(code);
        expect(
          keywordQuery('${c}follow${c}up$c zeppelin'),
          matches(wordsOnly),
          reason: 'U+${code.toRadixString(16)}',
        );
      }
    });

    // Chinese and Japanese are written without spaces and the index does not
    // segment them, so a run is one term that matches only the same run. What
    // must not happen is that it swallows the Latin name or the number beside
    // it, which are findable on their own.
    test('separates a Latin name or number from the script around it', () {
      expect(keywordQuery('Kafka的预算是多少？'), 'kafka 的预算是多少');
      expect(keywordQuery('2026年の会議'), '2026 年の会議');
      expect(keywordQuery('Kafka를 언제'), 'kafka 언제');
    });

    test('keeps two-character words where those are whole words', () {
      expect(keywordQuery('预算'), '预算');
      expect(keywordQuery('예산 회의'), '예산 회의');
      // Two letters of an alphabet are still a function word.
      expect(keywordQuery('он на встрече'), 'встрече');
    });
  });

  group('keyword search in other languages', () {
    Future<List<String>> snippetsFor(String question, String line) async {
      final own = AppDatabase.memory();
      addTearDown(own.close);
      await seedCorpus(
        own,
        extra: [
          CorpusRecording(
            key: 'other-language',
            title: 'Notiz',
            startedAt: DateTime(2026, 5, 6),
            duration: const Duration(minutes: 1),
            lines: [CorpusLine(line)],
          ),
        ],
      );
      final results = await ArchiveRepository(
        own,
      ).search(buildFtsQuery(keywordQuery(question)), limit: 8);
      return [for (final hit in results.segments) hit.snippet];
    }

    const german = 'der Umzug ist auf den zwölften Mai verschoben';

    test('a German question finds its passage by the accented word', () async {
      expect(
        await snippetsFor('Was passiert am zwölften?', german),
        contains(contains('«zwölften»')),
      );
    });

    test('accents may be missing, or typed as separate code points', () async {
      expect(
        await snippetsFor('zwolften', german),
        contains(contains('«zwölften»')),
      );
      expect(
        await snippetsFor('zwo\u0308lften', german),
        contains(contains('«zwölften»')),
      );
      expect(
        await snippetsFor('szerződés', 'a szerzodes elkészült'),
        contains(contains('«szerzodes»')),
      );
    });

    test('Turkish, Cyrillic, Hindi and Korean words match', () async {
      for (final (question, line, match) in [
        ('İstanbul', 'the İstanbul office opens', '«İstanbul»'),
        ('где бюджет?', 'сегодня обсудили бюджет', '«бюджет»'),
        // The index takes the final vowel sign for a word break, so the
        // highlight stops before it. The word is found all the same.
        ('हिन्दी', 'आज हिन्दी में बात हुई', '«हिन्द»'),
        ('예산 언제?', '오늘 예산 이야기를 했다', '«예산»'),
      ]) {
        expect(
          await snippetsFor(question, line),
          contains(contains(match)),
          reason: question,
        );
      }
    });

    test('a Latin name inside a Chinese question is still found', () async {
      expect(
        await snippetsFor('Kafka的预算是多少？', 'we moved Kafka to the new rack'),
        contains(contains('«Kafka»')),
      );
    });

    test('a word that ends or starts like an operator is not cut', () async {
      // "señor" ends in OR and "andén" starts with AND, but only to a check
      // that takes ñ and é for word breaks.
      expect(
        await snippetsFor('¿Qué dijo el señor?', 'llamó el señor Prado'),
        contains(contains('«señor»')),
      );
      expect(
        await snippetsFor('andén?', 'esperamos en el andén'),
        contains(contains('«andén»')),
      );
    });
  });

  group('a rewritten query with punctuation in it', () {
    test('is searched, not lost to an FTS5 error', () async {
      final own = AppDatabase.memory();
      addTearDown(own.close);
      await seedCorpus(
        own,
        extra: [
          CorpusRecording(
            key: 'punctuated',
            title: 'Notes',
            startedAt: DateTime(2026, 5, 6),
            duration: const Duration(minutes: 1),
            lines: const [CorpusLine('schedule the follow-up with the baker')],
          ),
        ],
      );
      for (final (rewrite, match) in [
        ('follow-up OR zeppelin', '«follow-up»'),
        ("it's OR baker", '«baker»'),
      ]) {
        provider.script([
          ScriptedTurn(text: rewrite),
          const ScriptedTurn(text: 'Yes.'),
        ]);
        final events = await ArchiveAnswerer(
          provider: provider,
          archive: ArchiveRepository(own),
          contextBudgetChars: 6000,
        ).run('hm').toList();
        final searches = events.whereType<AgentToolResult>().where(
          (e) => e.id.startsWith('search_'),
        );
        expect(
          searches.map((e) => e.output),
          contains(contains(match)),
          reason: rewrite,
        );
      }
    });
  });

  group('a search the database rejects', () {
    test('is a miss for the reader and a warning without their words', () async {
      final logged = <String>[];
      final events = await runZoned(
        () {
          provider.script([const ScriptedTurn(text: 'Nothing found.')]);
          return ArchiveAnswerer(
            provider: provider,
            archive: _BrokenSearch(db),
            contextBudgetChars: 6000,
            rewriteQuery: false,
          ).run('Did Bartholomew resign?').toList();
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => logged.add(line),
        ),
      );

      expect(
        events.whereType<AgentToolResult>().map((e) => e.output),
        contains('No matches for "bartholomew resign".'),
      );
      expect(events.whereType<AgentError>(), isEmpty);

      final warning = logged.singleWhere((l) => l.startsWith('minute.search'));
      expect(warning, contains('SqliteException(1)'));
      expect(warning, contains('"x" OR "x"'));
      expect(warning.toLowerCase(), isNot(contains('bartholomew')));
      expect(warning.toLowerCase(), isNot(contains('resign')));
    });
  });

  group('archiveContextBudgetChars', () {
    test('a large window does not buy a slow answer', () {
      // Every excerpt character is prefilled before the first word appears.
      expect(archiveContextBudgetChars(8192), 5000);
      expect(archiveContextBudgetChars(32768), 5000);
    });

    test('a small window is respected', () {
      expect(archiveContextBudgetChars(2048), lessThan(5000));
      expect(archiveContextBudgetChars(512), 2000);
    });
  });

  group('follow-ups', () {
    const history = [
      PriorTurn(
        question: 'When does the vendor audit close?',
        answer: 'On the 14th, per the platform sync.',
      ),
    ];

    test('a first question gets the measured prompts, byte for byte', () async {
      provider.script([
        const ScriptedTurn(text: 'vendor audit'),
        const ScriptedTurn(text: 'The 14th.'),
      ]);
      await answerer().run('When does the vendor audit close?').drain<void>();

      expect(provider.calls.first.system, archiveRewritePrompt);
      expect(provider.calls.last.system, archiveAnswerPrompt);
      expect(answerTurn(), isNot(contains('Earlier in this conversation')));
    });

    test('the thread so far rides along, after the excerpts', () async {
      provider.script([
        const ScriptedTurn(text: 'audit owner'),
        const ScriptedTurn(text: 'Ines.'),
      ]);
      await answerer()
          .run('And who owns it?', history: history)
          .drain<void>();

      expect(provider.calls.last.system, archiveFollowUpAnswerPrompt);
      final turn = answerTurn();
      expect(
        turn.indexOf('Earlier in this conversation:'),
        greaterThan(turn.indexOf('Search results:')),
      );
      expect(turn, contains('Q: When does the vendor audit close?'));
      expect(turn, endsWith('Question: And who owns it?'));
    });

    test("the rewrite sees the earlier question, to resolve 'it'", () async {
      provider.script([
        const ScriptedTurn(text: 'vendor audit owner'),
        const ScriptedTurn(text: 'Ines.'),
      ]);
      await answerer()
          .run('And who owns it?', history: history)
          .drain<void>();

      final rewrite = provider.calls.first;
      expect(rewrite.system, archiveFollowUpRewritePrompt);
      expect(
        rewrite.messages.single.text,
        'Earlier question: When does the vendor audit close?\n'
        'Question: And who owns it?',
      );
    });

    test("the earlier answer's sources are read again, and shown as a step",
        () async {
      // The oldest recording, so it cannot already be in the recent block.
      final oldest = (await archive.recentRecordingPaths(50)).last;
      // Cited the way models often write it: without the leading slash.
      final cited = '${oldest.substring(1)}:2';
      provider.script([
        const ScriptedTurn(text: 'x'),
        const ScriptedTurn(text: 'More of the same.'),
      ]);

      final events = await answerer()
          .run(
            'What else was said there?',
            history: [
              PriorTurn(question: 'What was decided?', answer: 'This ($cited).'),
            ],
          )
          .toList();

      expect(
        events.whereType<AgentToolCall>().map((e) => e.summary),
        contains('sources of the earlier answer'),
      );
      expect(answerTurn(), contains('$oldest:2: '));
    });

    test('the thread comes out of the excerpt budget, not on top of it',
        () async {
      provider.script([
        const ScriptedTurn(text: 'x'),
        const ScriptedTurn(text: 'y'),
      ]);
      await answerer(budget: 2500)
          .run(
            'And then?',
            history: [
              PriorTurn(question: 'What happened?', answer: 'z' * 2000),
            ],
          )
          .drain<void>();

      final turn = answerTurn();
      final excerpts = turn.substring(
        turn.indexOf('Most recent recordings'),
        turn.indexOf('Earlier in this conversation:'),
      );
      final earlier = renderPriorTurns([
        PriorTurn(question: 'What happened?', answer: 'z' * 2000),
      ]);
      expect(excerpts.length, lessThanOrEqualTo(2500 - earlier.length + 120));
    });
  });

  group('followUpKeywordQuery', () {
    test('a follow-up that says little borrows the earlier words', () {
      expect(
        followUpKeywordQuery(
          'and who owns it?',
          'When does the vendor audit close?',
        ),
        'owns vendor audit close',
      );
    });

    test('a follow-up that says enough stands on its own', () {
      expect(
        followUpKeywordQuery(
          'what did Bartholomew say about pricing tiers',
          'When does the vendor audit close?',
        ),
        keywordQuery('what did Bartholomew say about pricing tiers'),
      );
    });

    test('a first question is just the keyword query', () {
      expect(
        followUpKeywordQuery('when does the audit close', null),
        keywordQuery('when does the audit close'),
      );
    });
  });

  group('renderPriorTurns', () {
    test('keeps the last two turns and clips long answers', () {
      final rendered = renderPriorTurns([
        const PriorTurn(question: 'one', answer: 'first'),
        const PriorTurn(question: 'two', answer: 'second'),
        PriorTurn(question: 'three', answer: 'w' * 900),
      ]);
      expect(rendered, isNot(contains('Q: one')));
      expect(rendered, contains('Q: two'));
      expect(rendered, contains('…'));
      expect(rendered.length, lessThan(priorAnswerChars + 60));
    });
  });

  group('search by meaning', () {
    // The passage that answers "did the practice run go well" — it never says
    // "practice run", which is the whole case for meaning-based search.
    Future<ArchiveHit> rehearsalPassage() async {
      final seeded = await db.select(db.transcriptSegments).get();
      final rehearsal = (await db.select(db.recordings).get()).firstWhere(
        (r) => r.title == 'Migration rehearsal',
      );
      final lines = seeded.where((s) => s.recordingId == rehearsal.id).toList()
        ..sort((a, b) => a.idx.compareTo(b.idx));
      final hits = await archive.passageHits([
        PassageMatch(
          PassageRef(
            id: 1,
            recordingId: rehearsal.id,
            fromSegmentId: lines[0].id,
            toSegmentId: lines[1].id,
          ),
          0.71,
        ),
      ]);
      return hits.single;
    }

    test('its passage reaches the prompt, whole and once', () async {
      provider.script([const ScriptedTurn(text: 'It failed on the rollback.')]);
      final hit = await rehearsalPassage();

      final events = await answerer(
        rewriteQuery: false,
        semantic: _FixedRetriever(SemanticHits([hit])),
      ).run('Did the practice run go well?').toList();

      final turn = answerTurn();
      expect(turn, contains('the rehearsal ran clean until the rollback step'));
      expect(turn, contains('that failed twice, both times on the schema swap'));
      expect(
        'the rehearsal ran clean until the rollback step'.allMatches(turn),
        hasLength(1),
      );
      expect(
        events.whereType<AgentToolCall>().map((e) => e.summary),
        contains('search by meaning'),
      );
    });

    test('says what it is, in the provenance', () {
      expect(answerer().provenance, endsWith('ONE SEARCH'));
      expect(
        answerer(semantic: const _FixedRetriever(SemanticHits([]))).provenance,
        endsWith('KEYWORDS + MEANING'),
      );
    });

    test('unavailable is a step that says why, not a failed answer', () async {
      provider.script([const ScriptedTurn(text: 'From keywords alone.')]);

      final events = await answerer(
        rewriteQuery: false,
        semantic: const _FixedRetriever(
          SemanticUnavailable('Not enough free memory for the search model'),
        ),
      ).run('What failed during the migration rehearsal?').toList();

      final result = events.whereType<AgentToolResult>().firstWhere(
        (e) => e.id == 'meaning',
      );
      expect(result.isError, isTrue);
      expect(result.output, contains('Not enough free memory'));
      expect(events.whereType<AgentError>(), isEmpty);
      expect(events.whereType<AgentText>().map((e) => e.delta).join(), 'From keywords alone.');
    });

    test('a retriever that throws is a miss, not a failed answer', () async {
      provider.script([const ScriptedTurn(text: 'Still answered.')]);

      final events = await answerer(
        rewriteQuery: false,
        semantic: const _ThrowingRetriever(),
      ).run('What failed during the migration rehearsal?').toList();

      expect(events.whereType<AgentError>(), isEmpty);
      expect(events.whereType<AgentText>().map((e) => e.delta).join(), 'Still answered.');
    });

    test('a terse follow-up searches with the question before it', () {
      expect(
        semanticQuery('and who?', 'Who owns the vendor confirmation?'),
        'Who owns the vendor confirmation? and who?',
      );
      expect(
        semanticQuery('What did Amaranta say about the runbook rewrite?', 'x'),
        'What did Amaranta say about the runbook rewrite?',
      );
    });
  });

  group('fuseQueryHits', () {
    ArchiveHit hit(int segmentId, int rank) => ArchiveHit(
      kind: HitKind.segment,
      path: '/recordings/2026-07-21/x.md',
      snippet: '',
      rank: rank,
      anchor: SegmentAnchor(recordingId: 1, segmentId: segmentId, startMs: 0),
    );

    test('interleaves by rank and drops repeats', () {
      final fused = fuseQueryHits([
        [hit(1, 1), hit(2, 2)],
        [hit(3, 1), hit(1, 2)],
      ], HitFusion.interleave);
      expect([for (final h in fused) (h.anchor! as SegmentAnchor).segmentId], [1, 3, 2]);
    });

    test('reciprocal rank lifts a hit two lists agree on', () {
      final fused = fuseQueryHits([
        [hit(1, 1), hit(2, 2)],
        [hit(3, 1), hit(2, 2)],
      ], HitFusion.reciprocalRank);
      expect((fused.first.anchor! as SegmentAnchor).segmentId, 2);
    });
  });
}

class _FixedRetriever implements SemanticRetriever {
  const _FixedRetriever(this.outcome);

  final SemanticOutcome outcome;

  @override
  Future<SemanticOutcome> search(String question, {required int limit}) async =>
      outcome;
}

class _ThrowingRetriever implements SemanticRetriever {
  const _ThrowingRetriever();

  @override
  Future<SemanticOutcome> search(String question, {required int limit}) =>
      Future.error(StateError('worker died'));
}

/// Fails as SQLite does: the exception repeats the query it was given.
class _BrokenSearch extends ArchiveRepository {
  _BrokenSearch(super.db);

  @override
  Future<({List<ArchiveHit> notes, List<ArchiveHit> segments, List<ArchiveHit> wiki})>
  search(
    String query, {
    int limit = 20,
    ArchiveFilter filter = const ArchiveFilter(),
  }) async => throw SqliteException(
    extendedResultCode: 1,
    message: 'fts5: syntax error near "bartholomew"',
    causingStatement: 'SELECT … MATCH ?',
    parametersToStatement: [query],
  );
}
