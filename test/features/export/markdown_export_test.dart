/// What an exported file says.
///
/// Pure string assertions — no file system, which is the whole reason the
/// renderer is split from `export_service.dart`. The cases that matter are the
/// ones a fixture is deliberately built to break: a non-ASCII name, a
/// single-word title, an interruption, and a machine-written note.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/export/markdown_export.dart';
import 'package:minute/features/library/recording.dart';

Recording recordingOf({
  String title = 'Platform sync',
  DateTime? startedAt,
  Duration duration = const Duration(minutes: 42),
}) => Recording(
  id: 1,
  uuid: 'r1',
  title: title,
  startedAt: startedAt ?? DateTime(2026, 3, 3, 14, 30),
  endedAt: null,
  duration: duration,
  kind: RecordingKind.meeting,
  audioPath: null,
  audioRetained: false,
  asrModelId: 'sensevoice-small-int8-2025-09-09',
  effectiveSampleRate: 16000,
  state: RecordingLifecycle.ready,
  errorMessage: null,
);

TranscriptSegment segmentOf({
  int idx = 0,
  String text = 'The audit closes Thursday.',
  int? speakerId,
  bool isGap = false,
  Duration start = Duration.zero,
  Duration end = const Duration(seconds: 3),
}) => TranscriptSegment(
  id: idx + 1,
  recordingId: 1,
  idx: idx,
  start: start,
  end: end,
  text: text,
  cleanedText: null,
  confidence: null,
  isGap: isGap,
  source: SegmentSource.offline,
  speakerId: speakerId,
);

Speaker speakerOf(int id, String? name) => Speaker(
  id: id,
  uuid: 's$id',
  displayName: name,
  isSelf: false,
  updateCount: 1,
  embeddingModelId: 'cam++',
);

