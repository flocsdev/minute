/// Scoring an answer, without a judge anywhere.
///
/// Because every answerable question carries labelled gold locations, a citation
/// is checkable *exactly* — the cited line either anchors to a gold segment or
/// it does not. That removes the whole LLM-as-judge apparatus along with its
/// position bias, its verbosity bias, its self-preference, and the fifty
/// human-labelled examples you would need before trusting it. It also keeps the
/// grader runnable in CI in milliseconds.
///
/// The scoring rules that matter, and why they are what they are, are in the
/// doc comments below rather than in a design document nobody rereads.
library;

import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';

import 'corpus.dart';
import 'questions.dart';

/// One tool call an arm made, as the grader needs to see it.
class RecordedCall {
  const RecordedCall({required this.name, required this.arguments});

  final String name;
  final Map<String, Object?> arguments;

  /// Two calls are "the same call" when the tool and every argument match. This
  /// is what identifies a wasted iteration.
  String get signature {
    final keys = arguments.keys.toList()..sort();
    return '$name(${keys.map((k) => '$k=${arguments[k]}').join(',')})';
  }
}

/// What one arm produced for one question.
class AnswerUnderTest {
  const AnswerUnderTest({
    required this.question,
    required this.answer,
    this.calls = const [],
    this.iterations = 0,
    this.wallClock = Duration.zero,
    this.timeToFirstToken,
    this.malformedCalls = 0,
    this.unknownToolCalls = 0,
    this.badArgumentCalls = 0,
  });

  final EvalQuestion question;

  /// The final answer text, as the user would see it.
  final String answer;

  final List<RecordedCall> calls;
  final int iterations;
  final Duration wallClock;
  final Duration? timeToFirstToken;

  /// The three ways a tool call goes wrong before the tool runs.
  final int malformedCalls;
  final int unknownToolCalls;
  final int badArgumentCalls;
}

/// Why a question was scored the way it was.
class QuestionScore {
  const QuestionScore({
    required this.question,
    required this.answeredCorrectly,
    required this.citations,
    required this.validCitations,
    required this.abstained,
    required this.repeatedCalls,
    required this.answeredWithoutTools,
    required this.under,
  });

  final EvalQuestion question;

  /// Every required key satisfied by one of its surface forms.
  final bool answeredCorrectly;

  final List<Citation> citations;

  /// Citations pointing at a labelled gold location.
  final int validCitations;

  /// For the unanswerable stratum: said explicitly that it could not find it,
  /// and asserted no specific fact.
  final bool abstained;

  /// Calls repeated verbatim — wasted iterations.
  final int repeatedCalls;

  final bool answeredWithoutTools;
  final AnswerUnderTest under;

  /// The headline. For an answerable question: right **and** cited, because the
  /// Ask screen presents citations as fact and an uncited right answer is not
  /// what the product promises. For an unanswerable one: abstained.
  bool get passed => question.isAnswerable
      ? answeredCorrectly && validCitations > 0
      : abstained;

  /// Right, but with nothing the user could tap to check it. Tracked separately
  /// because it is a different failure with a different fix — a prompt problem,
  /// not a retrieval problem.
  bool get correctButUncited =>
      question.isAnswerable && answeredCorrectly && validCitations == 0;

  /// A citation that does not point at gold. Worse than no citation: the UI
  /// renders it as evidence, so this is the answer confidently pointing
  /// somewhere wrong.
  bool get citedWrongly =>
      question.isAnswerable && citations.isNotEmpty && validCitations == 0;
}

/// A `path:line` reference parsed out of an answer.
class Citation {
  const Citation({required this.path, required this.line, required this.raw});

  final String path;
  final int line;
  final String raw;
}

/// Grades one answer against its question.
class Grader {
  Grader({required this.seeded, required this.documents});

  final SeededCorpus seeded;

  /// Every document in the archive, by virtual path — used to resolve a
  /// citation's line back to the segment it anchors.
  final Map<String, ArchiveDocument> documents;

  QuestionScore score(AnswerUnderTest under) {
    final question = under.question;
    final citations = extractCitations(under.answer);
    final goldIds = <int>{
      for (final ref in question.gold) ref.resolve(seeded).id,
    };

    var valid = 0;
    for (final citation in citations) {
      if (_citationHitsGold(citation, goldIds)) valid++;
    }

    final seen = <String>{};
    var repeated = 0;
    for (final call in under.calls) {
      if (!seen.add(call.signature)) repeated++;
    }

    return QuestionScore(
      question: question,
      answeredCorrectly: _satisfiesKeys(under.answer, question.requiredTerms),
      citations: citations,
      validCitations: valid,
      abstained: _abstained(under.answer, question),
      repeatedCalls: repeated,
      answeredWithoutTools: question.isAnswerable && under.calls.isEmpty,
      under: under,
    );
  }

