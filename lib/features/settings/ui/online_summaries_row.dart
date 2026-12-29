// DESIGN BRIEF: someone who trusts the model they set up for Ask with more than
// questions, or whose phone cannot write a summary at all.
// LANGUAGE: instrument · live · candid → the row says who is sent what, in full,
// for as long as it is on, and what is missing when it can do nothing.

// Framework: Flutter
// Screen: Settings → Online summaries, and Online model

/// **Job:** have the online model write summaries, and read recordings for the
/// people and topics in them.
///
/// Its own choice, and off until somebody makes it. Ask sends what answers a
/// question; this sends every transcript, whole and unasked (decision M37).
///
/// STATES: off · off and not set up, with what is missing, and the way to set it
/// up · on, with who is sent the transcripts · on and no longer set up, with
/// what is missing, and that nothing is sent · on and refused, with why this
/// phone wrote the last one · turned off by a change of provider or server,
/// which is said until the screen is left.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/result.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../agent/online_route.dart';
import '../online_controller.dart';
import 'settings_parts.dart';

class OnlineSummariesRow extends ConsumerWidget {
  const OnlineSummariesRow({
    required this.onSetUp,
    this.besideSetup = false,
    super.key,
  });

  /// Leads to what is missing: the Online model screen, or on that screen itself
  /// the sheet for it.
  final VoidCallback onSetUp;

  /// On the Online model screen, which says by itself who is sent what, and
  /// has the rows for what is missing right above.
  final bool besideSetup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(wantsOnlineSummariesProvider);
    final setup = ref.watch(onlineSetupProvider);
    final stopped = ref.watch(summariesStoppedProvider);
    final trouble = ref.watch(onlineSummaryTroubleProvider);
    // Watched, though nothing here changes with it: it is dropped as soon as
    // nobody does, and the sheet stays open for longer than that.
    final controller = ref.watch(onlineControllerProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModeRow(
          label: 'Online summaries',
          answer: on ? 'On' : 'Off',
          note: noteFor(
            setup,
            on: on,
            stopped: stopped,
            trouble: trouble,
            sayWhatIsSent: !besideSetup,
          ),
          // There is nothing to choose before it can be on. One that is on can
          // always be turned off.
          onTap: on || setup.isComplete
              ? () => unawaited(_choose(context, ref, controller, on: on))
              : onSetUp,
        ),
        if (on && !setup.isComplete && !besideSetup)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MinuteSpace.lg,
              0,
              MinuteSpace.lg,
              MinuteSpace.md,
            ),
            child: QuietAction(
              label: 'Set up the online model',
              onTap: onSetUp,
            ),
          ),
      ],
    );
  }

  /// Who is sent what, or what is missing. Nothing while it is merely off.
  /// Public for the widget test.
  ///
  /// [stopped] is what turned it off when nobody asked for that, and [trouble]
  /// why the phone wrote the last summary while it was on.
  static String? noteFor(
    OnlineRoute setup, {
    required bool on,
    SummariesStopped? stopped,
    AppFailure? trouble,
    bool sayWhatIsSent = true,
  }) => switch ((on, setup.missing)) {
    (false, final missing) when stopped != null => [
      'Turned off, because the ${stopped.what} changed.',
      if (missing == null)
        'Turn it on again to have ${setup.recipient} write summaries.'
      else
        missing,
    ].join(' '),
    (true, null) when trouble != null || sayWhatIsSent => [
      if (trouble != null)
        'The last summary was written on this phone instead. '
            '${trouble.message}',
      if (sayWhatIsSent)
        '${transcriptsAreSentTo(setup.recipientAndHost)} Audio never is.',
    ].join(' '),
    (true, null) => null,
    (true, final missing?) =>
      'Nothing is sent, because the online model is not set up. $missing',
    (false, null) => null,
    (false, final missing?) => 'Needs the online model. $missing',
  };

  static Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    OnlineController controller, {
    required bool on,
  }) async {
    final setup = ref.read(onlineSetupProvider);
    final phoneCan = ref.read(llmReadinessProvider) == LlmReadiness.ready;
    final messenger = ScaffoldMessenger.of(context);
    final chosen = await showSettingsSheet<bool>(
      context,
      title: 'Online summaries',
      blurb:
          'Separate from Ask, which has its own choice. Audio never '
          'leaves the phone.',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<bool>(
            title: 'On',
            detail: [
              transcriptsAreSentTo(setup.recipientAndHost),
              'That happens when a recording is finished, and also to older '
                  'ones still waiting for a summary or to be read for the '
                  'Index.',
              ...setup.caveats,
              if (phoneCan)
                'When ${setup.recipient} cannot be reached, this phone writes '
                    'the summary.'
              else
                'When ${setup.recipient} cannot be reached, the summary waits.',
            ].join(' '),
            selected: on,
            value: true,
          ),
          SheetOption<bool>(
            title: 'Off',
            detail: phoneCan
                ? 'Summaries are written on this phone, and nothing is sent '
                      'for them'
                : 'No transcript is sent for a summary. This phone cannot '
                      'write one itself as it is now.',
            selected: !on,
            value: false,
          ),
        ],
      ),
    );

    if (chosen == null || chosen == on) return;
    await showFailure(messenger, controller.writeSummaries(online: chosen));
  }
}
