/// The archive in the store listing images. Everyone and everything in it is
/// invented, and every image shows the same few recordings and people.
library;

import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/agent/ui/ask_controller.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/todo/to_do.dart';

import '../../test/support/ask.dart' show archivePathOf;

/// The third Tuesday of July in the year the images are made in. A date in any
/// other year is shown with its year, and an image that says one looks old.
final DateTime _kitchenDay = () {
  final july = DateTime(DateTime.now().year, 7);
  return DateTime(july.year, 7, 15 + (DateTime.tuesday - july.weekday) % 7);
}();

DateTime _on(int daysBefore, int hour, int minute) => DateTime(
  _kitchenDay.year,
  _kitchenDay.month,
  _kitchenDay.day - daysBefore,
  hour,
  minute,
);

const _maya = 1;
const _devrim = 2;
const _ines = 3;
const _tomasz = 4;

/// By first name, as people name the voices of those they know.
final List<Speaker> speakers = [
  for (final (id, name) in const [
    (_maya, 'Maya'),
    (_devrim, 'Devrim'),
    (_ines, 'Ines'),
    (_tomasz, 'Tomasz'),
  ])
    Speaker(
      id: id,
      uuid: 'speaker-$id',
      displayName: name,
      isSelf: false,
      updateCount: 9,
      embeddingModelId: camPlusPlusZhEn.id,
    ),
];

/// Seconds of silence before a turn, who has it, and the words.
const List<(double, int, String)> _talk = [
  (
    2,
    _maya,
    'So the plan is to take the wall out first, before the new floor goes '
        'down. Is that still right?',
  ),
  (
    0.8,
    _devrim,
    'Yes. Otherwise we are cutting into finished boards. I would start in two '
        'weeks, on the Monday.',
  ),
  (
    1.2,
    _ines,
    'The wall is not load-bearing, I checked the drawings again. But there is '
        'a water pipe behind it.',
  ),
  (
    0.6,
    _tomasz,
    'That pipe has to move. Two days, if the old valve still closes.',
  ),
  (0.5, _maya, 'And if it does not?'),
  (
    0.9,
    _tomasz,
    'Then I need a third day, and the water is off for the whole house while I '
        'replace it.',
  ),
  (1.4, _maya, 'That is fine, as long as we know a week before.'),
  (0.5, _tomasz, 'I can test the valve on Thursday. Then you know.'),
  (
    7,
    _ines,
    'Can we talk about the window? I drew two versions, one wide one and two '
        'narrow ones.',
  ),
  (
    1.8,
    _maya,
    'The wide one, over the sink. We keep coming back to it, and I like how '
        'much of the garden you see.',
  ),
  (
    0.7,
    _devrim,
    'The wide one has an eight week lead time. It has to be ordered by Friday, '
        'or it comes after the plaster.',
  ),
  (0.6, _maya, 'Then order it. I will send you the measurements tonight.'),
  (
    0.9,
    _devrim,
    'Send me a photo of the sill as well, please. Last time the drawing and '
        'the wall did not agree.',
  ),
  (
    0.7,
    _ines,
    'I will correct the drawing once I have both. You get the new one on '
        'Wednesday.',
  ),
  (9, _maya, 'What about the sockets on that side?'),
  (
    1.1,
    _devrim,
    'The electrician comes after the pipe and before the plaster. I would put '
        'four above the worktop and two by the table.',
  ),
  (0.8, _maya, 'Could one of the two by the table be in the floor?'),
  (
    1.3,
    _ines,
    'It could, but then we decide where the table stands before the boards go '
        'down.',
  ),
  (0.6, _maya, 'By the window. I am sure about that one.'),
  (
    5,
    _tomasz,
    'One more thing. The radiator under the window has to go somewhere else if '
        'the sill comes down.',
  ),
  (0.8, _ines, 'Could it be underfloor heating in that corner instead?'),
  (
    1.6,
    _tomasz,
    'It could. It adds a day, and the floor comes up by two centimetres.',
  ),
  (
    0.7,
    _devrim,
    'Two centimetres I can take out of the screed. That is cheaper to do now '
        'than later.',
  ),
  (0.6, _maya, 'What does it cost, roughly?'),
  (
    1.9,
    _tomasz,
    'I will write it down for you, with and without. You have it by the '
        'weekend.',
  ),
  (
    1.2,
    _devrim,
    'And I need to know where the old cabinets go. The garage, or away?',
  ),
  (
    1,
    _maya,
    'The garage, until the new ones are in. My brother wants the tall one.',
  ),
  (0.9, _ines, 'Then we are done for today. Same time next week?'),
  (0.5, _maya, 'Same time next week. Thank you, all of you.'),
];

