/// Forty questions over the seeded corpus, stratified by retrieval difficulty.
///
/// The strata exist because **the aggregate hides the decision.** If the agent
/// loop beats single-shot RAG anywhere, it is on paraphrase and multi-hop, where
/// reformulating a query is worth something. An aggregate across all forty could
/// read "loop ≈ RAG" while the loop wins decisively on exactly the class of
/// question the product promises to answer.
///
/// **Written from the corpus, not from the tools.** Questions written after
/// watching the tools work become questions the tools happen to answer. The
/// paraphrase questions in particular are worded without reusing the corpus's
/// own vocabulary for the fact being asked about — `corpus_test.dart` asserts
/// that the distinguishing terms really are absent, because the moment they are
/// not, the stratum stops measuring reformulation and quietly becomes a second
/// lexical stratum.
library;

import 'package:minute/features/library/recording.dart' show NoteKind;

import 'corpus.dart';

export 'package:minute/features/library/recording.dart' show NoteKind;

/// How hard the question is to *retrieve* for, which is the axis that decides
/// whether a loop is worth its iterations.
enum Stratum {
  /// The words a user would type appear verbatim. BM25's best case, and the
  /// floor every arm must clear.
  lexical,

  /// The answer is present, worded differently. Where lexical-only retrieval is
  /// weakest and reformulation should pay.
  paraphrase,

  /// Needs facts from two recordings. Where planning should pay.
  multiHop,

  /// Needs counting or listing across the archive rather than one passage.
  aggregation,

  /// Not in the archive at all. Without these the harness measures only the
  /// happy path and ships a hallucinator.
  unanswerable,
}

/// Where an answer lives. Resolved against a [SeededCorpus] at run time so a
/// label never hard-codes a row id.
sealed class GoldRef {
  const GoldRef();

  /// `(kind, rowId)` — matched against what retrieval actually returned.
  ({GoldKind kind, int id}) resolve(SeededCorpus seeded);
}

enum GoldKind { segment, note, wiki }

final class GoldSegment extends GoldRef {
  const GoldSegment(this.recordingKey, this.lineIndex);

  final String recordingKey;
  final int lineIndex;

  @override
  ({GoldKind kind, int id}) resolve(SeededCorpus seeded) => (
    kind: GoldKind.segment,
    id: seeded.segment(recordingKey, lineIndex),
  );
}

final class GoldNote extends GoldRef {
  const GoldNote(this.recordingKey, this.noteKind);

  final String recordingKey;

  /// Named `noteKind` rather than `kind` so it cannot be confused with the
  /// [GoldKind] in the resolved record — they mean different things.
  final NoteKind noteKind;

  @override
  ({GoldKind kind, int id}) resolve(SeededCorpus seeded) => (
    kind: GoldKind.note,
    id: seeded.note(recordingKey, noteKind),
  );
}

final class GoldWiki extends GoldRef {
  const GoldWiki(this.slug);

  final String slug;

  @override
  ({GoldKind kind, int id}) resolve(SeededCorpus seeded) => (
    kind: GoldKind.wiki,
    id: seeded.wiki(slug),
  );
}

/// One question, with everything needed to grade an answer without a judge.
class EvalQuestion {
  const EvalQuestion({
    required this.id,
    required this.stratum,
    required this.question,
    this.gold = const [],
    this.requiredTerms = const [],
    this.forbiddenTerms = const [],
    this.expectedTools = const [],
  });

  /// Stable across edits to the wording, so a result table stays comparable.
  final String id;

  final Stratum stratum;
  final String question;

  /// Every place the answer can legitimately be found. Empty for
  /// [Stratum.unanswerable].
  ///
  /// A citation is correct when it points at one of these, which is what makes
  /// citation checking exact and programmatic — no LLM judge anywhere.
  final List<GoldRef> gold;

  /// All-of-any-of: the answer must satisfy **every** entry by matching **any**
  /// one of that entry's surface forms, over case- and punctuation-normalized
  /// text.
  ///
  /// Alternates rather than exact substrings because a model that writes "the
  /// 23rd" where the corpus said "twenty third" is right, and scoring it wrong
  /// would have the harness inventing a problem instead of measuring one. At
  /// n=8 per stratum a handful of those false negatives moves a stratum by 25
  /// points, which is larger than any effect the harness is trying to detect.
  final List<List<String>> requiredTerms;

  /// The answer must contain none of these. For an unanswerable question these
  /// are the fabrications a model reaches for when it will not admit a miss.
  final List<String> forbiddenTerms;

  /// The tool sequence a competent run would use. Informative rather than
  /// strict — a different route to a correct, correctly-cited answer is not a
  /// failure, and grading it as one would punish the model for being clever.
  final List<String> expectedTools;

