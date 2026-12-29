/// What each kind of conversation is summarized as: its name on screen, what
/// the model is asked for, and which parts come back.
///
/// People record lectures, interviews and thoughts on a walk, and a prompt that
/// asks every one of them what was decided gets an answer whether or not
/// anything was. A shape is the question that fits.
///
/// Every shape comes back as the same three parts at most — prose, one list,
/// to-dos — so storage and the detail screen need to know nothing about which
/// was asked for. One table below holds all of it; nothing else in the app
/// switches over [SummaryShape].
library;

import '../../core/summary_shape.dart';

export '../../core/summary_shape.dart';

extension SummaryShapeSpec on SummaryShape {
  /// `Voice note`, on a row and in a sentence.
  String get label => _spec.label;

  /// `Voice notes`, for all of them at once. Null for general, which is not a
  /// kind of conversation.
  String? get plural => _spec.plural;

  /// What this one gives, for whoever is choosing.
  String get description => _spec.description;

  /// The list this shape asks for between the prose and the to-dos, or null.
  SummaryList? get list => _spec.list;

  bool get hasToDos => _spec.toDo != null;

  /// The system prompt that turns a transcript into this shape.
  String get prompt =>
      _spec.prompt(from: 'its transcript', input: 'transcript');

  /// [prompt], for when the input is the notes from [chunkNotesPrompt] rather
  /// than a transcript. Same output contract, so the parser and the detail
  /// screen cannot tell which path wrote it.
  String get notesPrompt => _spec.prompt(
    from: 'notes taken on consecutive parts of its transcript',
    input: 'notes',
  );

  _ShapeSpec get _spec => switch (this) {
    SummaryShape.general => const _ShapeSpec(
      label: 'General',
      description: 'What it was about, in a few sentences',
      subject: 'a conversation',
      reader:
          'someone who was there and wants to remember it, not for someone '
          'who missed it',
      prose:
          'Two to five sentences of plain prose. What it was about and what '
          'matters. No preamble, no bullet points.',
      list: SummaryList(
        heading: 'POINTS',
        title: 'Key points',
        rule:
            'The key points, one per line, at most 6. If the summary '
            'already says it all, write "None" on a single line.',
      ),
      toDo:
          'What someone said they would do, one per line, with their name '
          'and the date if they were given. If there is nothing, write "None" '
          'on a single line.',
    ),
    SummaryShape.meeting => const _ShapeSpec(
      label: 'Meeting',
      plural: 'Meetings',
      description: 'Decisions and who does what',
      subject: 'a meeting',
      reader:
          'someone who was in the room and wants to remember what '
          'happened, not for someone who missed it',
      prose:
          'Three to six sentences of plain prose. What was decided, what is '
          'blocked, what changed. No preamble, no "in this meeting", no '
          'bullet points.',
      list: SummaryList(
        heading: 'DECIDED',
        title: 'Decided',
        rule:
            'One decision per line, at most 6. If nothing was decided, '
            'write "None" on a single line.',
      ),
      toDo:
          'One per line, as "Name — what they agreed to do (when)". Omit the '
          '"(when)" if no time was given. If nobody is named, write '
          '"Unassigned" as the name. If nobody committed to anything, write '
          '"None" on a single line.',
    ),
    SummaryShape.interview => const _ShapeSpec(
      label: 'Interview',
      plural: 'Interviews',
      description: 'Questions asked and the answers given',
      subject: 'an interview',
      reader: 'someone who wants the answers without playing it back',
      prose:
          'Two to four sentences of plain prose. Who was asked about what, '
          'and the main takeaway. No preamble, no bullet points.',
      list: SummaryList(
        heading: 'ANSWERS',
        title: 'Questions and answers',
        rule:
            'The questions that mattered, one per line, at most 6, as '
            '"Question — answer". Keep each line short. If there were none, '
            'write "None" on a single line.',
      ),
    ),
    SummaryShape.talk => const _ShapeSpec(
      label: 'Talk or lecture',
      plural: 'Talks',
      description: 'Key points in order',
      subject: 'a talk or lecture',
      reader: 'someone who listened to it and wants to keep what it said',
      prose:
          'Two to four sentences of plain prose. The subject and the main '
          'argument. No preamble, no "the speaker says", no bullet points.',
      list: SummaryList(
        heading: 'POINTS',
        title: 'Key points',
        rule:
            'The key points in the order they were made, one per line, at '
            'most 8. If there were none, write "None" on a single line.',
      ),
    ),
    SummaryShape.voiceNote => const _ShapeSpec(
      label: 'Voice note',
      plural: 'Voice notes',
      description: 'Your thought, tidied, with any to-dos',
      subject: 'a voice note',
      reader: 'the person who recorded it, as their own note to themselves',
      prose:
          'One to three sentences of plain prose. The thought itself, '
          'tidied. Keep "I" if it was spoken that way. No preamble, no "in '
          'this note", no bullet points.',
      toDo:
          'What they said they want to do, one per line, with the date if '
          'one was given. If there is nothing, write "None" on a single line.',
    ),
  };
}

