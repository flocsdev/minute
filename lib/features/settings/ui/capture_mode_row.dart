// DESIGN BRIEF: someone whose transcripts keep missing words, looking for the
// thing that would make them better.
// LANGUAGE: instrument · live · candid → the row states what will happen,
// and the sheet states the cost of each alternative as a fact.

// Framework: Flutter
// Screen: Settings → When transcription happens

/// **Job:** choose between a transcript that exists immediately and one that
/// had the machine to itself.
///
/// Stated as a *when*, not as a quality setting, because that is what it
/// honestly is. Deferred capture does not use a better algorithm and does not
/// move segment boundaries — the VAD cuts the same utterances either way. What
/// it changes is that nothing is decoding while the microphone is open, which
/// buys headroom for a larger model and removes the contention that makes a
/// long meeting throttle. Selling it as "more accurate" would be a promise the
/// mode cannot keep on its own.
///
/// The cost is stated in the same breath: the transcript is not there when the
/// recording ends, and the audio has to stay on the phone until it is.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/tokens.dart';
import 'settings_parts.dart';

/// The two answers, as the set-up and Settings both put them.
const transcribeWhileRecording = (
  title: 'While recording',
  detail: 'The transcript is ready the moment you stop.',
);
const transcribeAfterRecording = (
  title: 'After recording',
  detail:
      'Nothing is transcribed while the microphone is open, so long recordings '
      'put less load on the phone. The transcript arrives a few minutes later, '
      'and the audio is kept until it does.',
);

class CaptureModeRow extends ConsumerWidget {
  const CaptureModeRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final deferred =
        ref.watch(preferencesProvider).value?.deferredTranscription ?? false;

    final answer = deferred
        ? transcribeAfterRecording.title
        : transcribeWhileRecording.title;
    // Only the consequence the user has not already chosen to live with. A
    // standing note under the default reads as a warning about normal
    // behaviour.
    final note = deferred
        ? 'Audio is kept on the phone until the transcript is written'
        : null;

    return ModeRow(
      label: 'Runs',
      answer: answer,
      note: note,
      onTap: () => unawaited(_choose(context, ref, deferred: deferred)),
    );
  }

  static Future<void> _choose(
    BuildContext context,
    WidgetRef ref, {
    required bool deferred,
  }) async {
    final chosen = await showSettingsSheet<bool>(
      context,
      title: 'Transcription happens',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<bool>(
            title: transcribeWhileRecording.title,
            detail: transcribeWhileRecording.detail,
            selected: !deferred,
            value: false,
          ),
          SheetOption<bool>(
            title: transcribeAfterRecording.title,
            detail: transcribeAfterRecording.detail,
            selected: deferred,
            value: true,
          ),
        ],
      ),
    );

    if (chosen == null) return;
    await ref
        .read(preferencesStoreProvider)
        .put(PreferenceKey.deferredTranscription, chosen.toString());
  }
}
