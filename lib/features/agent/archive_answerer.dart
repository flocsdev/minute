/// Ask, as one search and one answer.
///
/// `docs/eng/07-testing.md` §4.4 pre-registered this: if the agent loop cannot
/// beat single-shot retrieval on a phone, the local tier becomes single-shot
/// retrieval and the loop stays on the online routes. In the field the loop
/// failed before reaching a measurement: small models wrote tool calls in their
/// own dialects, and the Ask screen showed `<function name="search">…` as the
/// reply.
///
/// So the local route takes no tool calls at all. The control flow is fixed:
///
/// 1. the most recent recordings, whatever the question — recency is the one
///    thing full-text search cannot find, and "what was the last meeting about"
///    is the first question people ask;
/// 2. a keyword query from the question, and optionally a second one the model
///    writes in the words people would have *said* (measured paraphrase recall
///    for the keyword query alone is 13%);
/// 3. when the search model is on the phone, a search by meaning — passages
///    whose vectors are nearest the question's, which finds what keywords
///    cannot: the same thing said in other words
///    (`docs/eng/11-semantic-search-plan.md`);
/// 4. one answer, cited, from those excerpts.
///
/// Two model calls at most, both short, both with a fixed token budget — and no
/// failure mode that depends on the model holding a calling convention.
///
/// Plain Dart over injected collaborators. The LLM is reached only through
/// [gate], which is how the scheduler's one-job-at-a-time rule reaches code that
/// must not import it.
library;

import 'dart:async';

import '../../core/llm/llm_provider.dart';
import '../../core/llm/local/local_llm_runtime.dart' show LlmInputTooLong;
import '../../core/result.dart';
import '../search/semantic_search.dart';
import 'agent_loop.dart';
import 'agent_system_prompt.dart' show todayLine;
import 'archive_document.dart';
import 'archive_paths.dart';
import 'archive_repository.dart';
import 'follow_up.dart';
import 'tools/search_tool.dart';

/// Runs one LLM stream with exclusive use of the model.
///
/// `InferenceScheduler.streamWithLlm` in the app. A generic function type so a
/// single gate serves the rewrite and the answer, which stream different
/// things.
typedef LlmGate = Stream<E> Function<E>(Stream<E> Function() body);

Stream<E> _ungated<E>(Stream<E> Function() body) => body();

class ArchiveAnswerer implements ArchiveAsker {
  ArchiveAnswerer({
    required this.provider,
    required this.archive,
    required this.contextBudgetChars,
    this.gate = _ungated,
    this.semantic,
    this.fusion = HitFusion.interleave,
    this.rewriteQuery = true,
    this.recentCount = 3,
    this.hitLimit = 8,
    this.answerTokens = 400,
    this.now = DateTime.now,
  });

  final LlmProvider provider;
  final ArchiveRepository archive;
  final LlmGate gate;

  /// Search by meaning, or null when the search model is not on this phone —
  /// in which case Ask is exactly what it was before it existed.
  final SemanticRetriever? semantic;

  /// How the per-query hit lists become one ranking.
  final HitFusion fusion;

  /// How much excerpt text the answer prompt may carry.
  ///
  /// Derived by the caller from the loaded context window, because only the
  /// caller knows it.
  final int contextBudgetChars;

  /// Whether the model writes a second, spoken-language query.
  ///
  /// One short generation (≤[_rewriteTokens] tokens). It is what lifts
  /// paraphrase questions off the 13% the keyword query alone recalls, and the
  /// eval harness's `RagVariant.rewrite` exists to measure exactly that trade.
  final bool rewriteQuery;

  /// How many recent recordings head the context.
  final int recentCount;

  /// Hits kept per query, after fusing transcripts, notes and index entries.
  final int hitLimit;

  final int answerTokens;
  final DateTime Function() now;

  static const int _rewriteTokens = 32;

  /// Below this many characters of excerpts, fewer will not help.
  static const int _smallestBudget = 1000;