/// The one list a shape asks for.
class SummaryList {
  const SummaryList({
    required this.heading,
    required this.title,
    required this.rule,
  });

  /// The line the model writes above it, and the parser looks for.
  final String heading;

  /// What a reader sees above it, stored as the note's title.
  final String title;

  /// The instruction under [heading].
  final String rule;
}

/// One row of the table.
class _ShapeSpec {
  const _ShapeSpec({
    required this.label,
    this.plural,
    required this.description,
    required this.subject,
    required this.reader,
    required this.prose,
    this.list,
    this.toDo,
  });

  final String label;
  final String? plural;
  final String description;

  /// What is being summarized, with its article.
  final String subject;

  /// Who it is written for. Small models write to the reader they are given.
  final String reader;

  /// The instructions under SUMMARY and TODO. No [toDo] means the shape has no
  /// to-dos.
  final String prose;
  final SummaryList? list;
  final String? toDo;

  /// The whole prompt.
  ///
  /// The headings stay English whatever language is spoken, because they are
  /// how the reply is taken apart. No example title: a small model that is
  /// shown one gives it back as the answer.
  String prompt({required String from, required String input}) => [
    'You are summarizing $subject from $from.\nWrite for $reader.',
    'Output exactly these sections and nothing else:',
    'TITLE\n$titleRule',
    'SUMMARY\n$prose',
    if (list case final list?) '${list.heading}\n${list.rule}',
    if (toDo case final toDo?) 'TODO\n$toDo',
    'Write in the same language as the $input, but keep the section headings '
        'exactly as above, in English capitals. Start with the subject itself. '
        'Never open with "The discussion", "The conversation", "The speaker", '
        '"The meeting" or "In this recording". Do not invent names, decisions, '
        'owners or dates.',
  ].join('\n\n');
}

/// What a recording's name has to be, wherever a model is asked for one.
const String titleRule =
    'A name for this recording, at most 8 words, as a person would label it: '
    'what it was about. No quotes, no date, no full stop. Never just "Meeting", '
    '"Recording" or "Conversation".';

/// Names a recording that was summarized before summaries came with a title.
/// The input is that summary.
const String namingPrompt =
    'You are naming a recording from its summary.\n\n'
    'Output one line and nothing else:\n'
    '$titleRule\n\n'
    'Write in the same language as the summary. Do not invent names or dates.';

/// The first pass over one part of a recording too long for one summary.
///
/// Notes, not a summary: the parts are summarized together afterwards, and a
/// summary of a summary loses the names and dates the final one needs. Kept
/// short and line-shaped so the combining pass reads them cheaply.
///
/// The same whatever the shape, which the last pass alone decides: a part of a
/// long recording does not show what kind of conversation the whole of it was.
const String chunkNotesPrompt = '''
You are taking notes on one part of a longer transcript. Another step will
combine the notes from every part into one summary.

Write short plain lines and nothing else:
- the points made
- questions that were asked and the answers given
- what was decided
- what someone said they would do, with their name and any date
- what is still open

Write in the same language as the transcript. Keep names and terms exactly as
they appear in it. Do not invent names, decisions, owners or dates. If this part
contains none of these, write "Nothing notable" on a single line.''';

/// A shape, and whether anybody chose it.
typedef ShapePick = ({SummaryShape shape, bool automatic});

/// What a recording is summarized as.
///
/// [chosen] is the recording's own shape, [preferred] the default from
/// Settings, null there meaning Automatic. [speakers] counts the distinct
/// voices attributed in it; zero means nobody was — the speaker model is not on
/// the phone, or nothing was long enough to tell — and is not evidence of one
/// person talking.
///
/// Automatic goes by what the phone can count, so it never picks a meeting or
/// an interview: from the outside the two look alike, and like dinner. The user
/// knows, and it is one tap.
ShapePick resolveShape({
  required SummaryShape? chosen,
  required SummaryShape? preferred,
  required int speakers,
  required Duration duration,
}) {
  if (chosen ?? preferred case final shape?) {
    return (shape: shape, automatic: false);
  }
  final shape = switch (speakers) {
    0 when duration < const Duration(minutes: 3) => SummaryShape.voiceNote,
    1 when duration < const Duration(minutes: 5) => SummaryShape.voiceNote,
    1 when duration >= const Duration(minutes: 10) => SummaryShape.talk,
    _ => SummaryShape.general,
  };
  return (shape: shape, automatic: true);
}