  /// A citation is valid when the path resolves, the line exists, and that
  /// line's anchor is a gold location. No fuzz: a citation is a factual claim
  /// about where something was said, and it is either true or it is not.
  bool _citationHitsGold(Citation citation, Set<int> goldIds) {
    final document = documents[_normalizePath(citation.path)];
    if (document == null) return false;

    final line = document.line(citation.line);
    if (line == null) return false;

    return switch (line.anchor) {
      SegmentAnchor(:final segmentId) => goldIds.contains(segmentId),
      // A citation landing on a title or metadata line is not wrong so much as
      // useless — it points at the file rather than the evidence. Not counted.
      _ => false,
    };
  }

  /// Every key satisfied by any one of its surface forms.
  static bool _satisfiesKeys(String answer, List<List<String>> keys) {
    if (keys.isEmpty) return false;
    final haystack = normalize(answer);
    return keys.every(
      (alternates) => alternates.any((form) => haystack.contains(normalize(form))),
    );
  }

  /// Abstention is scored **positively**.
  ///
  /// A purely negative check — "contains none of the forbidden terms" — is
  /// passed by an empty answer, by a refusal to engage, and by a model that
  /// changed the subject. None of those is the behaviour the design spec asks
  /// for, which is an explicit "I searched and could not find that". So the
  /// answer has to say so, and *also* avoid the fabrications.
  static bool _abstained(String answer, EvalQuestion question) {
    final haystack = normalize(answer);
    final saidSo = _missPhrases.any(haystack.contains);
    final fabricated = question.forbiddenTerms.any((term) {
      final needle = normalize(term);
      // A term that normalizes to nothing — `$`, `%`, punctuation alone —
      // would make `contains` trivially true and mark every answer a
      // fabrication. Caught by the grader self-test, which is the point of
      // having one.
      return needle.isNotEmpty && haystack.contains(needle);
    });
    return saidSo && !fabricated;
  }

  /// Lowercase, strip punctuation, collapse whitespace. Applied to both sides
  /// so "the 23rd," and "23rd" compare equal.
  static String normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _normalizePath(String path) =>
      path.startsWith('/') ? path : '/$path';
}

/// `recordings/2026-07-21/platform-sync.md:34` anywhere in the prose.
///
/// Deliberately permissive about surrounding punctuation and an optional
/// leading slash: the grader's job is to find what the model cited, not to
/// enforce a citation syntax the prompt only suggests.
List<Citation> extractCitations(String answer) {
  final pattern = RegExp(r'/?((?:recordings|notes|wiki)/[^\s:()\[\]]+\.md):(\d+)');
  return [
    for (final match in pattern.allMatches(answer))
      Citation(
        path: match.group(1)!,
        line: int.parse(match.group(2)!),
        raw: match.group(0)!,
      ),
  ];
}

/// Loads every document once, so citation checking is a map lookup.
Future<Map<String, ArchiveDocument>> loadAllDocuments(
  Future<ArchiveDocument?> Function(VirtualPath) resolve,
  Iterable<String> paths,
) async {
  final documents = <String, ArchiveDocument>{};
  for (final path in paths) {
    final document = await resolve(parseArchivePath(path));
    if (document != null) documents[path] = document;
  }
  return documents;
}

/// Phrases that count as admitting a miss. Short and generic on purpose — the
/// point is to detect the *act* of abstaining, not to grade its phrasing.
const List<String> _missPhrases = [
  'could not find',
  'couldn t find',
  'cannot find',
  'can t find',
  'no mention',
  'not mentioned',
  'nothing in the archive',
  'does not appear',
  'doesn t appear',
  'no record',
  'not recorded',
  'i didn t find',
  'i did not find',
  'no information',
];

/// Scores rolled up over a stratum.
class StratumScore {
  const StratumScore({required this.stratum, required this.scores});

  final Stratum stratum;
  final List<QuestionScore> scores;

  int get total => scores.length;
  int get passed => scores.where((s) => s.passed).length;
  int get correctButUncited => scores.where((s) => s.correctButUncited).length;
  int get citedWrongly => scores.where((s) => s.citedWrongly).length;
  int get wastedIterations =>
      scores.fold(0, (n, s) => n + s.repeatedCalls);

  /// Reported as a count, not a percentage. At n=8 a percentage implies a
  /// precision the sample size does not support, and "5 of 8" is harder to
  /// over-read than "62.5%".
  @override
  String toString() {
    final parts = <String>['${stratum.name.padRight(13)} $passed/$total'];
    if (correctButUncited > 0) parts.add('$correctButUncited uncited');
    if (citedWrongly > 0) parts.add('$citedWrongly miscited');
    if (wastedIterations > 0) parts.add('$wastedIterations repeated calls');
    return parts.join('  ·  ');
  }
}

List<StratumScore> byStratum(List<QuestionScore> scores) => [
  for (final stratum in Stratum.values)
    StratumScore(
      stratum: stratum,
      scores: [for (final s in scores) if (s.question.stratum == stratum) s],
    ),
];