  /// How many of the earlier answer's citations a follow-up re-reads.
  static const int _citedLimit = 3;

  @override
  String get provenance => semantic == null
      ? 'ANSWER · WRITTEN ON THIS DEVICE · ONE SEARCH'
      : 'ANSWER · WRITTEN ON THIS DEVICE · KEYWORDS + MEANING';

  @override
  bool get isOnDevice => true;

  @override
  Stream<AgentEvent> run(
    String question, {
    List<PriorTurn> history = const [],
    AgentInterrupter? interrupter,
  }) async* {
    final interrupt = interrupter ?? AgentInterrupter();
    final started = now();
    final documents = ArchiveDocumentCache(archive);
    final previous = history.lastOrNull;

    // ── 1. Recency ──────────────────────────────────────────────────────────
    const recentId = 'recent';
    yield const AgentToolCall(
      id: recentId,
      name: 'list_dir',
      summary: 'most recent recordings',
    );
    final recentPaths = await archive.recentRecordingPaths(recentCount);
    yield AgentToolResult(
      id: recentId,
      output: recentPaths.isEmpty
          ? 'The archive has no recordings yet.'
          : recentPaths.join('\n'),
      isError: false,
    );

    if (_stopIfInterrupted(interrupt) case final event?) {
      yield event;
      return;
    }

    // ── 2. Queries ──────────────────────────────────────────────────────────
    final queries = <String>[];
    final keywords = followUpKeywordQuery(question, previous?.question);
    if (keywords.isNotEmpty) queries.add(keywords);

    if (rewriteQuery) {
      final String? rewritten;
      try {
        rewritten = await _rewrite(question, previous: previous);
      } on Object catch (error) {
        yield _failure(error);
        return;
      }
      if (rewritten != null && !queries.contains(rewritten)) {
        queries.add(rewritten);
      }
      if (_stopIfInterrupted(interrupt) case final event?) {
        yield event;
        return;
      }
    }

    // ── 3. Search ───────────────────────────────────────────────────────────
    final perQuery = <List<ArchiveHit>>[];
    for (final (index, query) in queries.indexed) {
      final id = 'search_$index';
      yield AgentToolCall(id: id, name: 'search', summary: 'search "$query"');

      List<ArchiveHit> hits;
      final match = buildFtsQuery(query);
      try {
        final results = await archive.search(match, limit: hitLimit);
        hits = fuseArchiveHits([
          results.segments,
          results.notes,
          results.wiki,
        ], hitLimit);
      } on Object catch (error) {
        // A search that fails is a miss, not a failed answer — the other query
        // and the recent recordings can still carry it.
        logSearchFailure(match, error);
        hits = const [];
      }
      perQuery.add(hits);

      yield AgentToolResult(
        id: id,
        output: hits.isEmpty
            ? 'No matches for "$query".'
            : [for (final hit in hits) '${hit.path} — ${_oneLine(hit.snippet)}']
                  .join('\n'),
        isError: hits.isEmpty,
      );
    }

    // ── 3b. Search by meaning ───────────────────────────────────────────────
    if (semantic case final semantic?) {
      const meaningId = 'meaning';
      yield const AgentToolCall(
        id: meaningId,
        name: 'search',
        summary: 'search by meaning',
      );
      SemanticOutcome outcome;
      try {
        outcome = await semantic.search(
          semanticQuery(question, previous?.question),
          limit: hitLimit,
        );
      } on Object catch (error) {
        // Like a keyword search that fails: a miss, not a failed
        // answer. Keywords and recency still carry the question.
        outcome = SemanticUnavailable('$error');
      }
      switch (outcome) {
        case SemanticHits(:final hits):
          perQuery.add(hits);
          yield AgentToolResult(
            id: meaningId,
            output: hits.isEmpty
                ? 'Nothing close in meaning.'
                : [
                    for (final hit in hits)
                      '${hit.path} — ${_oneLine(hit.snippet)}',
                  ].join('\n'),
            isError: hits.isEmpty,
          );
        case SemanticUnavailable(:final reason):
          yield AgentToolResult(
            id: meaningId,
            output: 'Search by meaning is unavailable right now: $reason',
            isError: true,
          );
      }
      if (_stopIfInterrupted(interrupt) case final event?) {
        yield event;
        return;
      }
    }

    // ── 4. The earlier answer's sources ─────────────────────────────────────
    // A follow-up is usually about the place the last answer came from, and
    // those lines may share no words with the follow-up at all ("what else did
    // she say?"). Shown as a step like any other, because it is one.
    final cited = previous == null
        ? const <String>[]
        : citationsIn(previous.answer).toSet().take(_citedLimit).toList();
    if (cited.isNotEmpty) {
      const citedId = 'cited';
      yield const AgentToolCall(
        id: citedId,
        name: 'read_file',
        summary: 'sources of the earlier answer',
      );
      yield AgentToolResult(
        id: citedId,
        output: cited.join('\n'),
        isError: false,
      );
    }

    // ── 5. Context, and 6. the answer ───────────────────────────────────────
    final earlier = renderPriorTurns(history);
    final hits = fuseQueryHits(perQuery, fusion);
    // The thread comes out of the excerpt budget, not on top of it: the budget
    // is a latency cap, and a follow-up is not allowed to be slower to start
    // than the question before it.
    var budget = contextBudgetChars - earlier.length;
    while (true) {
      final context = await buildArchiveContext(
        recentPaths: recentPaths,
        cited: cited,
        hits: hits,
        documents: documents,
        budget: budget,
      );

      if (_stopIfInterrupted(interrupt) case final event?) {
        yield event;
        return;
      }

      final turn = earlier.isEmpty
          ? '${todayLine(started)}\n\n$context\n\nQuestion: $question'
          : '${todayLine(started)}\n\n$context\n\n'
                'Earlier in this conversation:\n$earlier\n\n'
                'Question: $question';
      try {
        await for (final event in gate(
          () => provider.stream(
            // A first question gets the prompt the eval harness measured,
            // byte for byte. Only a follow-up pays for the extra paragraph.
            system: earlier.isEmpty
                ? archiveAnswerPrompt
                : archiveFollowUpAnswerPrompt,
            messages: [LlmMessage.text(LlmRole.user, turn)],
            maxTokens: answerTokens,
          ),
        )) {
          // Checked per token, not per step: there is only one step. Returning
          // cancels the stream, which releases the model for whatever is next.
          if (_stopIfInterrupted(interrupt) case final stop?) {
            yield stop;
            return;
          }
          switch (event) {
            case LlmTextDelta(:final text):
              yield AgentText(text);
            case LlmStop(reason: LlmStopReason.maxTokens):
              yield const AgentStatus(
                'The answer was cut off at its length limit',
              );
            case LlmToolUse() || LlmStop():
              // No tools are offered, so a call here is the model improvising.
              // It is not an answer, and it is not shown as one.
              break;
          }
        }
      } on LlmInputTooLong catch (failure) {
        // The budget is in characters, and a script that spends a token on
        // each of them overruns the window. It is refused before a word is
        // written, so the same question goes again over fewer excerpts.
        if (budget > _smallestBudget) {
          budget ~/= 2;
          continue;
        }
        yield _failure(failure);
      } on Object catch (error) {
        yield _failure(error);
      }
      return;
    }
  }

