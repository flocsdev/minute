// DESIGN BRIEF: someone who finished a meeting, waited for the summary, and
// wants to know why it took so long — or wants the polished transcript back.
// LANGUAGE: instrument · live · candid → the row states when the model runs,
// and the sheet states what each choice costs, in time, as a fact.

// Framework: Flutter
// Screen: Settings → Model cleanup

/// **Job:** choose whether the model rewrites every transcript, or only the
/// ones asked for.
///
/// Stated as a *when*, like `CaptureModeRow`, because that is the honest
/// framing: both choices clean every transcript of hesitations and apply the
/// correction list, for free, as it is written. What the model adds is the
/// rewriting rules cannot do — and it pays for it by generating the whole
/// transcript a token at a time, before the summary can start.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/tokens.dart';
import 'settings_parts.dart';

class CleanupModeRow extends ConsumerWidget {
  const CleanupModeRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final always =
        ref.watch(preferencesProvider).value?.llmCleanupAfterRecording ?? false;

    final answer = always ? 'After every recording' : 'When you ask';
    // Only the consequence the user chose to live with, as on the capture row.
    final note = always
        ? 'The summary waits until the model has rewritten the transcript'
        : null;

    return ModeRow(
      label: 'Rewrite transcripts',
      answer: answer,
      note: note,
      onTap: () => unawaited(_choose(context, ref, always: always)),
    );
  }

  static Future<void> _choose(
    BuildContext context,
    WidgetRef ref, {
    required bool always,
  }) async {
    final chosen = await showSettingsSheet<bool>(
      context,
      title: 'Model cleanup',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<bool>(
            title: 'When you ask',
            detail:
                'Hesitations and your corrections are fixed as you speak. '
                'The summary starts the moment you stop. “Clean up '
                "transcript” is in every recording's menu.",
            selected: !always,
            value: false,
          ),
          SheetOption<bool>(
            title: 'After every recording',
            detail:
                'The model rewrites the whole transcript first. On a '
                'phone that can take minutes for a meeting, and the '
                'summary waits for it.',
            selected: always,
            value: true,
          ),
        ],
      ),
    );

    if (chosen == null) return;
    await ref
        .read(preferencesStoreProvider)
        .put(PreferenceKey.llmCleanupAfterRecording, chosen.toString());
  }
}