/// How fast people talk, in words a second. The times beside the lines have to
/// be ones the lines could have been said in.
const double _pace = 2.6;

/// The conversation in the kitchen.
final List<TranscriptSegment> kitchenTalk = () {
  final segments = <TranscriptSegment>[];
  var at = 0.0;
  for (final (index, (silence, speaker, words)) in _talk.indexed) {
    final start = at + silence;
    at = start + words.split(' ').length / _pace;
    segments.add(
      TranscriptSegment(
        id: index + 1,
        recordingId: 1,
        idx: index,
        start: _seconds(start),
        end: _seconds(at),
        text: words,
        cleanedText: null,
        confidence: null,
        isGap: false,
        source: SegmentSource.offline,
        speakerId: speaker,
      ),
    );
  }
  return segments;
}();

/// As much of it as there is while it is still being recorded.
final List<TranscriptSegment> kitchenTalkSoFar = kitchenTalk.sublist(0, 23);

Duration _seconds(double seconds) =>
    Duration(milliseconds: (seconds * 1000).round());

Recording _recording(
  int id,
  String title, {
  required DateTime at,
  required Duration length,
  required SummaryShape shape,
  RecordingKind kind = RecordingKind.meeting,
}) => Recording(
  id: id,
  uuid: 'store-$id',
  title: title,
  titleIsAuto: false,
  startedAt: at,
  endedAt: at.add(length),
  duration: length,
  kind: kind,
  audioPath: '/recordings/store-$id',
  audioRetained: true,
  audioBytes: length.inSeconds * 32000,
  asrModelId: parakeetTdt06bUltraInt8.id,
  effectiveSampleRate: 16000,
  state: RecordingLifecycle.ready,
  errorMessage: null,
  importedFrom: null,
  llmModelId: gemma4E2b.id,
  summaryShape: shape,
  summaryPending: false,
);

final Recording kitchen = _recording(
  1,
  'Kitchen walk-through',
  at: _on(0, 14, 5),
  length: kitchenTalk.last.end + const Duration(seconds: 2),
  shape: SummaryShape.meeting,
);

final Recording _harbour = _recording(
  2,
  'Harbour exhibition',
  at: _on(1, 16, 0),
  length: const Duration(minutes: 41),
  shape: SummaryShape.meeting,
);

final Recording _speech = _recording(
  3,
  'Notes for the opening speech',
  at: _on(3, 8, 40),
  length: const Duration(minutes: 2, seconds: 10),
  shape: SummaryShape.voiceNote,
  kind: RecordingKind.voiceNote,
);

final List<Recording> recordings = [kitchen, _harbour, _speech];

Note _note(Recording of, NoteKind kind, String title, String body) => Note(
  id: of.id * 10 + kind.index,
  uuid: 'note-${of.id}-${kind.name}',
  recordingId: of.id,
  title: title,
  body: body,
  kind: kind,
  generatedBy: gemma4E2b.id,
  generatedOn: null,
  generatedAt: of.endedAt,
  updatedAt: of.startedAt.add(of.duration),
);

const _measurements = 'Maya — send the measurements (tonight)';

