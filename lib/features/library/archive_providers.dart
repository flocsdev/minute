/// What the Archive shows: which kind of conversation, and what a search finds.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../cleanup/summary_shape.dart';
import 'archive_search.dart';
import 'recording.dart';

/// The kind the Archive is narrowed to, or null for all of it.
///
/// For as long as the app runs and no longer: a filter somebody set last week
/// is a missing recording today.
final archiveKindProvider = NotifierProvider<ArchiveKind, SummaryShape?>(
  ArchiveKind.new,
);

class ArchiveKind extends Notifier<SummaryShape?> {
  @override
  SummaryShape? build() => null;

  void show(SummaryShape? kind) => state = kind;
}

/// The kinds to choose between in [all], or none when there is no choice.
///
/// The one already [chosen] stays whatever happened to its recordings, so that
/// a filter never holds with nothing on screen that says so.
List<SummaryShape> kindChoices(
  Iterable<RecordingSummary> all, {
  required SummaryShape? chosen,
}) {
  final present = {
    ?chosen,
    for (final summary in all) ?summary.recording.summaryShape,
  };
  final kinds = [
    for (final shape in SummaryShape.values)
      if (shape.plural != null && present.contains(shape)) shape,
  ];
  return kinds.length < 2 && chosen == null ? const [] : kinds;
}

/// The ones in [all] that are of [kind].
List<RecordingSummary> ofKind(
  List<RecordingSummary> all,
  SummaryShape? kind,
) => kind == null
    ? all
    : [
        for (final summary in all)
          if (summary.recording.summaryShape == kind) summary,
      ];

final archiveSearchProvider = Provider<ArchiveSearch>(
  (ref) => ArchiveSearch(ref.watch(appDatabaseProvider)),
);

typedef ArchiveQuery = ({String text, SummaryShape? kind});

/// What a query finds, and kept true while it is on screen: the archive stream
/// says when a recording is deleted, renamed, or has a new line in it.
final archiveResultsProvider = FutureProvider.autoDispose
    .family<ArchiveResults, ArchiveQuery>(
      (ref, query) async {
        final search = ref.watch(archiveSearchProvider);
        final all = await ref.watch(recordingsProvider.future);
        return search.search(query.text, among: ofKind(all, query.kind));
      },
      // Said at once. The next letter typed asks again.
      retry: (_, _) => null,
    );
