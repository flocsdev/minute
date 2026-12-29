import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart' show WikiKind;
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/features/index/entity_extractor.dart';
import 'package:minute/features/index/extraction_prompt.dart';

/// A scripted model. Replies are consumed in order; when they run out it
/// returns nothing, which is what a model with no subjects to report looks like.
class ScriptedCompleter {
  ScriptedCompleter(this.replies);

  final List<String> replies;
  final List<String> prompts = [];
  int _index = 0;

  Future<String> call(String chunk, {int maxTokens = 384}) async {
    prompts.add(chunk);
    return _index < replies.length ? replies[_index++] : '';
  }
}

ExtractionSegment segment(
  int idx,
  String text, {
  int? speakerId,
  String? speakerName,
}) => ExtractionSegment(
  id: idx + 1,
  idx: idx,
  startMs: idx * 2000,
  text: text,
  speakerId: speakerId,
  speakerName: speakerName,
);

ExtractionInput inputWith(
  List<ExtractionSegment> segments, {
  String summary = '',
}) => ExtractionInput(
  recordingId: 7,
  title: 'Platform sync',
  startedAt: DateTime(2026, 3, 7),
  segments: segments,
  summaryText: summary,
);

void main() {
  test('drops a name the model invented', () async {
    // The hallucination guard, and the reason this class is worth testing at
    // all. A small model completes "Maya" to a plausible full name that was
    // never said; the schema cannot catch it, because an invented name is
    // perfectly well-formed.
    final model = ScriptedCompleter([
      'person\tMaya\tOwns the sign-off.\n'
      'person\tDevrim Şahin\tRuns compliance.\n',
    ]);
    final extractor = EntityExtractor(complete: model.call);

    final candidates = await extractor.extract(
      inputWith([segment(0, 'Maya owns the sign-off on this.')]),
    );

    expect(candidates.map((c) => c.surfaceName), ['Maya']);
  });

  test('a named speaker becomes a candidate even when the model says nothing',
      () async {
    // Speaker attributions cost no tokens and are facts rather than guesses,
    // so they must not depend on the model producing anything. This is also
    // what `IndexService.relinkOnly` leans on for the 4 GB tier, where the
    // model never loads — there it calls this path and skips `complete`
    // entirely.
    final model = ScriptedCompleter([]);
    final extractor = EntityExtractor(complete: model.call);

    final candidates = await extractor.extract(
      ExtractionInput(
        recordingId: 7,
        title: 'Standup',
        startedAt: DateTime(2026, 3, 7),
        segments: [
          segment(0, 'Shipping Friday.', speakerId: 3, speakerName: 'Maya'),
        ],
      ),
    );

    expect(candidates, hasLength(1));
    expect(candidates.single.kind, WikiKind.person);
    expect(candidates.single.surfaceName, 'Maya');
    expect(candidates.single.speakerId, 3);
  });

  test('an unnamed voice contributes nothing', () async {
    // A `Recognized Voice 3` placeholder is not a person. Enrolling one as an
    // index entry is how the archive invents people (risk 7).
    final extractor = EntityExtractor(complete: ScriptedCompleter([]).call);
    final candidates = await extractor.extract(
      inputWith([segment(0, 'Shipping Friday.', speakerId: 3)]),
    );
    expect(candidates, isEmpty);
  });

  test('merges the same subject across chunks and sums mentions', () async {
    final model = ScriptedCompleter([
      'topic\taudit\tCloses Thursday.\n',
      'topic\taudit\tNeeds two sign-offs.\n',
    ]);
    final extractor = EntityExtractor(complete: model.call, maxChunkChars: 120);

    final candidates = await extractor.extract(
      inputWith([
        segment(0, '${'x' * 90} audit'),
        segment(1, '${'y' * 90} audit'),
      ]),
    );

    expect(model.prompts, hasLength(2));
    expect(candidates, hasLength(1));
    expect(candidates.single.mentions, 2);
    expect(candidates.single.facts, [
      'Closes Thursday.',
      'Needs two sign-offs.',
    ]);
  });

  test('cites the segment the name was actually said in', () async {
    final model = ScriptedCompleter([
      'person\tMaya\tFlagged the rollout risk.\n',
    ]);
    final extractor = EntityExtractor(complete: model.call);

    final candidates = await extractor.extract(
      inputWith([
        segment(0, 'Lets start with the numbers.'),
        segment(1, 'Maya flagged the rollout risk.'),
      ]),
    );

    expect(candidates.single.segmentId, 2);
    expect(candidates.single.startMs, 2000);
    expect(candidates.single.excerpt, 'Maya flagged the rollout risk.');
  });

  test('a summary candidate links to the recording, not to a segment', () async {
    // A summary is not speech, so there is no utterance to open. A
    // recording-level link is the honest answer.
    final model = ScriptedCompleter([
      'project\tPlatform migration\tBlocked on the audit.\n',
    ]);
    final extractor = EntityExtractor(complete: model.call);

    final candidates = await extractor.extract(
      inputWith(
        [segment(0, 'Anyway, thats all from me.')],
        summary: 'Platform migration is blocked on the audit.',
      ),
    );

    final entry = candidates.singleWhere((c) => c.kind == WikiKind.project);
    expect(entry.segmentId, isNull);
    expect(entry.recordingId, 7);
  });

  test('relevance saturates rather than growing without bound', () async {
    final model = ScriptedCompleter(
      List.filled(8, 'topic\taudit\tMentioned.\n'),
    );
    final extractor = EntityExtractor(complete: model.call, maxChunkChars: 120);

    final candidates = await extractor.extract(
      inputWith(List.generate(8, (i) => segment(i, '${'z' * 90} audit'))),
    );

    expect(candidates.single.mentions, greaterThan(5));
    expect(candidates.single.relevance, 1.0);
  });

  test('a model that says nothing is not an error', () async {
    final extractor = EntityExtractor(complete: ScriptedCompleter(['']).call);
    final candidates = await extractor.extract(
      inputWith([segment(0, 'Right, see you Thursday.')]),
    );
    expect(candidates, isEmpty);
  });

  test('an excerpt too long for the window is read in halves', () async {
    final prompts = <String>[];
    final extractor = EntityExtractor(
      complete: (chunk, {int maxTokens = 384}) async {
        prompts.add(chunk);
        if ('segment'.allMatches(chunk).length > 1) {
          throw const LlmInputTooLong();
        }
        return 'topic\taudit\tMentioned.\n';
      },
    );

    final candidates = await extractor.extract(
      inputWith([
        for (var i = 0; i < 3; i++) segment(i, 'segment $i about the audit'),
      ]),
    );

    // All three were read once each, in order, and none was dropped.
    expect(candidates.single.mentions, 3);
    expect(candidates.single.segmentId, 1);
    expect(extractor.lastCallCount, 3);
  });

  test('an utterance too long by itself is skipped, not fatal', () async {
    final extractor = EntityExtractor(
      complete: (chunk, {int maxTokens = 384}) async => chunk.contains('dense')
          ? throw const LlmInputTooLong()
          : 'topic\taudit\tMentioned.\n',
      maxChunkChars: 10,
    );

    final candidates = await extractor.extract(
      inputWith([
        segment(0, 'dense dense dense'),
        for (var i = 1; i < 4; i++) segment(i, 'the audit, part $i'),
      ]),
    );

    expect(candidates.map((c) => c.surfaceName), ['audit']);
  });
}
