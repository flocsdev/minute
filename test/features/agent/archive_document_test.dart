import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/library/recording.dart';

/// The line-numbering contract, tested without a database.
///
/// Everything downstream trusts this: `grep` prints `path:line`, `read_file`
/// prints the same line at the same number, and the Ask screen turns that pair
/// into a tap that jumps to a timestamp. If the numbering drifts, the citation
/// becomes a confident falsehood — which is the worst failure available to a
/// product whose claim is an honest record.
void main() {
  final path = parseArchivePath('/recordings/2026-07-21/platform-sync.md');

  Recording recording({String title = 'Platform sync'}) => Recording(
    id: 7,
    uuid: 'rec-7',
    title: title,
    startedAt: DateTime(2026, 7, 21, 10, 30),
    endedAt: DateTime(2026, 7, 21, 11, 12),
    duration: const Duration(minutes: 42),
    kind: RecordingKind.meeting,
    audioPath: null,
    audioRetained: false,
    asrModelId: 'sensevoice-small-int8-2025-09-09',
    effectiveSampleRate: 16000,
    state: RecordingLifecycle.ready,
    errorMessage: null,
  );

  TranscriptSegment segment(
    int idx,
    String text, {
    int? speakerId,
    bool isGap = false,
    String? cleaned,
  }) => TranscriptSegment(
    id: 100 + idx,
    recordingId: 7,
    idx: idx,
    start: Duration(seconds: idx * 5),
    end: Duration(seconds: idx * 5 + 4),
    text: text,
    cleanedText: cleaned,
    confidence: null,
    isGap: isGap,
    source: SegmentSource.offline,
    speakerId: speakerId,
  );

  Note note({
    NoteKind kind = NoteKind.summary,
    String body = 'The audit closes Thursday.',
    String? generatedBy,
    String? generatedOn,
  }) => Note(
    id: 1,
    uuid: 'note-1',
    recordingId: 7,
    title: 'Platform sync',
    body: body,
    kind: kind,
    generatedBy: generatedBy,
    generatedOn: generatedOn,
    generatedAt: null,
    updatedAt: DateTime(2026, 7, 21),
  );

  group('a citation leads to', () {
    // 1 title, 2 facts, 3-4 summary, 5-6 to-dos, 7 transcript, 8-11 the talk.
    final document = renderRecordingDocument(
      path: path,
      recording: recording(),
      notes: [
        note(),
        note(kind: NoteKind.actionItems, body: 'Book the plumber'),
      ],
      segments: [
        segment(0, 'We cannot ship yet.'),
        segment(1, 'Agreed.'),
        segment(2, '', isGap: true),
        segment(3, 'Where were we?'),
      ],
    );
    DocumentPlace at(int line) => document.placeOf(line);

    test('what was said on the line', () {
      expect(at(8).said?.segmentId, 100);
      expect(at(9).said?.segmentId, 101);
      expect(at(9).said?.startMs, 5000);
      expect(at(9).note, isNull);
    });

    test('the note the line is in, its heading included', () {
      expect([at(3).note, at(4).note], everyElement(NoteKind.summary));
      expect([at(5).note, at(6).note], everyElement(NoteKind.actionItems));
      expect(at(4).said, isNull);
    });

    test('what follows, from the heading or an interruption', () {
      expect(at(7).said?.segmentId, 100);
      expect(at(10).said?.segmentId, 103);
    });

    test('the recording alone, from its title and from nowhere', () {
      for (final line in [1, 2, 0, -1, 12, 4000]) {
        expect(at(line), (said: null, note: null), reason: 'line $line');
      }
    });

    test('what was being said at a moment', () {
      int? during(int seconds) =>
          document.placeAt(Duration(seconds: seconds)).said?.segmentId;
      expect(during(0), 100);
      expect(during(5), 101);
      expect(during(9), 101);
      expect(during(900), 103);
    });

    test('nothing said, in a transcript that is empty', () {
      final empty = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: const [],
      );
      expect(empty.placeOf(3), (said: null, note: null));
      expect(empty.placeAt(Duration.zero), (said: null, note: null));
    });
  });

  group('a recording renders', () {
    test('numbers run 1..n with no gaps and no blank lines', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note()],
        segments: [segment(0, 'We cannot ship yet.'), segment(1, 'Agreed.')],
      );

      expect(
        [for (final line in document.lines) line.number],
        List.generate(document.lineCount, (i) => i + 1),
      );
      // No blank lines at all. One spends tokens saying nothing, and it shifts
      // every number below it — a stray trailing newline in a summary would
      // move every transcript citation in the file by one.
      expect(
        document.lines.where((l) => l.text.trim().isEmpty),
        isEmpty,
        reason: 'the agent document is dense by design',
      );
    });

    test('the title leads and the transcript is headed', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: [segment(0, 'We cannot ship yet.')],
      );

      expect(document.line(1)!.text, '# Platform sync');
      expect(document.line(2)!.text, contains('42 min'));
      expect(document.line(2)!.text, contains('sensevoice-small-int8'));
      expect(document.line(3)!.text, '## Transcript');
    });

    test('the summary sits above the transcript', () {
      // read_file's first page should reach the densest answer in the file
      // without the model paying an iteration to page forward.
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note(generatedBy: 'qwen3-4b-instruct-2507-q4-k-m')],
        segments: [segment(0, 'We cannot ship yet.')],
      );

      final summaryLine = document.lines.indexWhere(
        (l) => l.text.startsWith('## Summary'),
      );
      final transcriptLine = document.lines.indexWhere(
        (l) => l.text == '## Transcript',
      );
      expect(summaryLine, lessThan(transcriptLine));
    });

    test('a generated note declares who wrote it', () {
      // Provenance survives into what the model reads, so an answer sourced
      // from a machine summary can be distinguished from one sourced from
      // speech (decision G3).
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note(generatedBy: 'qwen3-4b-instruct-2507-q4-k-m')],
        segments: const [],
      );

      expect(
        document.lines.map((l) => l.text).join('\n'),
        contains('generated on device by qwen3-4b-instruct-2507-q4-k-m'),
      );
    });

    test('and where, when that was not this device', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note(generatedBy: 'gpt-5.1', generatedOn: 'OpenAI')],
        segments: const [],
      );
      final text = document.lines.map((l) => l.text).join('\n');
      expect(text, contains('(generated by gpt-5.1 on OpenAI)'));
      expect(text, isNot(contains('on device')));
    });

    test("a hand-written note is headed as the person's own", () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note(kind: NoteKind.userNote, body: 'Ask again Thursday.')],
        segments: const [],
      );

      final lines = [for (final line in document.lines) line.text];
      expect(lines, contains(startsWith("## The user's own note")));
      expect(lines, contains('Ask again Thursday.'));
    });

    test('a hand-written note claims no author', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note(kind: NoteKind.userNote)],
        segments: const [],
      );

      expect(
        document.lines.map((l) => l.text).join('\n'),
        isNot(contains('generated on device')),
      );
    });

    test('an utterance carries its timecode and speaker', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: [segment(2, 'We cannot ship yet.', speakerId: 3)],
        speakerNames: const {3: 'Maya'},
      );

      final line = document.lines.last;
      expect(line.text, startsWith('00:00:10'));
      expect(line.text, contains('Maya: We cannot ship yet.'));
    });

    test('an unattributed utterance is not given a guessed name', () {
      // Null attribution is a real answer, not a missing one. Filling it in
      // would put words in someone's mouth.
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: [segment(0, 'We cannot ship yet.')],
      );

      expect(document.lines.last.text, endsWith('We cannot ship yet.'));
      expect(document.lines.last.text, isNot(contains(':  ')));
    });

    test('a speaker id with no known name renders unattributed', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: [segment(0, 'We cannot ship yet.', speakerId: 99)],
        speakerNames: const {3: 'Maya'},
      );

      expect(document.lines.last.text, isNot(contains('99')));
    });

    test('cleaned text is what the model sees', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: [
          segment(0, 'um we we cannot ordit', cleaned: 'We cannot audit.'),
        ],
      );

      expect(document.lines.last.text, contains('We cannot audit.'));
      expect(document.lines.last.text, isNot(contains('ordit')));
    });

    test('a gap is rendered as content, never as a silent splice', () {
      // A transcript that joins two sides of a two-minute hole reads as
      // continuous, and the model would draw conclusions across it.
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: [
          segment(0, 'Before the call.'),
          const TranscriptSegment(
            id: 200,
            recordingId: 7,
            idx: 1,
            start: Duration(seconds: 5),
            end: Duration(seconds: 95),
            text: '',
            cleanedText: null,
            confidence: null,
            isGap: true,
            source: SegmentSource.offline,
          ),
          segment(2, 'After the call.'),
        ],
      );

      final gapLine = document.lines.firstWhere(
        (l) => l.text.contains('interrupted'),
      );
      expect(gapLine.text, contains('1 min'));
      // And it is addressable — jumping to a gap is a meaningful thing to do.
      expect(gapLine.anchor, isA<SegmentAnchor>());
    });

    test('an empty transcript says so rather than ending abruptly', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: const [],
      );

      expect(document.lines.last.text, '(no transcript yet)');
    });

    test('a note body with blank lines does not shift the numbering', () {
      // The regression this guards: a trailing newline or a double-spaced
      // summary silently moving every transcript citation below it.
      final tight = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note(body: 'One.\nTwo.')],
        segments: [segment(0, 'Utterance.')],
      );
      final loose = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note(body: '\n\nOne.\n\n\nTwo.\n\n')],
        segments: [segment(0, 'Utterance.')],
      );

      expect(loose.lineCount, tight.lineCount);
      expect(
        loose.lines.last.anchor,
        tight.lines.last.anchor,
        reason: 'the utterance must land on the same line either way',
      );
    });
  });

  group('anchors', () {
    test('an utterance anchors to its own timestamp, not the recording', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: [segment(0, 'First.'), segment(3, 'Fourth.')],
      );

      final anchor = document.lines.last.anchor! as SegmentAnchor;
      expect(anchor.recordingId, 7);
      expect(anchor.segmentId, 103);
      expect(anchor.startMs, const Duration(seconds: 15).inMilliseconds);
    });

    test('headers and summary lines anchor to the recording only', () {
      final document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: [note()],
        segments: const [],
      );

      expect(document.line(1)!.anchor, const RecordingAnchor(7));
    });
  });

  group('window', () {
    late ArchiveDocument document;

    setUp(() {
      document = renderRecordingDocument(
        path: path,
        recording: recording(),
        notes: const [],
        segments: [for (var i = 0; i < 10; i++) segment(i, 'Line $i.')],
      );
    });

    test('gives two lines either side', () {
      final window = document.window(6);
      expect([for (final l in window) l.number], [4, 5, 6, 7, 8]);
    });

    test('clamps at the start rather than inventing negative lines', () {
      // A `path:-1:` in output the model is told to trust would be worse than
      // a short context block.
      final window = document.window(1);
      expect([for (final l in window) l.number], [1, 2, 3]);
    });

    test('clamps at the end', () {
      final window = document.window(document.lineCount);
      expect(window.last.number, document.lineCount);
      expect(window, hasLength(3));
    });

    test('out-of-range line numbers return null rather than throwing', () {
      expect(document.line(0), isNull);
      expect(document.line(-5), isNull);
      expect(document.line(document.lineCount + 1), isNull);
    });
  });

  group('a note renders standalone', () {
    test('with its origin and provenance', () {
      final document = renderNoteDocument(
        path: parseArchivePath('/notes/platform-sync-summary.md'),
        note: note(generatedBy: 'qwen3-1.7b'),
        recordingTitle: 'Platform sync',
      );

      expect(document.line(1)!.text, '# Platform sync');
      expect(document.line(2)!.text, contains('From Platform sync'));
      expect(document.line(2)!.text, contains('Summary'));
      expect(document.line(2)!.text, contains('generated on device by qwen3-1.7b'));
    });

    test('an archive-level note says so instead of naming a recording', () {
      final document = renderNoteDocument(
        path: parseArchivePath('/notes/standing-agenda.md'),
        note: Note(
          id: 2,
          uuid: 'note-2',
          recordingId: null,
          title: 'Standing agenda',
          body: 'Weekly items.',
          kind: NoteKind.userNote,
          generatedBy: null,
          generatedAt: null,
          updatedAt: DateTime(2026, 7, 21),
        ),
      );

      expect(document.line(2)!.text, contains('Archive note'));
      expect(document.lines.every((l) => l.anchor == null), isTrue);
    });
  });

  group('a wiki entry renders', () {
    WikiEntry entry({String body = '', String? summary}) => WikiEntry(
      id: 5,
      uuid: 'wiki-5',
      kind: WikiKind.project,
      canonicalName: 'Platform migration',
      slug: 'platform-migration',
      summary: summary,
      body: body,
      speakerId: null,
      autoGenerated: true,
      generatedBy: null,
      sourceWatermark: null,
      updatedAt: DateTime(2026, 7, 21),
    );

    test('with its kind label', () {
      final document = renderWikiDocument(
        path: parseArchivePath('/wiki/projects/platform-migration.md'),
        entry: entry(body: 'Blocked on the Q3 audit.'),
      );

      expect(document.line(1)!.text, '# Platform migration');
      expect(document.line(2)!.text, startsWith('Project'));
      expect(document.lines.last.text, 'Blocked on the Q3 audit.');
    });

    test('an empty entry says it is empty rather than rendering nothing', () {
      // An empty result reads to a model as an error worth retrying. Saying
      // the entry exists and has no notes closes that loop.
      final document = renderWikiDocument(
        path: parseArchivePath('/wiki/people/maya-okonkwo.md'),
        entry: entry(),
      );

      expect(document.lines.last.text, contains('no notes recorded'));
    });

    test('the summary appears above the body', () {
      final document = renderWikiDocument(
        path: parseArchivePath('/wiki/projects/platform-migration.md'),
        entry: entry(summary: 'The Q3 platform work.', body: 'Long form.'),
      );

      expect(document.line(3)!.text, 'The Q3 platform work.');
      expect(document.line(4)!.text, 'Long form.');
    });
  });
}
