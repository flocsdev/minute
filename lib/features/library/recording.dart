/// Domain models for the archive.
///
/// Repositories return these, never drift row classes
/// (`docs/eng/02-architecture.md` §1). That boundary is what lets the schema
/// change without the UI knowing, and what keeps `drift` out of widget files.
library;

import 'package:minute/core/db/database.dart';

export 'package:minute/core/db/database.dart'
    show
        NoteKind,
        RecordingKind,
        RecordingLifecycle,
        SegmentSource,
        SummaryShape,
        WikiKind;

/// One capture session.
class Recording {
  const Recording({
    required this.id,
    required this.uuid,
    required this.title,
    required this.startedAt,
    required this.endedAt,
    required this.duration,
    required this.kind,
    required this.audioPath,
    required this.audioRetained,
    required this.asrModelId,
    required this.effectiveSampleRate,
    required this.state,
    required this.errorMessage,
    this.titleIsAuto = false,
    this.audioBytes,
    this.asrLanguage,
    this.importedFrom,
    this.llmModelId,
    this.summaryPending = false,
    this.summaryShape,
  });

  factory Recording.fromRow(RecordingRow row) => Recording(
    id: row.id,
    uuid: row.uuid,
    title: row.title,
    titleIsAuto: row.titleIsAuto,
    startedAt: DateTime.fromMillisecondsSinceEpoch(row.startedAt),
    endedAt: row.endedAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row.endedAt!),
    duration: Duration(milliseconds: row.durationMs),
    kind: row.kind,
    audioPath: row.audioPath,
    audioBytes: row.audioBytes,
    audioRetained: row.audioRetained,
    asrModelId: row.asrModelId,
    asrLanguage: row.asrLanguage,
    effectiveSampleRate: row.effectiveSampleRate,
    state: row.state,
    errorMessage: row.errorMessage,
    importedFrom: row.importedFrom,
    llmModelId: row.llmModelId,
    summaryPending: row.summaryPendingSince != null,
    summaryShape: row.summaryShape,
  );

  final int id;
  final String uuid;
  final String title;

  /// Whether [title] is still the [timestampTitle] it started with.
  final bool titleIsAuto;
  final DateTime startedAt;
  final DateTime? endedAt;

  /// Length on the transcript's timeline: captured audio plus interruptions.
  /// Shorter than `endedAt - startedAt` when the user paused.
  final Duration duration;
  final RecordingKind kind;
  final String? audioPath;

  /// What the kept audio occupies, or null when none is kept or nobody counted.
  final int? audioBytes;
  final bool audioRetained;
  final String asrModelId;

  /// The language the recogniser was told, or null when it detected it.
  final String? asrLanguage;

  /// What the platform actually delivered, which is not always 16 kHz.
  final int effectiveSampleRate;

  final RecordingLifecycle state;
  final String? errorMessage;

  /// The original file's name when this was imported rather than recorded.
  final String? importedFrom;

  /// The model that cleaned this transcript, or null when only the rule pass
  /// has touched it. Rule cleanup writes `cleanedText` too, so the segments
  /// alone cannot say whether the model pass ever ran.
  final String? llmModelId;

  /// True while the summary queue owes this recording a summary.
  final bool summaryPending;

  /// What this recording is summarized as, or null until that is decided.
  final SummaryShape? summaryShape;

  bool get isImported => importedFrom != null;

  bool get isModelCleaned => llmModelId != null;

  /// True when the capture pipeline had to resample to reach 16 kHz.
  bool get wasResampled => effectiveSampleRate != 16000;
}

/// What a recording is called until the calendar or its summary names it, or for
/// good when neither can. The v12 migration recognises this pattern.
String timestampTitle(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${at.year}-${two(at.month)}-${two(at.day)} '
      '${two(at.hour)}:${two(at.minute)}';
}

/// A recording as a row in the archive: how many turns it has, how many people
/// were told apart in it, and what it was about. The list query must never load
/// segment text.
class RecordingSummary {
  const RecordingSummary({
    required this.recording,
    required this.segmentCount,
    this.speakerCount = 0,
    this.gist,
  });