  /// The model's spoken-language query, or null when it gave nothing usable.
  ///
  /// A follow-up's rewrite sees the question before it, because that is the
  /// only place "her" and "that" can be resolved — the keyword query cannot.
  Future<String?> _rewrite(String question, {PriorTurn? previous}) async {
    final buffer = StringBuffer();
    final message = previous == null
        ? question
        : 'Earlier question: ${previous.question}\nQuestion: $question';
    await for (final event in gate(
      () => provider.stream(
        system: previous == null
            ? archiveRewritePrompt
            : archiveFollowUpRewritePrompt,
        messages: [LlmMessage.text(LlmRole.user, message)],
        maxTokens: _rewriteTokens,
      ),
    )) {
      if (event case LlmTextDelta(:final text)) buffer.write(text);
    }
    return sanitizeRewrittenQuery(buffer.toString());
  }

  static AgentEvent? _stopIfInterrupted(AgentInterrupter interrupt) =>
      switch (interrupt.reason) {
        null => null,
        AgentInterrupt.stopped => const AgentStatus('Stopped'),
        // Recording always wins. Unlike the loop there is no paid-for search
        // history to synthesize from — the answer *is* the one generation — so
        // a preempted answer stops rather than contending with the recognizer.
        AgentInterrupt.preempted => const AgentStatus(
          'Stopped — recording started',
        ),
      };

