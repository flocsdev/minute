/// The baselines the agent loop has to beat.
///
/// Two of them, and the second is the one that matters. Measured retrieval says
/// paraphrase recall is 13% for a naive query, so a baseline that issues one
/// would fail most of that stratum and the loop would win against something
/// nobody would ship. A fair 2026 RAG baseline rewrites the query with one LLM
/// call before retrieving — the standard fix for exactly this lexical-mismatch
/// failure — and it costs one inference rather than up to fifteen.
///
/// **If the rewrite variant matches the loop, ship the rewrite variant.** One
/// call, deterministic control flow, no tool-call discipline to hold, no
/// malformed-JSON risk, far faster on a phone. That is a win, not a
/// disappointment.
///
/// Both variants share the answer prompt, so what is being compared is the
/// retrieval strategy rather than two differently-worded prompts.
library;

import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/features/agent/archive_answerer.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';

import 'corpus.dart';
import 'questions.dart';
import 'retrieval.dart';

enum RagVariant {
  /// question → retrieve → answer. The floor, and what the 4 GB tier does.
  naive,

  /// question → one LLM call writes the query → retrieve → answer. The steelman.
  rewrite,
}

class RagResult {
  const RagResult({
    required this.variant,
    required this.question,
    required this.answer,
    required this.queries,
    required this.retrieval,
    required this.wallClock,
    this.timeToFirstToken,
  });

  final RagVariant variant;
  final EvalQuestion question;
  final String answer;

  /// What was actually searched for. One entry for [RagVariant.naive]; for
  /// [RagVariant.rewrite], the model's query — reported so a bad rewrite is
  /// distinguishable from a bad answer.
  final List<String> queries;

  final QuestionRecall retrieval;
  final Duration wallClock;
  final Duration? timeToFirstToken;
}

class RagBaseline {
  RagBaseline({
    required this.provider,
    required this.archive,
    required this.db,
    required this.seeded,
    this.k = 8,
  });

  final LlmProvider provider;
  final ArchiveRepository archive;
  final AppDatabase db;
  final SeededCorpus seeded;

  /// How many hits are stuffed into the prompt. Eight rather than ten: the
  /// context has to fit alongside the answer instructions inside the same
  /// budget the loop lives within, or the comparison quietly gives RAG more
  /// room than the loop gets.
  final int k;

  Future<RagResult> answer(
    EvalQuestion question, {
    required RagVariant variant,
  }) async {
    final started = DateTime.now();
    final queries = <String>[];

    final query = switch (variant) {
      RagVariant.naive => naiveQuery(question.question),
      RagVariant.rewrite => await _rewriteQuery(question.question),
    };
    queries.add(query);

    final outcome = await measureQuery(
      db: db,
      seeded: seeded,
      question: question,
      query: query,
      k: k,
    );

    final context = await _buildContext(outcome);
    final buffer = StringBuffer();
    Duration? firstToken;

    await for (final event in provider.stream(
      system: ragAnswerPrompt,
      messages: [LlmMessage.text(LlmRole.user, _userTurn(question, context))],
      maxTokens: 400,
    )) {
      switch (event) {
        case LlmTextDelta(:final text):
          firstToken ??= DateTime.now().difference(started);
          buffer.write(text);
        case LlmToolUse():
          // A baseline is offered no tools; if one is emitted anyway it is not
          // an answer, and swallowing it silently would flatter the arm.
          break;
        case LlmStop():
          break;
      }
    }

    return RagResult(
      variant: variant,
      question: question,
      answer: buffer.toString().trim(),
      queries: queries,
      retrieval: QuestionRecall(
        question: question,
        outcomes: [outcome],
        goldCount: question.gold.length,
      ),
      wallClock: DateTime.now().difference(started),
      timeToFirstToken: firstToken,
    );
  }

  Future<String> _rewriteQuery(String question) async {
    final buffer = StringBuffer();
    await for (final event in provider.stream(
      system: ragRewritePrompt,
      messages: [LlmMessage.text(LlmRole.user, question)],
      maxTokens: 40,
    )) {
      if (event case LlmTextDelta(:final text)) buffer.write(text);
    }

    final rewritten = buffer.toString().trim().replaceAll('\n', ' ');
    // A model that returns nothing useful must not silently produce an empty
    // MATCH — falling back to the naive query keeps the arm honest rather than
    // scoring a rewrite failure as a retrieval failure.
    return rewritten.isEmpty ? naiveQuery(question) : rewritten;
  }

  /// Renders retrieved hits as `path:line: text`.
  ///
  /// **The line numbers are not decoration.** Grading requires a citation, and a
  /// model can only cite `path:line` if it saw the numbers. A context of bare
  /// prose would make every RAG answer uncited and lose the comparison by
  /// construction — the same rigging as a deliberately weak query, from the
  /// other direction.
  Future<String> _buildContext(RetrievalOutcome outcome) async {
    final lines = <String>[];
    final documentCache = <String, ArchiveDocument?>{};

    for (final item in outcome.retrieved.take(k)) {
      if (item.kind != GoldKind.segment) continue;

      final located = await _locate(item.id, documentCache);
      if (located == null) continue;
      final (path, document, line) = located;

      // Two lines either side, matching what `grep` gives the loop. Equal
      // context is part of comparing retrieval strategies rather than context
      // budgets.
      for (final windowed in document.window(line.number)) {
        lines.add('$path:${windowed.number}: ${windowed.text}');
      }
      lines.add('--');
    }

    return lines.isEmpty ? '(no matches)' : lines.join('\n');
  }

  Future<(String, ArchiveDocument, DocumentLine)?> _locate(
    int segmentId,
    Map<String, ArchiveDocument?> cache,
  ) async {
    final row = await (db.select(db.transcriptSegments)
          ..where((s) => s.id.equals(segmentId)))
        .getSingleOrNull();
    if (row == null) return null;

    final recording = await (db.select(db.recordings)
          ..where((r) => r.id.equals(row.recordingId)))
        .getSingleOrNull();
    if (recording == null) return null;

    final day = dayDirectory(
      DateTime.fromMillisecondsSinceEpoch(recording.startedAt),
    );
    for (final entry in await archive.list(
      parseArchivePath('/$recordingsDir/$day'),
    )) {
      final path = '/$recordingsDir/$day/${entry.name}';
      final document = cache.putIfAbsent(path, () => null) ??
          await archive.document(parseArchivePath(path));
      if (document == null) continue;
      cache[path] = document;

      for (final line in document.lines) {
        if (line.anchor case SegmentAnchor(segmentId: final anchored)
            when anchored == segmentId) {
          return (path, document, line);
        }
      }
    }
    return null;
  }

  String _userTurn(EvalQuestion question, String context) =>
      'Excerpts from the archive:\n\n$context\n\nQuestion: ${question.question}';
}

/// Shared by both variants, so the comparison isolates retrieval strategy.
///
/// The instructions mirror what the agent's system prompt will say about
/// citation and about admitting a miss — otherwise the arms would differ in
/// what they were *asked* to do, and the measurement would be of prompts.
const String ragAnswerPrompt = '''
You answer questions about a personal archive of recorded conversations.

Answer only from the excerpts provided. Every excerpt is prefixed with its
location as path:line.

Cite the location of every fact you use, written exactly as path:line — for
example recordings/2026-07-21/platform-sync.md:34.

If the excerpts do not contain the answer, say you could not find it and say
what you did see. Never guess a name, a number, or a date that is not in the
excerpts.

Be brief. Two or three sentences.''';

const String ragRewritePrompt = archiveRewritePrompt;