final List<Note> kitchenNotes = [
  _note(
    kitchen,
    NoteKind.summary,
    'Summary',
    'The wall comes out first, in two weeks, before the new floor is laid. It '
        'is not load-bearing, but the water pipe behind it has to move, which '
        'takes two or three days.',
  ),
  _note(
    kitchen,
    NoteKind.keyPoints,
    'Decided',
    'One wide window over the sink\n'
        'The table stands by the window',
  ),
  _note(
    kitchen,
    NoteKind.actionItems,
    'To do',
    'Tomasz — test the old valve (Thursday)\n'
        '$_measurements\n'
        'Devrim — order the wide window (Friday)\n'
        'Ines — correct the drawing (Wednesday)',
  ),
];

final List<Note> _harbourNotes = [
  _note(
    _harbour,
    NoteKind.summary,
    'Summary',
    'The exhibition opens in September with the photographs that have dates. '
        'The families who live by the water are asked about the others.',
  ),
  _note(
    _harbour,
    NoteKind.actionItems,
    'To do',
    'Amaranta — bring the two boxes of photographs (Monday)\n'
        'Maya — ask the families about the photographs without dates '
        '(before August)\n'
        'Unassigned — book the small room for the opening',
  ),
];

final List<ToDoNote> toDos = [
  (recording: kitchen, note: kitchenNotes.last),
  (recording: _harbour, note: _harbourNotes.last),
  (
    recording: _speech,
    note: _note(
      _speech,
      NoteKind.actionItems,
      'To do',
      'Look up the year the old crane was built\n'
          'Ask the printer about the posters',
    ),
  ),
];

/// Ticked off the same evening.
final Map<ToDoId, DateTime> doneToDos = {
  toDoId(kitchen.id, _measurements): _on(0, 20, 10),
};

/// What Ask reads a recording as.
ArchiveDocument documentOf(int recordingId) {
  final recording = recordings.firstWhere((r) => r.id == recordingId);
  return renderRecordingDocument(
    path: parseArchivePath(archivePathOf(recording)),
    recording: recording,
    notes: switch (recordingId) {
      1 => kitchenNotes,
      2 => _harbourNotes,
      _ => const [],
    },
    segments: recordingId == kitchen.id ? kitchenTalk : const [],
  );
}

/// The place in [recording] that says [words], as the model cites it.
String _cite(Recording recording, String words) {
  final line = documentOf(
    recording.id,
  ).lines.firstWhere((line) => line.text.contains(words));
  return '(${archivePathOf(recording)}:${line.number})';
}

const _question = 'What did Maya say she would do?';

/// The answer to the last question of the thread.
final String latestAnswer =
    'By Friday. It has an eight week lead time, and would come after the '
    'plaster if it were ordered later '
    '${_cite(kitchen, 'eight week lead time')}.';

/// Two questions. Two recordings answer the first of them, which is what asking
/// the whole archive is for.
final AskAnswered asked = AskAnswered(
  title: _question,
  threadId: 1,
  earlier: [
    SavedAskTurn(
      id: 1,
      threadId: 1,
      position: 0,
      question: _question,
      answer:
          'She sends Devrim the measurements for the wide window the same '
          'evening ${_cite(kitchen, 'send you the measurements')}, with a '
          'photo of the sill ${_cite(kitchen, 'photo of the sill')}. She also '
          'asks the families by the water about the photographs without dates, '
          'before August ${_cite(_harbour, 'Maya — ask the families')}.',
      provenance: defaultProvenance,
      offDevice: false,
      askedAt: _on(0, 18, 0),
      trail: [_read(kitchen).asStep, _read(_harbour).asStep],
    ),
  ],
  question: 'When does the wide window have to be ordered?',
  answeredAt: _on(0, 18, 2),
  trail: [_read(kitchen)],
);

TrailEntry _read(Recording recording) => TrailEntry(
  id: 'read-${recording.id}',
  summary: 'read_file "/${archivePathOf(recording)}"',
  output: '${documentOf(recording.id).lines.length} lines',
);