  static AgentEvent _failure(Object error) => AgentError(
    error is AppFailure ? error.message : 'The model failed: $error',
  );

  static String _oneLine(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// How the per-query hit lists become one ranking.
enum HitFusion {
  /// Round-robin by rank, dropping repeats: each list's best hit before any
  /// list's second. What shipped before search by meaning existed.
  interleave,

  /// Reciprocal rank fusion, `Σ 1/(60 + rank)` over the lists a hit appears
  /// in. Ranks like [interleave] except that a hit two lists agree on rises.
  reciprocalRank,
}

/// One ranking from several queries' hit lists.
///
/// Repeats are the same segment, the same passage or the same file; the first
/// time it is seen is the one kept.
List<ArchiveHit> fuseQueryHits(List<List<ArchiveHit>> lists, HitFusion mode) {
  String keyOf(ArchiveHit hit) => switch (hit.anchor) {
    SegmentAnchor(:final segmentId) => 'segment:$segmentId',
    PassageAnchor(:final fromSegmentId, :final toSegmentId) =>
      'passage:$fromSegmentId-$toSegmentId',
    _ => 'path:${hit.path}',
  };

  switch (mode) {
    case HitFusion.interleave:
      final out = <ArchiveHit>[];
      final seen = <String>{};
      final longest = lists.fold<int>(0, (m, l) => l.length > m ? l.length : m);
      for (var rank = 0; rank < longest; rank++) {
        for (final list in lists) {
          if (rank >= list.length) continue;
          final hit = list[rank];
          if (seen.add(keyOf(hit))) out.add(hit);
        }
      }
      return out;
    case HitFusion.reciprocalRank:
      const k = 60;
      final scores = <String, double>{};
      final first = <String, ArchiveHit>{};
      final order = <String, (int, int)>{};
      for (final (listIndex, list) in lists.indexed) {
        for (final (rank, hit) in list.indexed) {
          final key = keyOf(hit);
          scores[key] = (scores[key] ?? 0) + 1 / (k + rank + 1);
          first.putIfAbsent(key, () => hit);
          order.putIfAbsent(key, () => (rank, listIndex));
        }
      }
      final keys = scores.keys.toList()
        ..sort((a, b) {
          final byScore = scores[b]!.compareTo(scores[a]!);
          if (byScore != 0) return byScore;
          // Ties in the order interleaving would have produced.
          final (ra, la) = order[a]!;
          final (rb, lb) = order[b]!;
          return ra != rb ? ra.compareTo(rb) : la.compareTo(lb);
        });
      return [for (final key in keys) first[key]!];
  }
}

/// What search by meaning is asked for a question.
///
/// A follow-up that says too little on its own carries the earlier question,
/// as the keyword query does: "and what did she think?" is close in meaning to
/// almost anything.
String semanticQuery(String question, String? previousQuestion) {
  if (previousQuestion == null) return question;
  final own = keywordQuery(question);
  final words = own.isEmpty ? 0 : own.split(' ').length;
  return words >= _followUpWordFloor ? question : '$previousQuestion $question';
}

/// Rendered documents for one run. A recording that is both recent and a hit
/// is rendered once.
class ArchiveDocumentCache {
  ArchiveDocumentCache(this._archive);

  final ArchiveRepository _archive;
  final Map<String, Future<ArchiveDocument?>> _byPath = {};

  Future<ArchiveDocument?> load(String path) =>
      _byPath.putIfAbsent(path, () async {
        try {
          return await _archive.document(parseArchivePath(path));
        } on Object {
          // A path that will not parse is a hit we cannot show, not a failure.
          return null;
        }
      });
}

/// A transcript line can be a minute of speech. One very long line must not
/// spend the budget a dozen other excerpts could have used.
const int _maxLineChars = 400;

/// The excerpts an answer is written from, as `path:line: text`.
///
/// The line numbers are what make a citation possible: a model can only cite
/// a location it was shown. They come from the same renderer `read_file` and
/// the citation taps use, so the numbers agree by construction.
///
/// Public so the retrieval eval measures the context that ships: whether a
/// gold line is *in the prompt*, not merely whether it was retrieved
/// (`docs/eng/11-semantic-search-plan.md` §0.5).
Future<String> buildArchiveContext({
  required List<String> recentPaths,
  required List<String> cited,
  required List<ArchiveHit> hits,
  required ArchiveDocumentCache documents,
  required int budget,
}) async {
  final seen = <String>{};
  final recent = StringBuffer();
  final found = StringBuffer();

  // Recency gets at most a third of the budget. It answers one kind of
  // question; search answers every other kind.
  final recentBudget = budget ~/ 3;
  final perRecording = recentPaths.isEmpty
      ? 0
      : recentBudget ~/ recentPaths.length;

  for (final path in recentPaths) {
    final document = await documents.load(path);
    if (document == null) continue;
    final block = _take(
      document.lines,
      path: path,
      budget: perRecording,
      seen: seen,
    );
    if (block.isNotEmpty) recent.writeln('$block\n--');
  }

  var remaining = budget - recent.length;

  // The earlier answer's sources lead the search results: they are the one
  // set of lines already known to be about this thread.
  for (final reference in cited) {
    if (remaining <= 0) break;
    final (path, line) = _splitReference(reference);
    if (line == null) continue;
    final document = await documents.load(path);
    if (document == null) continue;
    final block = _take(
      document.window(line, radius: 1),
      path: path,
      budget: remaining,
      seen: seen,
    );
    if (block.isEmpty) continue;
    found.writeln('$block\n--');
    remaining -= block.length;
  }

  for (final hit in hits) {
    if (remaining <= 0) break;
    final document = await documents.load(hit.path);
    if (document == null) continue;

    final lines = switch (hit.anchor) {
      SegmentAnchor(:final segmentId) => _around(document, segmentId),
      PassageAnchor(:final fromSegmentId, :final toSegmentId) => _passage(
        document,
        fromSegmentId,
        toSegmentId,
      ),
      // A note or an index entry is short and its head is its point.
      _ => document.lines.take(4).toList(),
    };
    final block = _take(lines, path: hit.path, budget: remaining, seen: seen);
    if (block.isEmpty) continue;
    found.writeln('$block\n--');
    remaining -= block.length;
  }

  return [
    'Most recent recordings, newest first:',
    recent.isEmpty ? '(none)' : recent.toString().trimRight(),
    '',
    'Search results:',
    found.isEmpty ? '(no matches)' : found.toString().trimRight(),
  ].join('\n');
}

/// `recordings/a.md:34` → (`/recordings/a.md`, 34). Models drop the leading
/// slash about half the time; the excerpts always carry it, and a line must
/// have one spelling to be recognized as already shown.
(String, int?) _splitReference(String reference) {
  final colon = reference.lastIndexOf(':');
  final path = reference.substring(0, colon);
  return (
    path.startsWith('/') ? path : '/$path',
    int.tryParse(reference.substring(colon + 1)),
  );
}

/// The utterance a hit points at, with one line either side.
///
/// Matched on the segment rather than on the snippet's text, because the
/// segment is what the hit actually is; a snippet is a window into it.
List<DocumentLine> _around(ArchiveDocument document, int segmentId) {
  for (final line in document.lines) {
    if (line.anchor case SegmentAnchor(
      segmentId: final id,
    ) when id == segmentId) {
      return document.window(line.number, radius: 1);
    }
  }
  return const [];
}

/// A passage's utterances, first to last in document order.
List<DocumentLine> _passage(ArchiveDocument document, int from, int to) {
  int? start;
  int? end;
  for (final line in document.lines) {
    if (line.anchor case SegmentAnchor(:final segmentId)) {
      if (segmentId == from) start = line.number;
      if (segmentId == to) end = line.number;
    }
  }
  if (start == null) return const [];
  return document.lines.sublist(
    start - 1,
    (end ?? start).clamp(start, document.lines.length),
  );
}

/// Renders [lines] until [budget] runs out, skipping any already shown.
///
/// A line can be both recent and a search hit; showing it twice spends budget
/// and tells the model nothing new.
String _take(
  List<DocumentLine> lines, {
  required String path,
  required int budget,
  required Set<String> seen,
}) {
  final out = StringBuffer();
  for (final line in lines) {
    if (line.text.trim().isEmpty) continue;
    final key = '$path:${line.number}';
    if (!seen.add(key)) continue;

    final text = line.text.length > _maxLineChars
        ? '${line.text.substring(0, _maxLineChars)}…'
        : line.text;
    final rendered = '$key: $text';
    if (out.length + rendered.length + 1 > budget) break;
    if (out.isNotEmpty) out.writeln();
    out.write(rendered);
  }
  return out.toString();
}

/// The question's content words, as a keyword query.
///
/// The eval harness's `naiveQuery` delegates here, so retrieval recall is
/// measured on the query this route actually sends.
String keywordQuery(String question) {
  const stopWords = {
    'what',
    'when',
    'who',
    'which',
    'whom',
    'whose',
    'how',
    'why',
    'is',
    'are',
    'was',
    'were',
    'did',
    'does',
    'do',
    'has',
    'have',
    'had',
    'been',
    'being',
    'will',
    'would',
    'can',
    'could',
    'should',
    'must',
    'the',
    'a',
    'an',
    'and',
    'or',
    'but',
    'for',
    'to',
    'of',
    'in',
    'on',
    'at',
    'by',
    'from',
    'with',
    'into',
    'about',
    'that',
    'this',
    'these',
    'there',
    'here',
    'they',
    'them',
    'their',
    'it',
    'its',
    'any',
    'as',
    'anything',
    'everyone',
    'else',
    'more',
    'most',
    'some',
    'such',
    'be',
    'not',
    'only',
    'same',
    'very',
    'rest',
    'thing',
    'still',
    'go',
    'get',
  };

  final words = _word
      .allMatches(question.toLowerCase())
      .map((match) => match[0] ?? '')
      .where(
        (w) =>
            w.length >= (_wholeWordScript.hasMatch(w) ? 2 : 3) &&
            !stopWords.contains(w),
      );

  return words.join(' ');
}

/// One word of a question: letters and digits of any script, with the marks
/// that belong to them.
///
/// Accents stay on. The index folds them (`remove_diacritics 2` in
/// `search.drift`) and FTS5 folds a query the same way, so folding here could
/// only disagree with it.
///
/// Latin letters and digits end where another script begins. Chinese and
/// Japanese have no spaces, and "Kafka的预算" as one term would no longer find
/// "Kafka". A run of such a script is still one term: it matches the same run
/// in a transcript and nothing shorter, because the index does not segment it
/// either.
final RegExp _word = RegExp(
  r'(?:[\p{Script=Latin}\p{N}]\p{M}*)+|(?:(?!\p{Script=Latin})\p{L}\p{M}*)+',
  unicode: true,
);

/// Scripts where two characters are an ordinary noun (预算, 예산). In an
/// alphabet that length is almost always a function word.
final RegExp _wholeWordScript = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
  unicode: true,
);

/// A follow-up's keyword query.
///
/// "And what did she say about the budget?" has one content word, and it is
/// not the one that finds the conversation. When a follow-up says too little
/// on its own the earlier question's words are carried over, after the
/// follow-up's own — FTS ranks every term, so the new word still leads.
String followUpKeywordQuery(String question, String? previousQuestion) {
  final own = keywordQuery(question);
  if (previousQuestion == null) return own;
  final words = own.isEmpty ? <String>[] : own.split(' ');
  if (words.length >= _followUpWordFloor) return own;
  for (final word in keywordQuery(previousQuestion).split(' ')) {
    if (word.isNotEmpty && !words.contains(word)) words.add(word);
  }
  return words.join(' ');
}

const int _followUpWordFloor = 3;

/// What a small model's query rewrite reduces to, or null.
///
/// Small models preface ("Query: …"), quote, explain on a second line, and
/// occasionally return nothing. Each of those has to become either a clean
/// line of search terms or nothing at all — a junk query costs a search and
/// pollutes the excerpts with whatever it happened to match.
String? sanitizeRewrittenQuery(String raw) {
  final firstLine = raw
      .split('\n')
      .map((l) => l.trim())
      .firstWhere((l) => l.isNotEmpty, orElse: () => '');

  final cleaned = firstLine
      .replaceFirst(
        RegExp(
          r'^(search\s+)?(query|terms|keywords)\s*:\s*',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(RegExp(r'''[^\p{L}\p{M}\p{N}\s'-]''', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  if (cleaned.isEmpty) return null;
  final words = cleaned.split(' ');
  return words.take(12).join(' ');
}

/// The answer prompt.
///
/// Matches the agent's citation and abstention rules, so switching route does
/// not switch what the answer is held to.
const String archiveAnswerPrompt = '''
You answer questions about a personal archive of recorded conversations, using
only the excerpts in the message.

The excerpts come in two groups:
- "Most recent recordings" — the latest recordings, newest first, included
  whatever the question was. Use them for questions about the last, latest or
  most recent conversation, or about today or yesterday.
- "Search results" — passages that matched words from the question.

Every excerpt line starts with its location as path:line. Cite the location of
every fact you use, written exactly as path:line — for example
recordings/2026-07-21/platform-sync.md:34.

If the excerpts do not contain the answer, say you could not find it and say
what you did see. Never guess a name, a number, or a date that is not in the
excerpts.

Be brief. Two or three sentences unless the question needs more.''';

/// The answer prompt for a follow-up: the first one, plus what the thread is.
const String archiveFollowUpAnswerPrompt =
    '''$archiveAnswerPrompt

This question follows earlier ones, which are shown after the excerpts with the
answers they got. Use them only to work out what the question refers to. They
are not excerpts: never cite them, and never repeat a fact from them that the
excerpts do not also show.''';

/// The query-rewrite prompt for a follow-up.
const String archiveFollowUpRewritePrompt = '''$archiveRewritePrompt

The message may include the earlier question this one follows. Use it to work
out who or what the question means, and search for that.''';

/// The query-rewrite prompt — `RagVariant.rewrite`'s, so the harness measures
/// the rewrite that ships.
const String archiveRewritePrompt = '''
You turn a question into a keyword search query for a full-text index of
conversation transcripts.

Reply with the search terms only — no explanation, no punctuation, no quotes.

The transcripts use the words people actually spoke, which are often not the
words in the question. Include likely spoken alternatives. For example, for
"did the practice run go well" a good query is: rehearsal practice run failed
result''';
