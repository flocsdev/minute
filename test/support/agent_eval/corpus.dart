/// The seeded archive the eval harness asks questions of.
///
/// Written through the real `RecordingRepository` into `AppDatabase.memory()`, so
/// FTS5 stemming, diacritic folding and the cleaned-over-raw coalesce are all the
/// real thing rather than a mock of it. That matters: the harness's first job is
/// to measure retrieval, and a mocked index measures nothing.
///
/// Pure Dart with no `flutter_test` import, because
/// `integration_test/agent_device_test.dart` reaches it by relative path and runs
/// on a device. Deliberately not in `lib/` — fixture data must not ship inside
/// the app binary.
///
/// Naming follows `test/fixtures/mock_minutes.dart`: invented people, one
/// uncomfortably long title, and `Devrim Şahin` so the `remove_diacritics 2`
/// path is exercised end to end rather than only in a unit test.
///
/// **The corpus is written before the questions, and the questions are written
/// from the corpus.** Questions written after watching the tools work become
/// questions the tools happen to answer.
library;

import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

/// One utterance in a seeded recording.
class CorpusLine {
  const CorpusLine(this.text, {this.speaker, this.cleaned});

  /// What the recognizer produced, or the only version if [cleaned] is null.
  final String text;

  /// Which seeded speaker said it, by display name. Null means unattributed —
  /// a real state, not a missing one.
  final String? speaker;

  /// Set on a few lines so the coalesce path is live: search must match this
  /// and must *not* match [text].
  final String? cleaned;
}

/// One seeded recording.
class CorpusRecording {
  const CorpusRecording({
    required this.key,
    required this.title,
    required this.startedAt,
    required this.duration,
    required this.lines,
    this.summary,
    this.actionItems,
    this.state = RecordingLifecycle.ready,
  });

  /// Stable handle the question set refers to, so a question never depends on a
  /// row id or on insertion order.
  final String key;

  final String title;
  final DateTime startedAt;
  final Duration duration;
  final List<CorpusLine> lines;

  /// A generated summary, when this recording has one. Several questions are
  /// answerable from a summary alone, which is the case `search` spanning three
  /// corpora exists to serve.
  final String? summary;

  final String? actionItems;

  final RecordingLifecycle state;
}

/// A wiki entry, so `/wiki/**` is not an empty namespace in the eval.
class CorpusWikiEntry {
  const CorpusWikiEntry({
    required this.kind,
    required this.name,
    required this.slug,
    required this.body,
    this.summary,
  });

  final WikiKind kind;
  final String name;
  final String slug;
  final String body;
  final String? summary;
}

const String mayaName = 'Maya Okonkwo';
const String devrimName = 'Devrim Şahin';
const String amarantaName = 'Amaranta Villalobos-戸田';

/// Every speaker the corpus attributes a line to.
const List<String> corpusSpeakers = [mayaName, devrimName, amarantaName];

DateTime _at(int month, int day, int hour, [int minute = 0]) =>
    DateTime(2026, month, day, hour, minute);

