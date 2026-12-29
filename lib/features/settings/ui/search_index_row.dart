// DESIGN BRIEF: someone who just downloaded the search model and wants to know
// whether their old meetings can be found yet — and what reading them costs.
// LANGUAGE: instrument · live · candid → the row states when older recordings
// are read, and the note under it is a count, not a progress bar.

// Framework: Flutter
// Screen: Settings → Ask → Older recordings

/// **Job:** say how much of the archive search by meaning has read, and let
/// the user decide when it reads the rest.
///
/// A new recording is read as soon as it is finished, whatever this says. The
/// choice is only about the backlog — every recording made before the model
/// arrived — which on a long archive is minutes of work for the phone
/// (`docs/eng/11-semantic-search-plan.md` §0.9). Stated as *when*, with the
/// cost of each answer in the sheet, because that is the honest framing: both
/// read everything eventually.
///
/// The count is the one live thing here and it is text. No bar: a bar implies
/// the user should wait for it, and nothing is waiting — Ask works the whole
/// time, with keywords where meaning has not reached yet.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/tokens.dart';
import 'settings_parts.dart';

class SearchIndexRow extends ConsumerWidget {
  const SearchIndexRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policy =
        ref.watch(preferencesProvider).value?.searchBackfill ??
        SearchBackfill.anytime;
    final coverage = ref.watch(embeddingCoverageProvider).value;

    return ModeRow(
      label: 'Older recordings',
      answer: switch (policy) {
        SearchBackfill.anytime => 'Read any time',
        SearchBackfill.charging => 'Read while charging',
      },
      note: coverageNote(coverage),
      onTap: () => unawaited(_choose(context, ref, policy)),
    );
  }

  /// `412 of 600 recordings searchable by meaning`.
  ///
  /// Null while the count is unknown or the archive is empty: a line that says
  /// "0 of 0" says nothing.
  static String? coverageNote(EmbeddingCoverage? coverage) {
    if (coverage == null || coverage.total == 0) return null;
    final noun = coverage.total == 1 ? 'recording' : 'recordings';
    if (coverage.complete) {
      return coverage.total == 1
          ? 'Your recording is searchable by meaning'
          : 'All ${coverage.total} recordings searchable by meaning';
    }
    return '${coverage.indexed} of ${coverage.total} $noun searchable by '
        'meaning, the rest by keyword until then';
  }

  static Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    SearchBackfill current,
  ) async {
    final chosen = await showSettingsSheet<SearchBackfill>(
      context,
      title: 'Read older recordings',
      blurb:
          'New recordings are read as soon as they finish. This decides when '
          'the ones from before are.',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<SearchBackfill>(
            title: 'Any time the app is open',
            detail:
                'Search by meaning reaches all your recordings soonest. It pauses '
                'below $backfillFloor% battery unless the phone is charging.',
            selected: current == SearchBackfill.anytime,
            value: SearchBackfill.anytime,
          ),
          SheetOption<SearchBackfill>(
            title: 'Only while charging',
            detail:
                'No battery spent on the backlog. Older recordings are found '
                'by keyword until the phone has been on a charger with the app '
                'open.',
            selected: current == SearchBackfill.charging,
            value: SearchBackfill.charging,
          ),
        ],
      ),
    );

    if (chosen == null || chosen == current) return;
    await ref
        .read(preferencesStoreProvider)
        .put(PreferenceKey.searchBackfill, chosen.stored);
    // Moving to "any time" should start now, not at the next resume.
    if (chosen == SearchBackfill.anytime) {
      unawaited(
        ref
            .read(embeddingQueueProvider.future)
            .then((queue) => queue?.drain())
            .catchError((Object _) {}),
      );
    }
  }
}