  final Recording recording;
  final int segmentCount;

  /// How many different speakers its turns are attributed to. Zero when nobody
  /// was identified, which is not evidence of one person talking.
  final int speakerCount;

  /// The first sentence of its summary, or null when it has none.
  final String? gist;

  /// Whether there is a summary. One without a word in it is never stored, so
  /// its first sentence is there whenever it is.
  bool get hasSummary => gist != null;

  /// What a list calls it: its name, or for one that has none yet, what it was
  /// about. Never the timestamp, which the row says already.
  String get lead =>
      recording.titleIsAuto ? gist ?? 'Recording' : recording.title;

  /// What a list says under [lead], or null when there is nothing or [lead]
  /// says it.
  String? get gistUnderLead => recording.titleIsAuto ? null : gist;

  /// Whether its strip tells a list anything.
  ///
  /// While the phone works on it the strip is how far that has got. After that
  /// it is who spoke when, and with one voice, or none told apart, that is a
  /// bar of one colour.
  bool get stripSaysSomething => switch (recording.state) {
    RecordingLifecycle.recording ||
    RecordingLifecycle.transcribing ||
    RecordingLifecycle.cleaning => true,
    RecordingLifecycle.ready || RecordingLifecycle.failed => speakerCount > 1,
  };
}

/// A turn's bounds, without its words.
///
/// A strip in the archive list needs only when people spoke, so this is what is
/// read for one. Keeping it a separate type from [TranscriptSegment] is what
/// stops someone "simplifying" the lean query back into the full one.
class UtteranceBounds {
  const UtteranceBounds({
    required this.start,
    required this.end,
    this.speakerId,
  });

  final Duration start;
  final Duration end;
  final int? speakerId;

  Duration get duration => end - start;
}

/// One span of transcribed speech.
class TranscriptSegment {
  const TranscriptSegment({
    required this.id,
    required this.recordingId,
    required this.idx,
    required this.start,
    required this.end,
    required this.text,
    required this.cleanedText,
    required this.confidence,
    required this.isGap,
    required this.source,
    this.speakerId,
  });

  factory TranscriptSegment.fromRow(TranscriptSegmentRow row) =>
      TranscriptSegment(
        id: row.id,
        recordingId: row.recordingId,
        idx: row.idx,
        start: Duration(milliseconds: row.startMs),
        end: Duration(milliseconds: row.endMs),
        text: row.rawText,
        cleanedText: row.cleanedText,
        confidence: row.confidence,
        isGap: row.isGap,
        source: row.source,
        speakerId: row.speakerId,
      );

  final int id;
  final int recordingId;
  final int idx;
  final Duration start;
  final Duration end;
  final String text;
  final String? cleanedText;
  final double? confidence;
  final bool isGap;
  final SegmentSource source;

  /// Who the resolver thinks said this, or null. Null is a real answer, not a
  /// missing one — an utterance too short to identify is left unattributed
  /// rather than assigned to the nearest guess.
  final int? speakerId;

  /// What to render. Cleanup is an enhancement layered over the record, so the
  /// raw text is what shows until a cleaned version exists.
  String get displayText => cleanedText ?? text;

  /// A person rewrote this line, and no cleanup may replace it.
  bool get isCorrected => source == SegmentSource.manual;

  Duration get length => end - start;
}

/// How many of [segments] a person corrected.
int correctedLines(Iterable<TranscriptSegment> segments) =>
    segments.where((segment) => segment.isCorrected).length;

/// Prose attached to a recording — a summary, its lists, or something a person
/// typed.
///
/// [generatedBy] is the model id that wrote it, null when a person did. The
/// detail screen reads that to decide whether the *"written on this device"*
/// rule appears, which is what keeps the model's contribution visually
/// falsifiable (decision G3). [generatedOn] is where that model ran when it was
/// not on this device (decision M37).
class Note {
  const Note({
    required this.id,
    required this.uuid,
    required this.recordingId,
    required this.title,
    required this.body,
    required this.kind,
    required this.generatedBy,
    required this.generatedAt,
    required this.updatedAt,
    this.generatedOn,
  });