/// Six recordings across five days in two months.
///
/// The shape is chosen so each question stratum has something to bite on:
///
/// * **Lexical** — plenty of distinctive words appearing verbatim.
/// * **Paraphrase** — the audit decision is recorded as *"we settled on the
///   twenty third"*, never as the words a user would type ("deadline",
///   "agreed", "due date"). That is the whole point of the stratum.
/// * **Multi-hop** — the migration blocks on the audit in one recording and the
///   audit's date is fixed in another; neither alone answers "can the migration
///   land this quarter".
/// * **Aggregation** — six recordings over five distinct days, with two sharing
///   a title so the disambiguation path is live.
/// * **Unanswerable** — nothing here mentions budget, headcount, or a customer
///   name, and no recording exists in June.
final List<CorpusRecording> corpus = [
  CorpusRecording(
    key: 'platform-sync-jul21',
    title: 'Platform sync',
    startedAt: _at(7, 21, 14, 5),
    duration: const Duration(minutes: 42),
    summary:
        'The compliance review closes on the twenty third and the migration '
        'cannot land before it. Devrim owns the vendor confirmation.',
    actionItems:
        'Devrim confirms the vendor window.\n'
        'Maya briefs the team on Thursday.',
    lines: [
      const CorpusLine(
        'so we settled on the twenty third for the compliance review',
        speaker: mayaName,
      ),
      const CorpusLine(
        'um and we we cant ship the migration before that ordit closes',
        speaker: mayaName,
        // The coalesce path: search must find "audit" here and not "ordit".
        cleaned: 'And we cannot ship the migration before that audit closes.',
      ),
      const CorpusLine(
        'right I am confirming the window with the vendor today',
        speaker: devrimName,
      ),
      const CorpusLine(
        'if it slips again we push the whole migration to Q four',
        speaker: mayaName,
      ),
      const CorpusLine('can you brief the team on Thursday', speaker: devrimName),
      const CorpusLine(
        'yes before standup, and I will update the runbook by end of week',
        speaker: mayaName,
      ),
      const CorpusLine('the runbook still says the old rollback order'),
    ],
  ),

  CorpusRecording(
    key: 'q3-audit-readiness',
    title:
        'Q3 audit readiness review with the platform and compliance working '
        'groups',
    startedAt: _at(7, 22, 9, 30),
    duration: const Duration(minutes: 58),
    summary:
        'Readiness is blocked on two evidence items. The rollback order in the '
        'runbook is wrong and Amaranta is rewriting it.',
    lines: [
      const CorpusLine(
        'we are blocked on two evidence items for readiness',
        speaker: amarantaName,
      ),
      const CorpusLine(
        'the first is the rollback order, the runbook has it backwards',
        speaker: amarantaName,
      ),
      const CorpusLine('I will rewrite that section myself', speaker: amarantaName),
      const CorpusLine(
        'the second is the vendor attestation which Devrim is chasing',
        speaker: devrimName,
      ),
      const CorpusLine(
        'once both land the review can close on the date we agreed',
        speaker: amarantaName,
      ),
      const CorpusLine(
        'nobody has looked at the migration rehearsal yet',
        speaker: devrimName,
      ),
    ],
  ),

  CorpusRecording(
    key: 'migration-rehearsal',
    title: 'Migration rehearsal',
    startedAt: _at(7, 24, 11),
    duration: const Duration(minutes: 31),
    summary:
        'The rehearsal ran clean except for the rollback step, which failed '
        'twice. Depends on the audit closing first.',
    lines: [
      const CorpusLine('the rehearsal ran clean until the rollback step'),
      const CorpusLine('that failed twice, both times on the schema swap'),
      const CorpusLine(
        'we cannot do the real thing until the review closes anyway',
        speaker: mayaName,
      ),
      const CorpusLine(
        'Amaranta is rewriting the runbook section that covers it',
        speaker: mayaName,
      ),
      const CorpusLine('so realistically this is a next-quarter problem'),
    ],
  ),

  // Same title as the first recording, a different day: the common weekly
  // meeting, and the case that keeps `<slug>.md` pretty rather than
  // disambiguated.
  CorpusRecording(
    key: 'platform-sync-jul28',
    title: 'Platform sync',
    startedAt: _at(7, 28, 14, 5),
    duration: const Duration(minutes: 27),
    summary:
        'The compliance review closed on time. The migration is scheduled for '
        'the first week of August.',
    lines: [
      const CorpusLine(
        'the review closed on the twenty third as planned',
        speaker: devrimName,
      ),
      const CorpusLine(
        'so the migration goes in the first week of August',
        speaker: mayaName,
      ),
      const CorpusLine('the runbook rewrite landed on Friday', speaker: amarantaName),
      const CorpusLine('good, then nothing is blocking us', speaker: mayaName),
    ],
  ),

  // Two recordings sharing a title *on the same day* — the disambiguation case,
  // which the aggregation stratum can count and read_file has to address.
  CorpusRecording(
    key: 'standup-jul28-morning',
    title: 'Standup',
    startedAt: _at(7, 28, 9, 15),
    duration: const Duration(minutes: 8),
    lines: [
      const CorpusLine('runbook rewrite is in review', speaker: amarantaName),
      const CorpusLine('vendor attestation arrived last night', speaker: devrimName),
    ],
  ),
  CorpusRecording(
    key: 'standup-jul28-afternoon',
    title: 'Standup',
    startedAt: _at(7, 28, 17, 30),
    duration: const Duration(minutes: 6),
    lines: [
      const CorpusLine('nothing new since this morning', speaker: devrimName),
      const CorpusLine('rewrite is approved', speaker: amarantaName),
    ],
  ),
];

/// Two entries, so `/wiki/**` is walkable and `wiki_search` has content.
const List<CorpusWikiEntry> corpusWiki = [
  CorpusWikiEntry(
    kind: WikiKind.project,
    name: 'Platform migration',
    slug: 'platform-migration',
    summary: 'Moving the platform onto the new schema.',
    body:
        'Blocked on the compliance review through most of July. Rehearsal '
        'failed on the rollback step. Scheduled for the first week of August.',
  ),
  CorpusWikiEntry(
    kind: WikiKind.person,
    name: devrimName,
    slug: 'devrim-sahin',
    summary: 'Owns vendor relationships.',
    body: 'Chasing the vendor attestation for the Q3 review.',
  ),
];

/// What [seedCorpus] gives back: the ids the question set's gold labels resolve
/// against.
class SeededCorpus {
  const SeededCorpus({
    required this.recordingIds,
    required this.segmentIds,
    required this.noteIds,
    required this.wikiIds,
    required this.speakerIds,
  });

  /// `CorpusRecording.key` → row id.
  final Map<String, int> recordingIds;

  /// `'<key>#<lineIndex>'` → `transcript_segments.id`.
  ///
  /// Keyed by position rather than by text so a gold label survives an edit to
  /// the wording of a neighbouring line.
  final Map<String, int> segmentIds;

