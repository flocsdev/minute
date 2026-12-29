// DESIGN BRIEF: someone whose archive is full of "Recognized Voice 37", each
// heard once for a few seconds, who would like them gone and is not sure what
// goes with them.
// LANGUAGE: instrument · live · candid → a count and what is counted; one
// question that says what stays, and how long there is to change your mind.

// Framework: Flutter
// Screen: Settings → Speakers → Tidy voices

/// **Job:** remove the voices that were founded on a few seconds of speech.
/// **Hero:** the count — `23 heard for under 8 seconds`.
///
/// STATES: nothing to tidy, or a job is holding the voices — not shown. Some —
/// the row. Tapped — the question, which names the count, what stays, and when
/// it becomes final. Removed — the Undo bar. Failed — what happened, in the
/// same place, with nothing changed.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/result.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/undo_bar.dart';
import '../../speakers/stray_voices.dart';
import '../../speakers/voice_tidy_controller.dart';
import 'settings_parts.dart';

/// Whether the Speakers panel has a Tidy row to show, for the reason
/// `watchShowsVoicesRow` gives.
bool watchShowsTidyRow(WidgetRef ref) => ref.watch(tidyOfferProvider) != null;

class TidyVoicesRow extends ConsumerWidget {
  const TidyVoicesRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strays = ref.watch(tidyOfferProvider);
    if (strays == null) return const SizedBox.shrink();
    return ModeRow(
      label: 'Tidy voices',
      answer: tidyWords(strays).answer,
      onTap: () => unawaited(_tidy(context, ref, strays)),
    );
  }

  Future<void> _tidy(
    BuildContext context,
    WidgetRef ref,
    StrayVoices strays,
  ) async {
    // Taken now: the row goes when the last stray does, and also when a job
    // starts behind the question.
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(voiceTidyProvider);

    if (await _confirm(context, tidyWords(strays)) != true) return;
    switch (await controller.tidy()) {
      case Err(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
      case Ok(:final value):
        showUndoBar(
          messenger,
          said: '${formatCount(value.count, 'voice', 'voices')} removed',
          failed: "Couldn't bring the voices back. Nothing was changed.",
          undo: () => controller.undo(value),
        );
    }
  }

  static Future<bool?> _confirm(BuildContext context, TidyWords words) =>
      showDialog<bool>(
        context: context,
        builder: (context) {
          final colors = MinuteTheme.colorsOf(context);
          final body = MinuteType.secondary.copyWith(color: colors.mute);
          return AlertDialog(
            backgroundColor: colors.panel,
            scrollable: true,
            title: Text(
              '${words.action}?',
              style: MinuteType.body.copyWith(color: colors.text),
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(words.what, style: body),
                const SizedBox(height: MinuteSpace.md),
                Text(
                  'You can undo this until the message at the bottom goes '
                  'away.',
                  style: body,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text('Cancel', style: TextStyle(color: colors.mute)),
              ),
              TextButton(
                onPressed: () {
                  unawaited(MinuteHaptics.destructiveConfirmed());
                  Navigator.of(context).pop(true);
                },
                child: Text(
                  'Remove',
                  semanticsLabel: words.action,
                  style: TextStyle(color: colors.alert),
                ),
              ),
            ],
          );
        },
      );
}

/// What the row and its question say, as plain data like `voicesLines`.
///
/// `action` is the question without its mark, and what a screen reader calls
/// the button that does it.
typedef TidyWords = ({String answer, String action, String what});

TidyWords tidyWords(StrayVoices strays) {
  final span = switch (strays.floor) {
    final floor? => 'under ${floor.inSeconds} seconds',
    null => 'only a few seconds',
  };
  return (
    answer: '${strays.count} heard for $span',
    action: 'Remove ${formatCount(strays.count, 'voice', 'voices')}',
    what: strays.count == 1
        ? 'It was never named and was heard for $span in total. Its lines '
              'stay in the transcripts, without a name.'
        : 'They were never named and each was heard for $span in total. Their '
              'lines stay in the transcripts, without a name.',
  );
}
