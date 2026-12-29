/// What the semantic eval embeds, defined once for the generator and the eval.
///
/// The passage cutter and the document prompt are both choices the eval exists
/// to make, so each is a variant here rather than a constant: three passage
/// sizes, each with and without the recording title in the prompt's title
/// slot. The generator embeds every variant; the eval scores every variant;
/// the shipping defaults in `passages.dart` and the catalog are whichever one
/// won (`docs/eng/11-semantic-search-plan.md` §2, step 1).
library;

import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/search/passages.dart';

import 'corpus.dart';
import 'haystack.dart';
import 'questions.dart';
import 'retrieval_questions.dart';

/// The model the committed fixture belongs to.
const ModelSpec evalEmbeddingModel = embeddingGemma300mQ8;

EmbeddingFormat get evalFormat => evalEmbeddingModel.embeddingFormat!;

/// One way of turning the archive into embedded text.
class DocumentVariant {
  const DocumentVariant(this.name, this.tuning, {required this.titled});

  final String name;
  final PassageTuning tuning;

  /// Whether the recording title fills the prompt's title slot.
  final bool titled;

  @override
  String toString() => name;
}

const List<DocumentVariant> documentVariants = [
  DocumentVariant(
    'short',
    PassageTuning(
      targetChars: 250,
      maxChars: 450,
      maxDuration: Duration(seconds: 30),
    ),
    titled: false,
  ),
  DocumentVariant(
    'short+title',
    PassageTuning(
      targetChars: 250,
      maxChars: 450,
      maxDuration: Duration(seconds: 30),
    ),
    titled: true,
  ),
  DocumentVariant(
    'medium',
    PassageTuning(
      targetChars: 400,
      maxChars: 700,
      maxDuration: Duration(seconds: 45),
    ),
    titled: false,
  ),
  DocumentVariant(
    'medium+title',
    PassageTuning(
      targetChars: 400,
      maxChars: 700,
      maxDuration: Duration(seconds: 45),
    ),
    titled: true,
  ),
  DocumentVariant(
    'long',
    PassageTuning(
      targetChars: 700,
      maxChars: 1000,
      maxDuration: Duration(seconds: 60),
    ),
    titled: false,
  ),
  DocumentVariant(
    'long+title',
    PassageTuning(
      targetChars: 700,
      maxChars: 1000,
      maxDuration: Duration(seconds: 60),
    ),
    titled: true,
  ),
];

/// A passage with the exact string that is embedded for it.
class EmbeddedPassage {
  const EmbeddedPassage(this.passage, this.text);

  final Passage passage;
  final String text;
}

/// Every passage of every recording in [db], as [variant] cuts and prompts it.
Future<List<EmbeddedPassage>> archivePassages(
  AppDatabase db,
  DocumentVariant variant,
) async {
  final library = DriftRecordingRepository(db);
  final rows = await db.select(db.recordings).get();
  final out = <EmbeddedPassage>[];
  for (final row in rows) {
    final passages = passagesFor(
      recordingId: row.id,
      segments: await library.segmentsOf(row.id),
      notes: await library.notesOf(row.id),
      tuning: variant.tuning,
    );
    for (final passage in passages) {
      out.add(
        EmbeddedPassage(
          passage,
          evalFormat.document(
            passage.body,
            title: variant.titled ? row.title : null,
          ),
        ),
      );
    }
  }
  return out;
}

/// Everything the semantic eval seeds on top of the corpus.
///
/// Not part of [haystack] itself: the device benchmark builds its hour of
/// transcript from that list, and its numbers should stay comparable.
final List<CorpusRecording> semanticHaystack = [
  ...haystack,
  ...moreMultilingual,
];

/// The questions the semantic eval began with. Reported on their own as well,
/// so results from before `retrieval_questions.dart` existed stay comparable.
const List<EvalQuestion> originalSemanticQuestions = [
  ...evalQuestions,
  ...multilingualQuestions,
];

/// Every question the semantic eval asks: thirty paraphrase, thirty multi-hop,
/// twenty lexical, twenty across languages and twenty within another language,
/// plus the original strata that have no passage to find.
const List<EvalQuestion> semanticEvalQuestions = [
  ...originalSemanticQuestions,
  ...moreRetrievalQuestions,
];

/// Every query string the eval embeds.
List<String> get evalQueryTexts => [
  for (final question in semanticEvalQuestions)
    evalFormat.query(question.question),
];

/// Fixed sentences for the correctness check against the reference
/// implementation (`tool/embedding_reference.py`). Five are not English.
const List<String> referenceSentences = [
  'we settled on the twenty third for the compliance review',
  'the rehearsal ran clean until the rollback step',
  'I am confirming the window with the vendor today',
  'the build machines fill up with cached layers',
  'nobody found the import option inside the overflow menu',
  'pause the painter when the app goes to the background',
  'the user deletes, we never do, that is the promise',
  'eight charts on one screen and I cannot tell which one matters',
  'what date did the team agree for the audit',
  'is anything blocking the release',
  'who is responsible for the supplier sign-off',
  'did the practice run go well',
  'the office move is stuck until the landlord countersigns the lease',
  'German labels run about a third longer, the buttons will wrap',
  'a transcript that is still being written looks finished',
  'der Umzug des Lagers nach Leipzig ist auf den zwölften Mai verschoben',
  'el stand de la feria de Valencia todavía no tiene electricidad',
  'a csapatépítő idén Balatonfüreden lesz',
  '会议决定把发布推迟到下个月',
  'リハーサルはロールバックの手順で二回失敗した',
];

/// [referenceSentences] as documents, the way the reference script embeds them.
List<String> get referenceTexts => [
  for (final sentence in referenceSentences) evalFormat.document(sentence),
];

/// Recordings the generator and the eval seed.
List<String> get evalSpeakers => haystackSpeakers;

/// Every corpus recording's title, for tests that check the titled variants.
Map<int, String> titlesById(List<RecordingRow> rows) => {
  for (final row in rows) row.id: row.title,
};

/// The notes and segments of one recording, for building a passage index.
Future<(List<TranscriptSegment>, List<Note>)> contentOf(
  AppDatabase db,
  int recordingId,
) async {
  final library = DriftRecordingRepository(db);
  return (
    await library.segmentsOf(recordingId),
    await library.notesOf(recordingId),
  );
}
