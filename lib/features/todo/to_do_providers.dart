/// The to-do list's object graph. `bootstrap.dart` re-exports it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import 'to_do.dart';
import 'to_do_repository.dart';

final toDoRepositoryProvider = Provider<ToDoRepository>(
  (ref) => ToDoRepository(ref.watch(appDatabaseProvider)),
);

final toDoNotesProvider = StreamProvider.autoDispose<List<ToDoNote>>(
  (ref) => ref.watch(toDoRepositoryProvider).watchNotes(),
);

/// What was ticked off anywhere. The list and a recording's own page both read
/// it, which is what makes a tick in one show in the other.
final doneToDosProvider = StreamProvider.autoDispose<Map<ToDoId, DateTime>>(
  (ref) => ref.watch(toDoRepositoryProvider).watchDone(),
);

/// Loading until both have been read. An open to-do that turns out to be done
/// would otherwise show for a moment as something to do.
final toDosProvider = Provider.autoDispose<AsyncValue<ToDos>>((ref) {
  final notes = ref.watch(toDoNotesProvider);
  final done = ref.watch(doneToDosProvider);
  return switch ((notes, done)) {
    (AsyncData(value: final notes), AsyncData(value: final done)) => AsyncData(
      ToDos.of(notes, done: done),
    ),
    (AsyncError(:final error, :final stackTrace), _) ||
    (
      _,
      AsyncError(:final error, :final stackTrace),
    ) => AsyncError(error, stackTrace),
    _ => const AsyncLoading(),
  };
});