  factory Note.fromRow(NoteRow row) => Note(
    id: row.id,
    uuid: row.uuid,
    recordingId: row.recordingId,
    title: row.title,
    body: row.body,
    kind: row.kind,
    generatedBy: row.generatedBy,
    generatedOn: row.generatedOn,
    generatedAt: row.generatedAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row.generatedAt!),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );

  final int id;
  final String uuid;
  final int? recordingId;
  final String title;
  final String body;
  final NoteKind kind;
  final String? generatedBy;

  /// `OpenAI`, `192.168.1.20:1234`, or null for this device.
  final String? generatedOn;
  final DateTime? generatedAt;
  final DateTime updatedAt;

  bool get isGenerated => generatedBy != null;

  /// How a file names what wrote it, or null when a person did: `generated on
  /// device by gemma-4-e2b`, `generated by gpt-5.1 on OpenAI`.
  String? get provenance => switch ((generatedBy, generatedOn)) {
    (null, _) => null,
    (final model?, null) => 'generated on device by $model',
    (final model?, final place?) => 'generated by $model on $place',
  };

  /// The order a document shows a recording's notes in: the summary, its list,
  /// its to-dos, then what a person wrote.
  ///
  /// By kind, not by age. Switching a summary's shape writes its list long
  /// after the to-dos were first stored, and a list that then trails them reads
  /// as an afterthought.
  static int inReadingOrder(Note a, Note b) {
    final byKind = a.kind.index.compareTo(b.kind.index);
    return byKind != 0 ? byKind : a.id.compareTo(b.id);
  }

  /// A summary's list and its to-dos are stored one item per line, so they can
  /// be rendered as a list without a second table or a JSON blob in a text
  /// column.
  List<String> get lines => body
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
}

/// A voice the archive recognizes.
///
/// **A suggestion, never truth** (`docs/eng/06-ported-logic.md` §5). The
/// distinction between a generated placeholder and a name a person chose is
/// carried by [isNamed], and the UI leans on it: `Recognized Voice 3` must
/// never look like something the app is confident about.
class Speaker {
  const Speaker({
    required this.id,
    required this.uuid,
    required this.displayName,
    required this.isSelf,
    required this.updateCount,
    required this.embeddingModelId,
  });

  factory Speaker.fromRow(SpeakerRow row) => Speaker(
    id: row.id,
    uuid: row.uuid,
    displayName: row.displayName,
    isSelf: row.isSelf,
    updateCount: row.updateCount,
    embeddingModelId: row.embeddingModelId,
  );

  final int id;
  final String uuid;
  final String? displayName;
  final bool isSelf;
  final int updateCount;
  final String embeddingModelId;

  /// True when a person chose this name, rather than the resolver numbering it.
  bool get isNamed => isChosenName(displayName);

  /// Whether a person has answered for this voice, by naming it or by saying it
  /// is their own. Nothing the app works out by itself takes it away.
  bool get isVouchedFor => isNamed || isSelf;

  /// The rule behind [isNamed], for code that has a name and no [Speaker].
  static bool isChosenName(String? name) =>
      name != null && !_generatedName.hasMatch(name);

  /// What a new voice is called until a person names it: one past the highest
  /// number in [names], which is every speaker's.
  ///
  /// Not a count of them. After two voices are merged a count gives the next
  /// one a number that is already on somebody.
  static String nextGeneratedName(Iterable<String?> names) {
    var highest = 0;
    for (final name in names) {
      final digits = _generatedName.firstMatch(name ?? '')?.group(1);
      final number = digits == null ? null : int.tryParse(digits);
      if (number != null && number > highest) highest = number;
    }
    return 'Recognized Voice ${highest + 1}';
  }

  static final RegExp _generatedName = RegExp(r'^Recognized Voice (\d+)$');

  /// What to show. Never null — an unnamed speaker still has to be referred to.
  String get label => displayName ?? 'Unknown speaker';
}

