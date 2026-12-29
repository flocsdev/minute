/// What the machine did to answer a question, in a person's words.
///
/// A step is kept as the one line the agent reported it with: `search "window
/// order"`, `read_file "/recordings/2026-07-21/platform-sync.md"`. That line is
/// for a log. Which tool ran, with which arguments, tells the person who asked
/// nothing; what was looked for, and which of their recordings was opened, does.
library;

import '../../core/llm/online_provider.dart';
import '../../shared/formatters.dart';
import '../library/recording.dart' show Note, NoteKind;
import 'answer_sources.dart';
import 'archive_paths.dart';
import 'ask_threads.dart';
import 'cited_answer.dart';

/// What a file of the archive is called, or null before that is known.
typedef FileName = AnswerSource? Function(String file);

/// The one line under a question while it is being answered: `Searching for
/// “window order”…`.
String workNow(
  List<AskStep> trail, {
  required FileName nameOf,
  bool writing = false,
  String? status,
}) {
  if (writing || status == 'Synthesizing answer…') return 'Writing the answer…';
  if (status == 'Recording started — wrapping up') {
    return 'A recording started. Writing down what was found…';
  }
  final last = trail.lastOrNull;
  if (last == null) return 'Getting ready…';
  if (last.output == null) return '${_StepWords.of(last, nameOf).doing}…';
  // Between one step and the next the model has the phone to itself. After the
  // latest recordings it words the search; after anything else it reads.
  return last.summary == _latest
      ? 'Working out what to search for…'
      : 'Reading what was found…';
}

/// The line that is left of it afterwards: `Looked in 2 recordings`.
String workDone(List<AskStep> trail, {required FileName nameOf}) {
  final opened = {
    for (final step in trail)
      if (!step.isError)
        for (final file in _openedBy(step)) nameOf(file) ?? MissingSource(file),
  };
  final recordings = {
    for (final source in opened)
      switch (source) {
        RecordingSource(:final recording) => recording.id,
        MissingSource(:final file, :final directory) when directory != wikiDir =>
          file,
        _ => null,
      },
  }..remove(null);
  final entries = opened.any(
    (source) => switch (source) {
      EntrySource() => true,
      MissingSource(:final directory) => directory == wikiDir,
      RecordingSource() => false,
    },
  );
  return switch ((recordings.length, entries)) {
    (0, false) => 'Searched your recordings',
    (0, true) => 'Looked in people and topics',
    (final n, final entries) =>
      'Looked in ${formatCount(n, 'recording', 'recordings')}'
          '${entries ? ', and in people and topics' : ''}',
  };
}

/// One step that is over: `Read Kitchen renovation`, `Found nothing for
/// “window order”`.
String stepDone(AskStep step, {required FileName nameOf}) {
  final words = _StepWords.of(step, nameOf);
  if (!step.isError) return words.done;
  final said = step.output ?? '';
  final foundNothing =
      said.startsWith('No matches for') || said.startsWith('Nothing close');
  return foundNothing ? words.foundNothing : "Couldn't ${words.toDo}";
}