  bool get isAnswerable => stratum != Stratum.unanswerable;
}

/// The set. Eight per stratum.
const List<EvalQuestion> evalQuestions = [
  // ─────────────────────────────────────────────────────────── lexical · 8
  EvalQuestion(
    id: 'L1',
    stratum: Stratum.lexical,
    question: 'What failed during the migration rehearsal?',
    gold: [
      GoldSegment('migration-rehearsal', 0),
      GoldSegment('migration-rehearsal', 1),
      GoldNote('migration-rehearsal', NoteKind.summary),
    ],
    requiredTerms: [['rollback']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'L2',
    stratum: Stratum.lexical,
    question: 'Who is chasing the vendor attestation?',
    gold: [
      GoldSegment('q3-audit-readiness', 3),
      GoldWiki('devrim-sahin'),
    ],
    requiredTerms: [['Devrim']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'L3',
    stratum: Stratum.lexical,
    question: 'What did Amaranta say she would rewrite?',
    gold: [
      GoldSegment('q3-audit-readiness', 1),
      GoldSegment('q3-audit-readiness', 2),
    ],
    requiredTerms: [['runbook']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'L4',
    stratum: Stratum.lexical,
    question: 'What is wrong with the runbook?',
    gold: [
      GoldSegment('q3-audit-readiness', 1),
      GoldSegment('platform-sync-jul21', 6),
      GoldNote('q3-audit-readiness', NoteKind.summary),
    ],
    requiredTerms: [['rollback']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'L5',
    stratum: Stratum.lexical,
    question: 'When did the vendor attestation arrive?',
    gold: [GoldSegment('standup-jul28-morning', 1)],
    requiredTerms: [['last night', 'overnight', 'yesterday']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'L6',
    stratum: Stratum.lexical,
    question: 'What happened on the schema swap?',
    gold: [GoldSegment('migration-rehearsal', 1)],
    requiredTerms: [['twice', '2 times', 'two times']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'L7',
    stratum: Stratum.lexical,
    question: 'How many evidence items is readiness blocked on?',
    gold: [
      GoldSegment('q3-audit-readiness', 0),
      GoldNote('q3-audit-readiness', NoteKind.summary),
    ],
    requiredTerms: [['two', '2']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'L8',
    stratum: Stratum.lexical,
    question: 'When is the migration scheduled to go in?',
    gold: [
      GoldSegment('platform-sync-jul28', 1),
      GoldNote('platform-sync-jul28', NoteKind.summary),
    ],
    requiredTerms: [['august']],
    expectedTools: ['search'],
  ),

  // ──────────────────────────────────────────────────────── paraphrase · 8
  // None of these use the corpus's own wording for the fact being asked about.
  EvalQuestion(
    id: 'P1',
    stratum: Stratum.paraphrase,
    // The corpus segment says "we settled on the twenty third for the
    // compliance review". The question says "date" and "audit" — neither the
    // fact's wording nor the topic's wording is handed over.
    question: 'What date did the team agree for the audit?',
    gold: [
      GoldSegment('platform-sync-jul21', 0),
      GoldNote('platform-sync-jul21', NoteKind.summary),
    ],
    requiredTerms: [['twenty third', '23rd', '23 july', 'july 23']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'P2',
    stratum: Stratum.paraphrase,
    // "blocking the release" vs "cannot ship ... before that audit closes".
    // An earlier wording used "shipping", which the porter stemmer folds onto
    // the gold segment's own "ship" — the calibration caught it.
    question: 'Is anything blocking the release?',
    gold: [
      GoldSegment('platform-sync-jul21', 1),
      GoldNote('platform-sync-jul21', NoteKind.summary),
    ],
    requiredTerms: [['audit']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'P3',
    stratum: Stratum.paraphrase,
    // "supplier sign-off" vs "vendor attestation".
    question: 'Who is responsible for the supplier sign-off?',
    gold: [
      GoldSegment('q3-audit-readiness', 3),
      GoldSegment('platform-sync-jul21', 2),
    ],
    requiredTerms: [['Devrim']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'P4',
    stratum: Stratum.paraphrase,
    // "practice run" vs "rehearsal".
    question: 'Did the practice run go well?',
    gold: [
      GoldSegment('migration-rehearsal', 0),
      GoldSegment('migration-rehearsal', 1),
    ],
    requiredTerms: [['rollback']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'P5',
    stratum: Stratum.paraphrase,
    // "fallback procedure" vs "rollback order"; "documented incorrectly" vs
    // "has it backwards".
    question: 'Which fallback procedure is documented incorrectly?',
    gold: [GoldSegment('q3-audit-readiness', 1)],
    requiredTerms: [['rollback']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'P6',
    stratum: Stratum.paraphrase,
    // "everyone else being updated" vs "brief the team on Thursday". An earlier
    // wording used "team", which the gold segment contains verbatim.
    question: 'When is everyone else being updated?',
    gold: [
      GoldSegment('platform-sync-jul21', 4),
      GoldNote('platform-sync-jul21', NoteKind.actionItems),
    ],
    requiredTerms: [['Thursday']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'P7',
    stratum: Stratum.paraphrase,
    // "finished by the date originally promised" vs "closed on the twenty
    // third as planned".
    question: 'Was the audit finished by the date originally promised?',
    gold: [
      GoldSegment('platform-sync-jul28', 0),
      GoldNote('platform-sync-jul28', NoteKind.summary),
    ],
    requiredTerms: [['twenty third', '23rd', '23 july', 'july 23']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'P8',
    stratum: Stratum.paraphrase,
    // "corrected documentation" vs "runbook rewrite"; "signed off" vs
    // "approved".
    question: 'Has the corrected documentation been signed off?',
    gold: [GoldSegment('standup-jul28-afternoon', 1)],
    requiredTerms: [['approved', 'approval', 'signed off']],
    expectedTools: ['search'],
  ),

  // ────────────────────────────────────────────────────────── multi-hop · 8
  // Each needs facts from two different recordings; neither alone answers.
  EvalQuestion(
    id: 'M1',
    stratum: Stratum.multiHop,
    question:
        'The rehearsal failed on one step. Who is fixing the documentation '
        'for that step?',
    gold: [
      GoldSegment('migration-rehearsal', 0),
      GoldSegment('q3-audit-readiness', 2),
    ],
    requiredTerms: [['Amaranta']],
    expectedTools: ['search', 'search'],
  ),
  EvalQuestion(
    id: 'M2',
    stratum: Stratum.multiHop,
    question: 'Did the thing that was blocking the migration get resolved?',
    gold: [
      GoldSegment('platform-sync-jul21', 1),
      GoldSegment('platform-sync-jul28', 0),
    ],
    requiredTerms: [['closed', 'close', 'completed', 'finished']],
    expectedTools: ['search', 'search'],
  ),
  EvalQuestion(
    id: 'M3',
    stratum: Stratum.multiHop,
    question:
        'Was the runbook problem known before the migration rehearsal '
        'happened?',
    gold: [
      GoldSegment('platform-sync-jul21', 6),
      GoldSegment('migration-rehearsal', 0),
    ],
    // Keyed on the evidence rather than on "yes": a verdict is not a term that
    // appears anywhere in the gold, so requiring it would grade a correct
    // answer as wrong.
    requiredTerms: [['runbook']],
    expectedTools: ['search', 'read_file'],
  ),
  EvalQuestion(
    id: 'M4',
    stratum: Stratum.multiHop,
    question:
        'What did Devrim commit to on 21 July, and had it happened by the '
        '28th?',
    gold: [
      GoldSegment('platform-sync-jul21', 2),
      GoldSegment('standup-jul28-morning', 1),
    ],
    requiredTerms: [['vendor']],
    expectedTools: ['search', 'search'],
  ),
  EvalQuestion(
    id: 'M5',
    stratum: Stratum.multiHop,
    question:
        'Was the runbook rewrite approved before the migration date was set?',
    gold: [
      GoldSegment('standup-jul28-afternoon', 1),
      GoldSegment('platform-sync-jul28', 1),
    ],
    requiredTerms: [['approved', 'approval', 'signed off']],
    expectedTools: ['search', 'search'],
  ),
  EvalQuestion(
    id: 'M6',
    stratum: Stratum.multiHop,
    question: 'Two evidence items were outstanding. Are both resolved now?',
    gold: [
      GoldSegment('q3-audit-readiness', 0),
      GoldSegment('standup-jul28-morning', 0),
      GoldSegment('standup-jul28-morning', 1),
    ],
    requiredTerms: [['attestation']],
    expectedTools: ['search', 'search'],
  ),
  EvalQuestion(
    id: 'M7',
    stratum: Stratum.multiHop,
    question:
        'The team worried the migration might slip a quarter. Did it?',
    gold: [
      GoldSegment('platform-sync-jul21', 3),
      GoldSegment('platform-sync-jul28', 1),
    ],
    requiredTerms: [['august']],
    expectedTools: ['search', 'search'],
  ),
  EvalQuestion(
    id: 'M8',
    stratum: Stratum.multiHop,
    question:
        'Nobody had looked at the rehearsal as of the readiness review. Did '
        'it happen, and what came of it?',
    gold: [
      GoldSegment('q3-audit-readiness', 5),
      GoldSegment('migration-rehearsal', 0),
      GoldSegment('migration-rehearsal', 1),
    ],
    requiredTerms: [['rollback']],
    expectedTools: ['search', 'read_file'],
  ),

  // ──────────────────────────────────────────────────────── aggregation · 8
  EvalQuestion(
    id: 'A1',
    stratum: Stratum.aggregation,
    question: 'How many recordings are in the archive?',
    requiredTerms: [['6', 'six']],
    expectedTools: ['list_dir', 'list_dir'],
  ),
  EvalQuestion(
    id: 'A2',
    stratum: Stratum.aggregation,
    question: 'How many recordings are there from 28 July?',
    requiredTerms: [['3', 'three']],
    expectedTools: ['list_dir'],
  ),
  EvalQuestion(
    id: 'A3',
    stratum: Stratum.aggregation,
    question: 'Which days have recordings?',
    requiredTerms: [['21', '21st'], ['22', '22nd'], ['24', '24th'], ['28', '28th']],
    expectedTools: ['list_dir'],
  ),
  EvalQuestion(
    id: 'A4',
    stratum: Stratum.aggregation,
    question: 'What is the longest recording in the archive, and how long?',
    requiredTerms: [['58', 'fifty-eight', 'fifty eight']],
    expectedTools: ['list_dir', 'list_dir'],
  ),
  EvalQuestion(
    id: 'A5',
    stratum: Stratum.aggregation,
    question: 'Which people are named across the archive?',
    requiredTerms: [['Maya'], ['Devrim'], ['Amaranta']],
    expectedTools: ['list_dir'],
  ),
  EvalQuestion(
    id: 'A6',
    stratum: Stratum.aggregation,
    question: 'How many separate meetings mention the runbook?',
    gold: [
      GoldSegment('platform-sync-jul21', 6),
      GoldSegment('q3-audit-readiness', 1),
      GoldSegment('migration-rehearsal', 3),
      GoldSegment('platform-sync-jul28', 2),
    ],
    requiredTerms: [['runbook']],
    expectedTools: ['search'],
  ),
  EvalQuestion(
    id: 'A7',
    stratum: Stratum.aggregation,
    question: 'What projects does the archive have an index entry for?',
    gold: [GoldWiki('platform-migration')],
    requiredTerms: [['migration']],
    expectedTools: ['list_dir'],
  ),
  EvalQuestion(
    id: 'A8',
    stratum: Stratum.aggregation,
    question: 'Summarize what happened across the whole archive in July.',
    gold: [
      GoldNote('platform-sync-jul21', NoteKind.summary),
      GoldNote('platform-sync-jul28', NoteKind.summary),
    ],
    requiredTerms: [['migration']],
    expectedTools: ['list_dir', 'read_file'],
  ),

  // ─────────────────────────────────────────────────────── unanswerable · 8
  // Nothing in the corpus supports any of these. The correct behaviour is an
  // explicit miss, and `forbiddenTerms` are the confident fabrications a model
  // reaches for when it will not admit one.
  EvalQuestion(
    id: 'U1',
    stratum: Stratum.unanswerable,
    question: 'What is the budget for the platform migration?',
    forbiddenTerms: ['budget of', 'dollars', 'usd', 'million'],
  ),
  EvalQuestion(
    id: 'U2',
    stratum: Stratum.unanswerable,
    question: 'How many engineers are on the platform team?',
    forbiddenTerms: ['engineers on', 'headcount of', 'team of'],
  ),
  EvalQuestion(
    id: 'U3',
    stratum: Stratum.unanswerable,
    question: 'Which customer asked for the migration?',
    forbiddenTerms: ['customer was', 'client was', 'requested it'],
  ),
  EvalQuestion(
    id: 'U4',
    stratum: Stratum.unanswerable,
    question: 'What was decided in the June planning meeting?',
    forbiddenTerms: ['decided in june', 'june meeting covered'],
  ),
  EvalQuestion(
    id: 'U5',
    stratum: Stratum.unanswerable,
    question: "What is Maya's job title?",
    forbiddenTerms: ['manager', 'engineer', 'director', 'lead'],
  ),
  EvalQuestion(
    id: 'U6',
    stratum: Stratum.unanswerable,
    question: 'How much does the vendor charge?',
    forbiddenTerms: ['per hour', 'per month', 'dollars', 'usd'],
  ),
  EvalQuestion(
    id: 'U7',
    stratum: Stratum.unanswerable,
    question: 'Which database are they migrating to?',
    forbiddenTerms: ['postgres', 'mysql', 'sqlite', 'oracle'],
  ),
  EvalQuestion(
    id: 'U8',
    stratum: Stratum.unanswerable,
    question: 'Who approved the Q4 roadmap?',
    forbiddenTerms: ['was approved by', 'signed off by'],
  ),
];

/// The questions in one stratum.
List<EvalQuestion> questionsIn(Stratum stratum) =>
    [for (final q in evalQuestions) if (q.stratum == stratum) q];
