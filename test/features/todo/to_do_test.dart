/// What a tick is stored under, how a line is read, and which to-dos are open.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/todo/to_do.dart';

import '../../support/to_dos.dart';

void main() {
  group('the key a tick is stored under', () {
    // Never edit an answer here to make this pass: they are in people's
    // databases and backups, and a changed one opens their finished to-dos.
    const pinned = {
      'Maya — send the measurements (tonight)':
          'maya — send the measurements (tonight)',
      '  Book   the\tsmall room ': 'book the small room',
      'Call the bank.': 'call the bank.',
      'Ask Émile about the ÖBB tickets': 'ask émile about the öbb tickets',
      'Devrim – confirm\u00a0the date': 'devrim – confirm the date',
      '- 3 × 2 m of oak': '- 3 × 2 m of oak',
      '給料を確認する': '給料を確認する',
    };
    for (final MapEntry(key: line, value: key) in pinned.entries) {
      test('of "$line"', () => expect(toDoLineKey(line), key));
    }

    test('is the same for its own answer', () {
      for (final key in pinned.values) {
        expect(toDoLineKey(key), key);
      }
    });

    test('is per recording', () {
      expect(toDoId(1, 'Pay'), toDoId(1, ' pay '));
      expect(toDoId(1, 'Pay'), isNot(toDoId(2, 'Pay')));
    });
  });

  group('a line of a meeting', () {
    ToDoParts read(String line) => parseToDo(line, SummaryShape.meeting);

    test('is whose it is, what, and when', () {
      expect(read('Maya — send the measurements (tonight)'), (
        name: 'Maya',
        what: 'Send the measurements',
        due: 'tonight',
      ));
    });

    test('is separated by any of the three dashes', () {
      for (final dash in [' — ', ' – ', ' - ']) {
        expect(read('Maya${dash}pay'), (
          name: 'Maya',
          what: 'Pay',
          due: null,
        ), reason: 'by "$dash"');
      }
    });

    test('is not separated by a dash without room on both sides', () {
      for (final line in [
        'Book rooms 14–15 June',
        'Maya—pay',
        'Maya –pay',
        'Maya— pay',
        'Maya -pay',
      ]) {
        expect(read(line), (name: null, what: line, due: null));
      }
      expect(read('Maya — book rooms 14–15 June'), (
        name: 'Maya',
        what: 'Book rooms 14–15 June',
        due: null,
      ));
    });

    test('keeps a hyphen inside a name or a word', () {
      expect(read('Jean-Luc — re-read it'), (
        name: 'Jean-Luc',
        what: 'Re-read it',
        due: null,
      ));
      expect(read('Re-read the contract').name, isNull);
    });

    test('is split at the first dash only', () {
      expect(read('Maya — pay — in cash').what, 'Pay — in cash');
    });

    test('has nobody when it says so, in any case', () {
      for (final nobody in ['Unassigned', 'unassigned', 'UNASSIGNED']) {
        expect(read('$nobody — book the room (Monday)'), (
          name: null,
          what: 'Book the room',
          due: 'Monday',
        ));
      }
    });

    test('has a name of at most three words', () {
      expect(read('Builder — order the window').name, 'Builder');
      expect(read('Maya Okonkwo — send it').name, 'Maya Okonkwo');
      expect(read('Ana Maria Souza — pay').name, 'Ana Maria Souza');
      const four = 'Ana Maria Souza Lima — pay';
      expect(read(four), (name: null, what: four, due: null));
    });

    test('has a name only where every word has a capital', () {
      for (final line in [
        'Send the draft — by Friday',
        'Send the draft — by Friday (noon)',
        'maya — pay',
        'maya Okonkwo — pay',
        'Room 3 — sweep it',
      ]) {
        expect(read(line), (name: null, what: line, due: null));
      }
      expect(read('Émile Šimek — pay').name, 'Émile Šimek');
      expect(read('Ольга — оплатить').name, 'Ольга');
      expect(read('ольга — оплатить').name, isNull);
    });

    test('has a name in a script without capitals', () {
      expect(read('田中 — 給料を確認する (金曜日)'), (
        name: '田中',
        what: '給料を確認する',
        due: '金曜日',
      ));
      expect(read('ליאת כהן — לשלם').name, 'ליאת כהן');
    });

    test('has a time only at its end', () {
      expect(read('Maya — ask (again) for the key'), (
        name: 'Maya',
        what: 'Ask (again) for the key',
        due: null,
      ));
      expect(read('Maya — ask (again) for the key (Monday)').due, 'Monday');
      expect(read('Maya — ask ()').what, 'Ask ()');
    });

    test('stays whole when nothing to do would be left of it', () {
      for (final line in ['Maya —', '— pay', 'Maya — (tonight)', 'Pay']) {
        expect(read(line), (name: null, what: line, due: null));
      }
    });

    test('starts with a capital, unless its first word has its own', () {
      expect(read('Maya — iPhone back to the shop').what, startsWith('iPhone'));
      expect(read('Maya — émile needs a call').what, 'Émile needs a call');
      expect(read('Maya — 3 chairs').what, '3 chairs');
    });
  });

  test('a summary from before there were shapes is read as a meeting', () {
    expect(parseToDo('Maya — pay', null).name, 'Maya');
  });

  test('a dash is only a dash in every other shape', () {
    const line = 'Call the bank — before noon (Monday)';
    for (final shape in SummaryShape.values) {
      if (shape == SummaryShape.meeting) continue;
      expect(parseToDo(line, shape), (
        name: null,
        what: line,
        due: null,
      ), reason: shape.name);
    }
  });

  group('the list', () {
    final notes = [
      toDoNote(2, 'MAYA — paint\nUnassigned — sweep\nBen — lift'),
      toDoNote(1, 'Maya — pay\nMaya — pay', at: DateTime(2026, 7)),
    ];
    List<String> whats(Iterable<ToDo> toDos) => [
      for (final toDo in toDos) toDo.parts.what,
    ];

    test('is open but for what was ticked off', () {
      final toDos = ToDos.of(
        notes,
        done: {toDoId(2, 'BEN — lift'): DateTime(2026, 7, 22)},
      );
      expect(whats(toDos.open), ['Paint', 'Sweep', 'Pay', 'Pay']);
      expect(whats(toDos.done), ['Lift']);
    });

    test('ticks two identical lines of one recording together', () {
      final toDos = ToDos.of(
        notes,
        done: {toDoId(1, 'Maya — pay'): DateTime(2026, 7, 22)},
      );
      expect(whats(toDos.done), ['Pay', 'Pay']);
      expect({for (final toDo in toDos.done) toDo.position}, {0, 1});
    });

    test('leaves out a tick whose line is gone', () {
      final toDos = ToDos.of(
        notes,
        done: {toDoId(2, 'Ben — carry'): DateTime(2026, 7, 22)},
      );
      expect(toDos.done, isEmpty);
      expect(toDos.open, hasLength(5));
    });

    test('has what was ticked off last first, and ties as they stood', () {
      final toDos = ToDos.of(
        notes,
        done: {
          toDoId(2, 'MAYA — paint'): DateTime(2026, 7, 22),
          toDoId(2, 'Unassigned — sweep'): DateTime(2026, 7, 22),
          toDoId(1, 'Maya — pay'): DateTime(2026, 7, 23),
        },
      );
      expect(whats(toDos.done), ['Pay', 'Pay', 'Paint', 'Sweep']);
    });

    test('goes by name as first written, and nobody last', () {
      final groups = ToDos.byName(ToDos.of(notes, done: const {}).open);
      expect([for (final group in groups) group.name], ['Ben', 'MAYA', null]);
      expect(whats(groups[1].toDos), ['Paint', 'Pay', 'Pay']);
      expect(whats(groups.last.toDos), ['Sweep']);
    });

    test('can be read as it was before a tick', () {
      final id = toDoId(2, 'Ben — lift');
      final toDos = ToDos.of(notes, done: {id: DateTime(2026, 7, 22)});
      expect(whats(toDos.asIf({id: null}).open), contains('Lift'));
      expect(toDos.asIf({id: null}).done, isEmpty);
      expect(toDos.done, hasLength(1));
    });
  });
}