/// What stands beside an answer that did not end the way answers do, or null
/// when there is nothing to say about it.
///
/// [notice] is as the controller keeps it: one or more parts with a dot
/// between them.
String? noticeWords(String? notice) {
  final parts = [
    for (final part in notice?.split(' · ') ?? const <String>[])
      ?switch (part) {
        'Stopped' => 'You stopped this answer.',
        'Stopped — recording started' =>
          'This answer stopped because a recording started.',
        'Recording started — wrapping up' =>
          'This answer was cut short because a recording started.',
        // What it was doing, not how it ended.
        'Synthesizing answer…' => null,
        'The answer was cut off at its length limit' =>
          'This answer reached its length limit and ends early.',
        'Not kept' =>
          "This answer couldn't be saved. It is gone when you leave.",
        _ when part.startsWith('Stopped after ') =>
          'It ran out of steps, and answered with what it had found.',
        _ => part,
      },
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

/// Why a question that is over has nothing written under it.
String noAnswerWords(String? notice) => switch (notice?.split(' · ').first) {
  'Stopped' => 'You stopped this before anything was written.',
  'Stopped — recording started' ||
  'Recording started — wrapping up' =>
    'A recording started before anything was written.',
  _ => 'The model finished without writing anything.',
};

/// Whether [notice] is about an answer that was stopped before its end, by a
/// person or by a recording.
bool wasStopped(String? notice) =>
    notice != null && RegExp(r'^Stopped(?: —| ·|$)').hasMatch(notice);

/// Who wrote an answer, from the tag it was kept with. Never `on this device`
/// for one that was not. The tag has the id of a model, and [nameOf] what that is
/// called.
String writtenBy(
  String provenance, {
  String Function(String id) nameOf = _asItIs,
}) {
  if (_byServer.firstMatch(provenance) case final server?) {
    return 'Written by ${nameOf(server[1] ?? '')} on ${server[2]}';
  }
  return switch (provenance) {
    _ when provenance.contains('BY ANTHROPIC') => 'Written by Anthropic',
    _ when provenance.contains('ON THIS DEVICE') => 'Written on this device',
    _ => 'Written by a model',
  };
}

/// The same for a summary, which keeps its model and the place apart.
String summaryWrittenBy(
  Note summary, {
  String Function(String id) nameOf = _asItIs,
}) => switch (summary.generatedOn) {
  null => 'Written on this device',
  final place when place == OnlineProvider.anthropic.label =>
    'Written by $place',
  final place => 'Written by ${nameOf(summary.generatedBy ?? '')} on $place',
};

String _asItIs(String id) => id;

/// The tag of an answer from anywhere but Anthropic: `serverWriter`.
final RegExp _byServer = RegExp(r'WRITTEN BY (.+) ON (\S+)$');

const String _latest = 'most recent recordings';
const String _byMeaning = 'search by meaning';
const String _earlierSources = 'sources of the earlier answer';

/// `search "window order"`: the tool, and what it was given.
final RegExp _call = RegExp(r'^(\w+)(?: "(.*)")?$', dotAll: true);

/// The files a step showed the model all of, or the cited part of.
Iterable<String> _openedBy(AskStep step) {
  if (step.summary == _earlierSources) {
    return [
      for (final citation in CitedAnswer.of(step.output ?? '').citations)
        citation.file,
    ];
  }
  final call = _call.firstMatch(step.summary);
  return call?[1] == 'read_file' ? [_fileIn(call?[2])] : const [];
}

/// The file in a tool's argument, in the one way it is written here.
String _fileIn(String? argument) {
  final cited = CitedAnswer.of(argument ?? '').citations;
  return cited.isEmpty ? '$recordingsDir/' : cited.first.file;
}

/// One kind of step in the three ways it is spoken of.
class _StepWords {
  const _StepWords(
    this.doing,
    this.done,
    this.toDo, {
    this.foundNothing = 'Found nothing',
  });

  factory _StepWords.of(AskStep step, FileName nameOf) {
    switch (step.summary) {
      case _latest:
        return const _StepWords(
          'Looking at your latest recordings',
          'Looked at your latest recordings',
          'look at your latest recordings',
        );
      case _byMeaning:
        return const _StepWords(
          'Searching by meaning',
          'Searched by meaning',
          'search by meaning',
          foundNothing: 'Found nothing close in meaning',
        );
      case _earlierSources:
        return const _StepWords(
          "Reading the last answer's sources again",
          "Read the last answer's sources again",
          "read the last answer's sources again",
        );
    }
    final call = _call.firstMatch(step.summary);
    final argument = call?[2]?.trim() ?? '';
    return switch (call?[1]) {
      'search' => _StepWords.searching(argument),
      'grep' => _StepWords.searching(_plainPattern(argument) ?? ''),
      'read_file' => _StepWords.reading(_read(nameOf(_fileIn(argument)))),
      'list_dir' => _StepWords.lookingThrough(_listed(argument)),
      'write_file' => const _StepWords(
        'Writing a note',
        'Wrote a note',
        'write a note',
      ),
      _ => const _StepWords(
        'Looking something up',
        'Looked something up',
        'look something up',
      ),
    };
  }

  factory _StepWords.searching(String words) => words.isEmpty
      ? const _StepWords(
          'Searching your recordings',
          'Searched your recordings',
          'search your recordings',
        )
      : _StepWords(
          'Searching for “$words”',
          'Searched for “$words”',
          'search for “$words”',
          foundNothing: 'Found nothing for “$words”',
        );

  factory _StepWords.reading(String what) =>
      _StepWords('Reading $what', 'Read $what', 'open $what');

  factory _StepWords.lookingThrough(String what) => _StepWords(
    'Looking through $what',
    'Looked through $what',
    'look through $what',
  );

  /// `Searching for “window order”`
  final String doing;

  /// `Searched for “window order”`
  final String done;

  /// Behind *Couldn't*: `search for “window order”`
  final String toDo;

  final String foundNothing;
}

/// A pattern somebody could have typed, or null for one that is code.
String? _plainPattern(String pattern) =>
    RegExp(r"^[\p{L}\p{N}\p{M} ',.-]+$", unicode: true).hasMatch(pattern)
    ? pattern
    : null;

String _read(AnswerSource? source) => switch (source) {
  RecordingSource(:final recording, :final note) => switch (note) {
    null => recording.title,
    NoteKind.summary || NoteKind.cleanup => 'the summary of ${recording.title}',
    NoteKind.keyPoints => 'the points of ${recording.title}',
    NoteKind.actionItems => 'the to-dos of ${recording.title}',
    NoteKind.userNote => 'your note on ${recording.title}',
  },
  EntrySource(:final name) => 'about $name',
  MissingSource(directory: notesDir) => 'a summary',
  MissingSource(directory: wikiDir) => 'an entry',
  MissingSource() || null => 'a recording',
};

String _listed(String directory) {
  final parts = directory.split('/').where((part) => part.isNotEmpty).toList();
  return switch (parts) {
    [recordingsDir, final day, ...] =>
      switch (DateTime.tryParse(day)) {
        final date? => 'the recordings of ${formatDay(date)}',
        null => 'your recordings',
      },
    [notesDir, ...] => 'your summaries and notes',
    [wikiDir, ...] => 'people and topics',
    _ => 'your recordings',
  };
}