/// An accumulated view of one recurring subject across the archive.
///
/// Phase 5 generates these. Phase 4 reads them, because the agent's `read_file`
/// and `list_dir` walk `/wiki/<section>/<slug>.md` and have to be able to
/// traverse an empty section without it being special-cased out of the
/// namespace.
///
/// [isStale] is the field that earns its keep: [sourceWatermark] is the newest
/// recording folded into [body], so an entry that trails the archive can say so
/// instead of presenting last month's summary as current.
class WikiEntry {
  const WikiEntry({
    required this.id,
    required this.uuid,
    required this.kind,
    required this.canonicalName,
    required this.slug,
    required this.summary,
    required this.body,
    required this.speakerId,
    required this.autoGenerated,
    required this.generatedBy,
    required this.sourceWatermark,
    required this.updatedAt,
  });

  factory WikiEntry.fromRow(WikiEntryRow row) => WikiEntry(
    id: row.id,
    uuid: row.uuid,
    kind: row.kind,
    canonicalName: row.canonicalName,
    slug: row.slug,
    summary: row.summary,
    body: row.body,
    speakerId: row.speakerId,
    autoGenerated: row.autoGenerated,
    generatedBy: row.generatedBy,
    sourceWatermark: row.sourceWatermark,
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );

  final int id;
  final String uuid;
  final WikiKind kind;
  final String canonicalName;
  final String slug;
  final String? summary;
  final String body;
  final int? speakerId;
  final bool autoGenerated;
  final String? generatedBy;
  final int? sourceWatermark;
  final DateTime updatedAt;

  bool get isGenerated => generatedBy != null;

  /// True when the archive has grown past what this entry was written from.
  bool isStale(int newestRecordingId) =>
      sourceWatermark == null || sourceWatermark! < newestRecordingId;
}

/// An entry with the other names it answers to. Its own name may be among them.
typedef EntryWithAliases = ({WikiEntry entry, List<String> aliases});

/// One place an entry was mentioned — a backlink, with its evidence.
///
/// The excerpt is stored on the link rather than read back through the segment
/// at display time. It costs a little duplication and buys two things: the
/// Index entry page renders from one indexed query instead of a join per row,
/// and a mention survives its segment being re-cleaned underneath it, so the
/// quote the user sees is the quote the indexer actually read.
class WikiMention {
  const WikiMention({
    required this.entryId,
    required this.recordingId,
    required this.recordingTitle,
    required this.segmentId,
    required this.startMs,
    required this.excerpt,
    required this.occurredAt,
    required this.relevance,
  });

  final int entryId;
  final int? recordingId;
  final String recordingTitle;
  final int? segmentId;

  /// Offset into the recording, for a citation that opens the transcript at the
  /// moment. Null when the link is to the recording as a whole.
  final int? startMs;

  final String excerpt;

  /// Wall-clock time of the mention: the recording's start plus [startMs].
  /// Denormalized onto `wiki_links` so "first 3 Mar" and the 50-most-recent cap
  /// are one indexed sort rather than a join sorted on a joined column.
  final DateTime occurredAt;

  final double relevance;
}

/// A term the recognizer keeps getting wrong, and what it should have been.
class Correction {
  const Correction({
    required this.wrong,
    required this.right,
    this.hitCount = 0,
  });

  factory Correction.fromRow(CorrectionRow row) =>
      Correction(wrong: row.wrong, right: row.right, hitCount: row.hitCount);

  /// Normalized. Empty means "preserve this spelling" rather than "replace
  /// this misheard form".
  final String wrong;

  /// The intended term, casing included.
  final String right;

  final int hitCount;

  bool get isPreferredSpelling => wrong.isEmpty;
}

/// A correction that was removed, held so Undo can put it back as it was.
class CorrectionSnapshot {
  const CorrectionSnapshot(this.row);

  final CorrectionRow row;
}

/// A segment on its way into the database, before it has an id.
class NewSegment {
  const NewSegment({
    required this.idx,
    required this.start,
    required this.end,
    required this.text,
    this.confidence,
    this.isGap = false,
    this.source = SegmentSource.offline,
  });

  final int idx;
  final Duration start;
  final Duration end;
  final String text;
  final double? confidence;
  final bool isGap;
  final SegmentSource source;
}
