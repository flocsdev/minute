// DESIGN BRIEF: someone who changed the speaker model, or whose old one was
// retired, and has just found that a colleague they named months ago comes
// back as "Recognized Voice 9".
// LANGUAGE: instrument · live · candid → a count of the voices this model
// knows and the ones it doesn't, in words; one quiet action that fixes it, and
// a line that says what it read and what it could not.

// Framework: Flutter
// Screen: Settings → Speakers → Voices

/// **Job:** say whether the selected speaker model knows the archive's
/// voices, and teach it the ones it doesn't.
/// **Hero:** the count line — `3 voices CAM++ doesn't know yet`.
///
/// Voices are learned per model (`voice_learning_service.dart`), so a model
/// change is the moment people stop being recognised, and nothing else on
/// screen would say so: the next recording would simply be full of new
/// placeholders. This row is the one place that knows, and it states the
/// fact rather than a feeling about it.
///
/// Quiet, not bright. The Speakers panel's primary action, when there is one,
/// is fetching a model; learning is a follow-up a user may not want — a voice
/// is also learned the next time it is heard and named.
///
/// STATES: no model — not shown (the picker row above says so). Nobody known
/// yet — not shown. All known — one reading line. Some unknown — the count
/// and the action. Running — `Learning voices, 3 of 12 recordings read`, text,
/// no bar: nothing waits on it. Stopped for a recording — what it learned and
/// *Continue*. Finished — what it learned and what it could not, *Done*.
/// Failed — `FAILED` and the reason, in `alert`, with *Try again*.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../library/recording_repository.dart';
import '../../speakers/voice_learning_controller.dart';
import '../../speakers/voice_learning_service.dart';
import 'settings_parts.dart';

/// Whether the Speakers panel has a Voices row to show — asked by the panel
/// rather than answered with an empty widget, so no rule is drawn above
/// nothing.
bool watchShowsVoicesRow(WidgetRef ref) {
  final coverage = ref.watch(voiceCoverageProvider).value;
  if (coverage == null) return false;
  return coverage.total > 0 ||
      ref.watch(voiceLearningProvider) is! VoiceLearningIdle;
}

class VoicesRow extends ConsumerWidget {
  const VoicesRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coverage = ref.watch(voiceCoverageProvider).value;
    final model = ref.watch(speakerModelSpecProvider).value?.displayName;
    final job = ref.watch(voiceLearningProvider);
    if (coverage == null || model == null) return const SizedBox.shrink();

    final controller = ref.read(voiceLearningProvider.notifier);
    final lines = voicesLines(coverage, model, job);
    return Padding(
      padding: settingsRowPadding,
      child: _Body(
        lines: lines,
        actions: [
          switch (job) {
            VoiceLearningRunning() => null,
            VoiceLearningFinished(:final outcome) when outcome.stoppedEarly =>
              QuietAction(
                label: 'Continue',
                onTap: () => unawaited(controller.start()),
              ),
            VoiceLearningFinished() => QuietAction(
              label: 'Done',
              onTap: controller.dismiss,
            ),
            VoiceLearningFailed() => QuietAction(
              label: 'Try again',
              onTap: () => unawaited(controller.start()),
            ),
            VoiceLearningIdle() when coverage.unknown > 0 => QuietAction(
              label: 'Learn them from kept audio',
              onTap: () => unawaited(controller.start()),
            ),
            VoiceLearningIdle() => null,
          },
        ].nonNulls.toList(),
      ),
    );
  }
}

/// What the row says, as plain data — so the wording is testable without a
/// widget.
typedef VoicesLines = ({String headline, String? detail, bool failed});

VoicesLines voicesLines(
  VoiceCoverage coverage,
  String model,
  VoiceLearningState job,
) {
  final known = coverage.total - coverage.unknown;
  return switch (job) {
    VoiceLearningRunning(:final done, :final total) => (
      headline: total == 0
          ? 'Finding the voices to learn'
          : 'Learning voices, $done of '
                '${formatCount(total, 'recording', 'recordings')} read',
      detail: 'Carries on while you use the app, and stops for a recording',
      failed: false,
    ),
    // Nothing to read is its own answer, not "learned 0 from 0".
    VoiceLearningFinished(:final outcome)
        when outcome.recordingsRead == 0 && !outcome.stoppedEarly =>
      (
        headline: 'No kept audio has these voices in it',
        detail:
            '$model will learn each one the next time it is heard and named.',
        failed: false,
      ),
    VoiceLearningFinished(:final outcome) => (
      headline: outcome.stoppedEarly
          ? 'Stopped for a recording after learning '
                '${formatCount(outcome.learned, 'voice', 'voices')}'
          : 'Learned ${formatCount(outcome.learned, 'voice', 'voices')} from '
                '${formatCount(outcome.recordingsRead, 'recording', 'recordings')}',
      detail: _unlearnedLine(outcome, model),
      failed: false,
    ),
    VoiceLearningFailed(:final message) => (
      headline: "Couldn't learn voices. $message",
      detail: 'Nothing was changed.',
      failed: true,
    ),
    VoiceLearningIdle() when coverage.unknown > 0 => (
      headline:
          "${formatCount(coverage.unknown, 'voice', 'voices')} $model doesn't "
          'know yet'
          '${coverage.unknownNamed > 0 ? ', ${coverage.unknownNamed} named by you' : ''}',
      detail:
          'Each speaker model learns voices its own way. Minute can learn '
          'them again from recordings that kept their audio, or as it hears '
          'them.',
      failed: false,
    ),
    VoiceLearningIdle() => (
      headline:
          '${formatCount(known, 'voice', 'voices')} known to $model'
          '${coverage.named > 0 ? ', ${coverage.named} named' : ''}',
      detail: null,
      failed: false,
    ),
  };
}

String? _unlearnedLine(VoiceLearningOutcome outcome, String model) {
  if (outcome.unlearned == 0 || outcome.stoppedEarly) return null;
  // Candid about why, because "learned 2" with nothing else invites the
  // question of the other three.
  return '${formatCount(outcome.unlearned, 'voice', 'voices')} still unknown '
      "to $model — not in any kept audio, or their lines didn't sound like "
      'one person. Each is learned the next time it is heard.';
}

class _Body extends StatelessWidget {
  const _Body({required this.lines, required this.actions});

  final VoicesLines lines;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final detail = lines.detail;
    return Semantics(
      container: true,
      label: ['Voices', lines.headline, ?detail].join('. '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            // Label over answer, always: the answer is a sentence, and beside
            // the label it would wrap into a ragged right-aligned column.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Voices',
                  style: MinuteType.body.copyWith(color: colors.mute),
                ),
                const SizedBox(height: MinuteSpace.xxs),
                Text(
                  lines.headline,
                  style: MinuteType.body.copyWith(
                    color: lines.failed ? colors.alert : colors.text,
                  ),
                ),
              ],
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: MinuteSpace.xxs),
            ExcludeSemantics(
              child: Text(
                detail,
                style: MinuteType.secondary.copyWith(color: colors.mute),
              ),
            ),
          ],
          ...actions,
        ],
      ),
    );
  }
}
