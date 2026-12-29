/// The to-dos of every recording as one list: which are open, which are done,
/// and whose they are.
///
/// Nothing here is stored but the ticks. The items are the lines of each
/// recording's `actionItems` note, and who one is for is read from the line
/// each time it is shown (decision D17). Plain Dart, no I/O.
library;

import '../library/recording.dart';

/// What a tick is stored under: [line] in lower case, its runs of whitespace
/// each one space.
///
/// **Persisted, and must never change.** Every tick in every archive and in
/// every backup is under what this returned on the day it was made. Another
/// answer for the same line raises no error: it opens every finished to-do
/// again. `to_do_test.dart` pins what it returns.
String toDoLineKey(String line) =>
    line.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Which to-do a tick is for. Two identical lines in one recording are one.
typedef ToDoId = ({int recordingId, String lineKey});

ToDoId toDoId(int recordingId, String line) =>
    (recordingId: recordingId, lineKey: toDoLineKey(line));

/// A line taken apart: `Maya — send the measurements (tonight)`.
typedef ToDoParts = ({String? name, String what, String? due});

/// Reads [line] in the form its recording's [shape] asked the model for.
///
/// Only a meeting asks for `Name — what (when)`, and null is a summary from
/// before there were shapes, which was written as one. In anything else a dash
/// is only a dash: *Call the bank — before noon* is nobody's name.
ToDoParts parseToDo(String line, SummaryShape? shape) {
  final ToDoParts whole = (name: null, what: line, due: null);
  if (shape != null && shape != SummaryShape.meeting) return whole;

  final dash = _dash.firstMatch(line);
  if (dash == null) return whole;
  final name = line.substring(0, dash.start).trim();
  final rest = line.substring(dash.end).trim();
  final nobody = name.toLowerCase() == _nobody;
  if (!nobody && !_isName(name)) return whole;

  final due = _due.firstMatch(rest);
  final what = due == null ? rest : rest.substring(0, due.start).trim();
  // Nothing to do is left, so it was not in that form.
  if (what.isEmpty) return whole;
  return (
    name: nobody ? null : name,
    what: _asSentence(what),
    due: due?.group(1)?.trim(),
  );
}

/// Whether [words] can be a person: a few of them, each with a capital, which is
/// what tells *Maya Okonkwo* from *Send the draft*. A script that has no
/// capitals cannot show one, and passes.
bool _isName(String words) {
  final each = words.split(_space);
  return each.length <= _longestName && each.every(_capitalised.hasMatch);
}

/// Without the name in front of it, *send the measurements* starts a line, among
/// others that start with a capital. A word with one inside is left as it is:
/// *iPhone*.
String _asSentence(String what) {
  final word = _firstWord.stringMatch(what);
  return word == null || word != word.toLowerCase()
      ? what
      : what.replaceRange(0, 1, what[0].toUpperCase());
}

/// Only with room on both sides. `Jean-Luc` is one name and `14–15 June` one
/// date.
final RegExp _dash = RegExp(r'\s[—–-]\s');

/// `Lo` is a letter of a script without case.
final RegExp _capitalised = RegExp(r'^[\p{Lu}\p{Lt}\p{Lo}]', unicode: true);
final RegExp _due = RegExp(r'\(([^()]*[^()\s][^()]*)\)$');
final RegExp _firstWord = RegExp(r'^\p{Ll}\S*', unicode: true);
final RegExp _space = RegExp(r'\s+');

/// In words.
const int _longestName = 3;

/// What the prompt has the model write when nobody was named.
const String _nobody = 'unassigned';

/// The to-dos of one recording, as they are read.
typedef ToDoNote = ({Recording recording, Note note});

/// One line of one recording's list.
class ToDo {
  const ToDo({
    required this.id,
    required this.recording,
    required this.position,
    required this.parts,
    this.doneAt,
  });

  final ToDoId id;
  final Recording recording;

  /// Where in the recording's list it stands. With [id] it names the row: two
  /// identical lines share an [id].
  final int position;
  final ToDoParts parts;

  /// When it was ticked off, or null while it is open.
  final DateTime? doneAt;

  bool get isDone => doneAt != null;
}

/// The to-dos of one person, or of nobody in particular.
typedef ToDoGroup = ({String? name, List<ToDo> toDos});

/// Every to-do there is.
class ToDos {
  /// [notes] in the order the list is read in: the newest recording first.
  factory ToDos.of(
    Iterable<ToDoNote> notes, {
    required Map<ToDoId, DateTime> done,
  }) => ToDos._([
    for (final (:recording, :note) in notes)
      for (final (position, line) in note.lines.indexed)
        if (toDoId(recording.id, line) case final id)
          ToDo(
            id: id,
            recording: recording,
            position: position,
            parts: parseToDo(line, recording.summaryShape),
            doneAt: done[id],
          ),
  ]);

  const ToDos._(this.all);

  /// Newest recording first, then as the summary has them.
  final List<ToDo> all;

  List<ToDo> get open => [
    for (final toDo in all)
      if (!toDo.isDone) toDo,
  ];

  /// What was ticked off last comes first: that is what somebody opens the list
  /// to take back.
  List<ToDo> get done {
    final dated = [
      for (final (index, toDo) in all.indexed)
        if (toDo.doneAt case final at?) (at: at, index: index, toDo: toDo),
    ];
    // By [index] too, because all of them can be ticked off at once.
    dated.sort((a, b) {
      final latestFirst = b.at.compareTo(a.at);
      return latestFirst != 0 ? latestFirst : a.index.compareTo(b.index);
    });
    return [for (final (at: _, index: _, :toDo) in dated) toDo];
  }

  /// The same with [doneAt] in place of what is known of those in it, for a row
  /// that is still on its way out of the list it was in.
  ToDos asIf(Map<ToDoId, DateTime?> doneAt) => doneAt.isEmpty
      ? this
      : ToDos._([
          for (final toDo in all)
            if (doneAt.containsKey(toDo.id))
              ToDo(
                id: toDo.id,
                recording: toDo.recording,
                position: toDo.position,
                parts: toDo.parts,
                doneAt: doneAt[toDo.id],
              )
            else
              toDo,
        ]);

  /// [toDos] by whose they are: people by name, then those with none.
  ///
  /// A name is one person however it is capitalised, shown as the first of its
  /// lines has it. Two spellings are two people: nothing here can know better.
  static List<ToDoGroup> byName(Iterable<ToDo> toDos) {
    final named = <String, ToDoGroup>{};
    final unnamed = <ToDo>[];
    for (final toDo in toDos) {
      final name = toDo.parts.name;
      if (name == null) {
        unnamed.add(toDo);
        continue;
      }
      final group = named.putIfAbsent(
        name.toLowerCase(),
        () => (name: name, toDos: []),
      );
      group.toDos.add(toDo);
    }
    final people = named.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return [
      for (final MapEntry(value: group) in people) group,
      if (unnamed.isNotEmpty) (name: null, toDos: unnamed),
    ];
  }
}