void main() {
  group('renderRecordingMarkdown', () {
    test('leads with front matter a reader can orient by', () {
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: [segmentOf()],
        notes: const [],
      );

      expect(markdown, startsWith('# Platform sync\n'));
      expect(markdown, contains('- Recorded: 2026-03-03T14:30:00.000'));
      expect(markdown, contains('- Duration: 42 min'));
      expect(markdown, contains('- Transcribed by: sensevoice'));
    });

    test('names the speakers it can, in the order first heard', () {
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: [
          segmentOf(idx: 0, speakerId: 2),
          segmentOf(idx: 1, speakerId: 1),
          segmentOf(idx: 2, speakerId: 2),
        ],
        notes: const [],
        speakers: {
          1: speakerOf(1, 'Maya Okonkwo'),
          2: speakerOf(2, 'Amaranta Villalobos-戸田'),
        },
      );

      expect(
        markdown,
        contains('- Speakers: Amaranta Villalobos-戸田, Maya Okonkwo'),
      );
    });

    test('an unnamed voice is not invented into the front matter', () {
      // `Recognized Voice 3` is a clustering guess. A file that lists it as a
      // participant is asserting something the archive does not know.
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: [segmentOf(speakerId: 3)],
        notes: const [],
        speakers: {3: speakerOf(3, 'Recognized Voice 3')},
      );

      expect(markdown, isNot(contains('- Speakers:')));
      expect(markdown, isNot(contains('Recognized Voice 3')));
    });

    test('attributes a line only when a person named the voice', () {
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: [
          segmentOf(idx: 0, text: 'Named line.', speakerId: 1),
          segmentOf(idx: 1, text: 'Unnamed line.', speakerId: 3),
        ],
        notes: const [],
        speakers: {
          1: speakerOf(1, 'Maya Okonkwo'),
          3: speakerOf(3, 'Recognized Voice 3'),
        },
      );

      expect(markdown, contains('**Maya Okonkwo** Named line.'));
      expect(markdown, contains('Unnamed line.'));
      expect(markdown, isNot(contains('** Unnamed line.')));
    });

    test('renders an interruption with its length, never a silent splice', () {
      // A transcript that closes over a two-minute hole reads as continuous,
      // and whoever reads it later — including a model — will bridge it.
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: [
          segmentOf(idx: 0, text: 'Before the call.'),
          segmentOf(
            idx: 1,
            isGap: true,
            text: '',
            start: const Duration(seconds: 3),
            end: const Duration(seconds: 127),
          ),
          segmentOf(idx: 2, text: 'After the call.'),
        ],
        notes: const [],
      );

      expect(markdown, contains('⟨ interrupted — 2 min ⟩'));
      final gapAt = markdown.indexOf('interrupted');
      expect(markdown.indexOf('Before the call.'), lessThan(gapAt));
      expect(markdown.indexOf('After the call.'), greaterThan(gapAt));
    });

    test('keeps a machine-written note marked as one', () {
      // Provenance survives the export. A file that loses the difference
      // between a summary a model wrote and one a person did launders it.
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: [segmentOf()],
        notes: [
          Note(
            id: 1,
            recordingId: 1,
            uuid: 'n1',
            title: 'Summary',
            body: 'The audit closes Thursday.',
            kind: NoteKind.summary,
            generatedBy: 'qwen3-1.7b-q4-k-m',
            generatedAt: DateTime(2026, 3, 3),
            updatedAt: DateTime(2026, 3, 3),
          ),
        ],
      );

      expect(markdown, contains('## Summary'));
      expect(
        markdown,
        contains('*Generated on device by qwen3-1.7b-q4-k-m.*'),
      );
    });

    test('one written online says where', () {
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: const [],
        notes: [
          Note(
            id: 1,
            recordingId: 1,
            uuid: 'n1',
            title: 'Summary',
            body: 'The audit closes Thursday.',
            kind: NoteKind.summary,
            generatedBy: 'gpt-5.1',
            generatedOn: 'OpenAI',
            generatedAt: DateTime(2026, 3, 3),
            updatedAt: DateTime(2026, 3, 3),
          ),
        ],
      );
      expect(markdown, contains('*Generated by gpt-5.1 on OpenAI.*'));
      expect(markdown, isNot(contains('on device')));
    });

    test("a summary's lists stay lists, under their own names", () {
      // Plain consecutive lines are one paragraph to a Markdown reader.
      Note list(int id, NoteKind kind, String title, String body) => Note(
        id: id,
        recordingId: 1,
        uuid: 'n$id',
        title: title,
        body: body,
        kind: kind,
        generatedBy: 'test-llm',
        generatedAt: DateTime(2026, 3, 3),
        updatedAt: DateTime(2026, 3, 3),
      );
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: const [],
        notes: [
          list(1, NoteKind.keyPoints, 'Decided', 'Move the pipe\nLay the floor'),
          list(2, NoteKind.actionItems, 'To do', 'Maya — measure'),
        ],
      );

      expect(markdown, contains('## Decided'));
      expect(markdown, contains('- Move the pipe\n- Lay the floor\n'));
      expect(markdown, contains('## To do'));
      expect(markdown, contains('- Maya — measure\n'));
    });

    test('a note a person wrote carries no generated mark', () {
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: const [],
        notes: [
          Note(
            id: 1,
            recordingId: 1,
            uuid: 'n1',
            title: 'My note',
            body: 'Chase the vendor.',
            kind: NoteKind.userNote,
            generatedBy: null,
            generatedAt: null,
            updatedAt: DateTime(2026, 3, 3),
          ),
        ],
      );

      expect(markdown, contains('## My note'));
      expect(markdown, isNot(contains('Generated on device')));
    });

    test('timecodes are full width, so the column stays a column', () {
      final markdown = renderRecordingMarkdown(
        recording: recordingOf(),
        segments: [
          segmentOf(idx: 0, start: Duration.zero),
          segmentOf(idx: 1, start: const Duration(hours: 1, minutes: 51)),
        ],
        notes: const [],
      );

      expect(markdown, contains('`00:00:00`'));
      expect(markdown, contains('`01:51:00`'));
    });
  });

  group('renderWikiMarkdown', () {
    WikiEntry entryOf({String? summary = 'Owns the platform rollout.'}) =>
        WikiEntry(
          id: 1,
          uuid: 'wiki-1',
          kind: WikiKind.person,
          canonicalName: 'Maya Okonkwo',
          slug: 'maya-okonkwo',
          summary: summary,
          body: '- Owns the rollout.',
          speakerId: null,
          autoGenerated: true,
          generatedBy: 'qwen3-1.7b-q4-k-m',
          sourceWatermark: 3,
          updatedAt: DateTime(2026, 7, 21),
        );

    test('carries the aliases and every source', () {
      final markdown = renderWikiMarkdown(
        entry: entryOf(),
        aliases: ['Maya', 'M.O.'],
        mentions: [
          WikiMention(
            entryId: 1,
            recordingId: 1,
            recordingTitle: 'Platform sync',
            segmentId: 1,
            startMs: 16000,
            excerpt: 'Maya flagged the rollout risk.',
            occurredAt: DateTime(2026, 3, 3),
            relevance: 0.6,
          ),
        ],
      );

      expect(markdown, startsWith('# Maya Okonkwo\n'));
      expect(markdown, contains('- Kind: person'));
      expect(markdown, contains('- Also known as: Maya, M.O.'));
      expect(markdown, contains('- Appears in: 1 minute'));
      expect(markdown, contains('## Mentioned in'));
      expect(markdown, contains('Maya flagged the rollout risk.'));
    });

    test('marks generated prose', () {
      expect(
        renderWikiMarkdown(entry: entryOf()),
        contains('*Generated on device by qwen3-1.7b-q4-k-m.*'),
      );
    });

    test('an entry with no prose still exports its identity', () {
      // The 4 GB tier's normal state.
      final markdown = renderWikiMarkdown(
        entry: entryOf(summary: null),
        aliases: ['M.O.'],
      );
      expect(markdown, contains('# Maya Okonkwo'));
      expect(markdown, contains('- Also known as: M.O.'));
    });
  });

  group('exportFileName', () {
    test('is dated and slugged', () {
      expect(
        exportFileName(recordingOf()),
        '2026-03-03-platform-sync.md',
      );
    });

    test('handles a single-word title', () {
      expect(exportFileName(recordingOf(title: 'Tuesday')), '2026-03-03-tuesday.md');
    });

    test('never produces a path separator or a leading dot', () {
      // This string becomes a real file name on a file system the app does not
      // control, so it is stripped harder than `slugify` strips a slug.
      final name = exportFileName(recordingOf(title: '../../etc/passwd'));
      expect(name, isNot(contains('/')));
      expect(name, isNot(contains('..')));
      expect(name, endsWith('.md'));
    });

    test('a title with no ASCII still yields a usable name', () {
      final name = exportFileName(recordingOf(title: '戸田さんとの1:1'));
      expect(name, endsWith('.md'));
      expect(name, isNot(contains(':')));
      expect(name.length, greaterThan('2026-03-03-'.length + 3));
    });

    test('caps a very long title', () {
      final name = exportFileName(
        recordingOf(title: 'Q3 audit ' * 40),
      );
      expect(name.length, lessThan(120));
      expect(name, endsWith('.md'));
    });
  });

  test('wikiExportFileName is unique per kind', () {
    WikiEntry of(WikiKind kind) => WikiEntry(
      id: 1,
      uuid: 'w',
      kind: kind,
      canonicalName: 'Atlas',
      slug: 'atlas',
      summary: null,
      body: '',
      speakerId: null,
      autoGenerated: true,
      generatedBy: null,
      sourceWatermark: null,
      updatedAt: DateTime(2026, 7, 21),
    );

    // A person and a project may share a slug — the unique index is
    // (kind, slug) — so the file name has to carry the kind too.
    expect(wikiExportFileName(of(WikiKind.person)), 'person-atlas.md');
    expect(wikiExportFileName(of(WikiKind.project)), 'project-atlas.md');
  });
}