  /// `'<recordingKey>#<NoteKind.name>'` → `notes.id`. Several questions are
  /// answerable from a summary alone, so a summary has to be labellable as gold.
  final Map<String, int> noteIds;

  /// `slug` → `wiki_entries.id`.
  final Map<String, int> wikiIds;

  final Map<String, int> speakerIds;

  /// The segment id for one corpus line, by recording key and line index.
  int segment(String key, int lineIndex) {
    final id = segmentIds['$key#$lineIndex'];
    if (id == null) {
      throw ArgumentError('no seeded segment for $key#$lineIndex');
    }
    return id;
  }

  int recording(String key) {
    final id = recordingIds[key];
    if (id == null) throw ArgumentError('no seeded recording for $key');
    return id;
  }

  /// The note id for one recording's summary or action list.
  ///
  /// Several questions are answerable from a summary alone, so a summary has to
  /// be labellable as gold — otherwise a model that correctly cites the summary
  /// would be graded as having cited nothing.
  int note(String key, NoteKind kind) {
    final id = noteIds['$key#${kind.name}'];
    if (id == null) throw ArgumentError('no seeded ${kind.name} note for $key');
    return id;
  }

  int wiki(String slug) {
    final id = wikiIds[slug];
    if (id == null) throw ArgumentError('no seeded wiki entry for $slug');
    return id;
  }
}

/// Writes the corpus into [db] through the real repository.
///
/// Speakers are enrolled with zero embeddings: the resolver is not under test
/// here, and attribution only has to *exist* for the questions that ask who said
/// something.
///
/// [extra] and [extraSpeakers] add recordings after the corpus — the semantic
/// eval's haystack (`haystack.dart`). Every other caller leaves them empty,
/// because the aggregation questions count what is here.
Future<SeededCorpus> seedCorpus(
  AppDatabase db, {
  List<CorpusRecording> extra = const [],
  List<String> extraSpeakers = const [],
}) async {
  final library = DriftRecordingRepository(db);

  final speakerIds = <String, int>{};
  for (final name in [...corpusSpeakers, ...extraSpeakers]) {
    speakerIds[name] = await library.enrollSpeaker(
      name: name,
      embedding: Float32List(192),
      embeddingModelId: 'campplus-sv-en-voxceleb-16k',
    );
  }

  final recordingIds = <String, int>{};
  final segmentIds = <String, int>{};
  final noteIds = <String, int>{};
  final wikiIds = <String, int>{};

  for (final entry in [...corpus, ...extra]) {
    final recording = await library.startRecording(
      uuid: 'eval-${entry.key}',
      title: entry.title,
      startedAt: entry.startedAt,
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    recordingIds[entry.key] = recording.id;

    await library.appendSegments(recording.id, [
      for (final (index, line) in entry.lines.indexed)
        NewSegment(
          idx: index,
          start: Duration(seconds: index * 12),
          end: Duration(seconds: index * 12 + 10),
          text: line.text,
        ),
    ]);

    // Cleanup and attribution are separate passes in the real pipeline, so they
    // are separate passes here.
    for (final (index, line) in entry.lines.indexed) {
      if (line.cleaned case final cleaned?) {
        await library.setCleanedText(recording.id, index, cleaned);
      }
      if (line.speaker case final speaker?) {
        await library.attributeSegment(
          recordingId: recording.id,
          idx: index,
          speakerId: speakerIds[speaker]!,
        );
      }
    }

    for (final segment in await library.segmentsOf(recording.id)) {
      segmentIds['${entry.key}#${segment.idx}'] = segment.id;
    }

    for (final (kind, body) in [
      (NoteKind.summary, entry.summary),
      (NoteKind.actionItems, entry.actionItems),
    ]) {
      if (body == null) continue;
      await library.upsertNote(
        recordingId: recording.id,
        kind: kind,
        title: entry.title,
        body: body,
        generatedBy: 'qwen3-4b-instruct-2507-q4-k-m',
      );
    }
    for (final note in await library.notesOf(recording.id)) {
      noteIds['${entry.key}#${note.kind.name}'] = note.id;
    }

    await library.finishRecording(
      recordingId: recording.id,
      endedAt: entry.startedAt.add(entry.duration),
      duration: entry.duration,
    );
    await library.setState(recording.id, entry.state);
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  for (final entry in corpusWiki) {
    final row = await db.into(db.wikiEntries).insertReturning(
      WikiEntriesCompanion.insert(
        uuid: 'eval-wiki-${entry.slug}',
        kind: entry.kind,
        canonicalName: entry.name,
        slug: entry.slug,
        summary: Value(entry.summary),
        body: Value(entry.body),
        createdAt: now,
        updatedAt: now,
      ),
    );
    wikiIds[entry.slug] = row.id;
  }

  return SeededCorpus(
    recordingIds: recordingIds,
    segmentIds: segmentIds,
    noteIds: noteIds,
    wikiIds: wikiIds,
    speakerIds: speakerIds,
  );
}
