// DESIGN BRIEF: someone deciding whether to believe the claim on the box —
// often right before recording a conversation they would not want leaked.
// LANGUAGE: instrument · live · candid → plain language, not a legal
// document. Every exception named, with its current state, in one voice.

// Framework: Flutter
// Screen: Settings → Privacy

/// **Job:** state exactly what leaves this phone, and let the user change it.
/// **Hero:** the first sentence.
///
/// The on-device guarantee is the product's central claim, so this screen is
/// written as a disclosure rather than a settings page: the rule first, then
/// each exception by name with what it sends and whether it is on. Copy tracks
/// state — a privacy disclosure that reads "Off" while something is on is worse
/// than no disclosure at all.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/llm/online_provider.dart';
import '../../../core/result.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../agent/online_route.dart';
import '../online_controller.dart';
import 'settings_parts.dart';

class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final summarizedBy = ref.watch(onlineSummaryRouteProvider)?.recipient;
    return SettingsSubScreen(
      title: 'Privacy',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MinuteSpace.gutter,
            vertical: MinuteSpace.md,
          ),
          child: Text(
            summarizedBy == null
                ? 'Recordings, transcripts, and summaries stay on this phone. '
                      'Nothing is uploaded and there is no account.'
                : 'Audio stays on this phone, and there is no account. '
                      'Transcripts, and what is kept with them, are sent to '
                      '$summarizedBy, because it writes your summaries.',
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
        ),
        const SectionHeader(label: 'THE EXCEPTION'),
        const _OnlineRow(),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MinuteSpace.gutter,
            vertical: MinuteSpace.md,
          ),
          child: Text(
            'Model downloads are the only other network use, and they fetch '
            'files — they never send anything.',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
        ),
        const SectionHeader(label: 'READ, NOT SENT'),
        const _CalendarRow(),
      ],
    );
  }
}

/// Not an exception, because nothing leaves: the one thing Minute reads that
/// is not its own.
class _CalendarRow extends ConsumerWidget {
  const _CalendarRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reads = ref.watch(
      preferencesProvider.select((p) => p.value?.namesFromCalendar ?? false),
    );
    // The names of files are in what the model is shown.
    final alsoSeenBy = switch (ref.watch(onlineRouteProvider) ??
        ref.watch(onlineSummaryRouteProvider)) {
      OnlineRoute(canConnect: true, provider: OnlineProvider.anthropic) =>
        'Claude',
      final route? when route.canConnect => 'The model on ${route.recipient}',
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.md,
      ),
      child: _Disclosure(
        title: 'Calendar',
        detail: [
          if (reads) ...[
            'On. When a recording starts, Minute reads the titles and times of '
                "the events around it in the phone's calendar, and whether you "
                "declined them. It keeps one title, as the recording's name. "
                'The calendar is never sent.',
            if (alsoSeenBy != null)
              "$alsoSeenBy sees that name as it sees any other recording's.",
          ] else
            'Off. When on, Minute reads the titles and times of the events '
                "around the start of a recording in the phone's calendar, and "
                'whether you declined them, to name the recording. The '
                'calendar is never sent.',
        ].join(' '),
      ),
    );
  }
}

/// The one way out: the online model, while Ask or summaries use it.
class _OnlineRow extends ConsumerWidget {
  const _OnlineRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = ref.watch(onlineRouteProvider);
    final setup = ref.watch(onlineSetupProvider);
    final asks = route != null && route.canConnect;
    final writes = ref.watch(onlineSummaryRouteProvider) != null;
    final wantsToWrite = ref.watch(wantsOnlineSummariesProvider);
    final writesHere = ref.watch(llmReadinessProvider) == LlmReadiness.ready;
    final controller = ref.watch(onlineControllerProvider.notifier);
    void apply(Future<AppFailure?> change) =>
        unawaited(showFailure(ScaffoldMessenger.of(context), change));

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Disclosure(
            title: 'Online model',
            detail: [
              if (asks || writes)
                _on(setup, asks: asks, writes: writes)
              else
                _off(setup, isChosen: route != null || wantsToWrite),
              if (!writes && writesHere) 'Summaries are written on this phone.',
            ].join(' '),
          ),
          const SizedBox(height: MinuteSpace.xs),
          if (wantsToWrite)
            QuietAction(
              label: 'Stop writing summaries online',
              onTap: () => apply(controller.writeSummaries(online: false)),
            ),
          // For every key that is stored, whichever provider is in use: this is
          // where somebody comes to be rid of them.
          for (final provider in OnlineProvider.values)
            if (ref.watch(onlineSetupOfProvider(provider)).hasKey)
              QuietAction(
                label: provider == OnlineProvider.ownServer
                    ? 'Remove server key'
                    : 'Remove ${provider.label} key',
                onTap: () => apply(controller.removeKey(provider)),
              ),
          if (ref.watch(onlineSetupOfProvider(OnlineProvider.ownServer)).address
              != null)
            QuietAction(
              label: 'Remove server',
              onTap: () => apply(controller.removeServer()),
            ),
        ],
      ),
    );
  }

  static String _on(
    OnlineRoute setup, {
    required bool asks,
    required bool writes,
  }) => [
    'On.',
    if (asks)
      'Your questions, and the parts of transcripts, summaries and index '
          'pages the model opens to answer them, are sent to '
          '${setup.recipientAndHost}.',
    if (writes) ...[
      transcriptsAreSentTo(setup.recipientAndHost),
      'That is to summarize it and to read it for people and topics. Older '
          'recordings that still wait for either are sent too.',
    ],
    'Audio never is.',
    ...setup.caveats,
  ].join(' ');

  /// [isChosen] when Ask or summaries are set to go online and cannot yet.
  static String _off(OnlineRoute setup, {required bool isChosen}) => [
    switch (setup.address) {
      Err() => 'Off, because the address that is stored may not be used.',
      // Ask says so itself, at the first question.
      Ok() when setup.canConnect && isChosen =>
        'Off, because no model is chosen for ${setup.recipient}.',
      Ok() when setup.canConnect =>
        'Off, though ${setup.recipient} is set up.',
      Ok() when isChosen =>
        'Off, because no API key is stored for ${setup.recipient}.',
      null when isChosen => 'Off, because no server is set.',
      _ => 'Off.',
    },
    'When on, your questions, and the parts of transcripts, summaries and index '
        'pages the model opens to answer them, are sent to the provider you '
        'choose under Ask, in Settings. Writing summaries online is a choice of '
        'its own, and sends whole transcripts, each with '
        '$sentWithTranscript. Audio never is.',
  ].join(' ');
}

class _Disclosure extends StatelessWidget {
  const _Disclosure({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: MinuteType.body.copyWith(color: colors.text)),
        const SizedBox(height: MinuteSpace.xxs),
        Text(detail, style: MinuteType.secondary.copyWith(color: colors.mute)),
      ],
    );
  }
}
