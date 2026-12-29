// DESIGN BRIEF: someone who sees a word come out wrong in a new recording and
// wonders whether they once told the app to write it that way.
// LANGUAGE: instrument · live · candid → a list of the words themselves, as
// heard and as written, with the arrow the only machine mark between them.

// Framework: Flutter
// Screen: Settings → Corrections

/// **Job:** see every standing correction, and take one back.
/// **Hero:** the words.
///
/// Read and remove, not add: a correction is taught where the mistake is, in
/// the transcript (`correct_line_sheet.dart`), with the wrong word in front of
/// the person and not remembered.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/undo_bar.dart';
import '../../library/recording.dart';
import 'settings_parts.dart';

/// `Corrections  3 saved ›`.
class CorrectionsRow extends ConsumerWidget {
  const CorrectionsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsNavRow(
    label: 'Corrections',
    answer: switch (ref.watch(correctionsProvider)) {
      AsyncData(value: []) => 'None',
      AsyncData(:final value) => '${value.length} saved',
      AsyncError() => 'Could not be read',
      _ => '…',
    },
    builder: (_) => const CorrectionsScreen(),
  );
}

class CorrectionsScreen extends ConsumerWidget {
  const CorrectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsSubScreen(
    title: 'Corrections',
    children: switch (ref.watch(correctionsProvider)) {
      AsyncData(value: []) => const [
        _Passage(
          'When you correct a word in a transcript, you can choose to always '
          'make that change. Those appear here.',
        ),
      ],
      AsyncData(:final value) => [
        const _Passage('Changed in every new transcript.'),
        SettingsGroup(
          children: [
            for (final correction in value)
              _CorrectionRow(correction, key: ValueKey(correction.wrong)),
          ],
        ),
      ],
      AsyncError() => const [
        _Passage("Couldn't read your corrections. Go back and try again."),
      ],
      _ => const [],
    },
  );
}

class _Passage extends StatelessWidget {
  const _Passage(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
    child: Text(
      text,
      style: MinuteType.secondary.copyWith(
        color: MinuteTheme.colorsOf(context).mute,
      ),
    ),
  );
}

class _CorrectionRow extends ConsumerWidget {
  const _CorrectionRow(this.correction, {super.key});

  final Correction correction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final Correction(:wrong, :right) = correction;
    return Padding(
      // The control brings its own space, so the row is no taller than its
      // neighbours elsewhere in Settings.
      padding: const EdgeInsets.only(left: MinuteSpace.lg),
      child: Row(
        children: [
          Expanded(
            // One stop per correction, right before its Remove. Without it
            // the whole list is read out as one text.
            child: Semantics(
              container: true,
              label: '“$wrong” becomes “$right”',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: MinuteSpace.md),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: wrong),
                      TextSpan(
                        text: ' → ',
                        style: MinuteType.reading_.copyWith(color: colors.mute),
                      ),
                      TextSpan(text: right),
                    ],
                  ),
                  style: MinuteType.body.copyWith(color: colors.text),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            constraints: const BoxConstraints.tightFor(
              width: MinuteMetrics.touchTarget,
              height: MinuteMetrics.touchTarget,
            ),
            icon: const Icon(Icons.close, size: 20),
            color: colors.mute,
            onPressed: () => unawaited(_remove(context, ref)),
          ),
        ],
      ),
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(recordingRepositoryProvider);
    final CorrectionSnapshot? removed;
    try {
      removed = await repository.deleteCorrection(correction.wrong);
    } on Object catch (error, stack) {
      logError('cleanup', 'could not remove a correction', error, stack);
      messenger.showSnackBar(
        const SnackBar(
          content: Text("Couldn't remove that. It is still in use."),
        ),
      );
      return;
    }
    // Already gone: a second tap that landed before the row left.
    if (removed == null) return;
    final snapshot = removed;
    unawaited(MinuteHaptics.destructiveConfirmed());
    showUndoBar(
      messenger,
      said: 'Removed “${correction.wrong} → ${correction.right}”',
      failed: "Couldn't bring that correction back.",
      undo: () => repository.restoreCorrection(snapshot),
    );
  }
}
