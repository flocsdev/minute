// DESIGN BRIEF: someone who stored an API key months ago and now wants a
// question answered on the phone instead — without deleting their key.
// LANGUAGE: instrument · live · candid → the row states which machine will
// answer, and what leaves the phone if it is not this one.

// Framework: Flutter
// Screen: Settings → Ask

/// **Job:** say where Ask sends a question, and let that be changed.
///
/// This row exists because the answer used to be unchangeable. A stored API key
/// won unconditionally, so "keep my key but answer locally" was inexpressible —
/// the only way to get a local answer was to delete your credentials. Decision
/// M5 calls the API tier opt-in, and an opt-in you cannot opt back out of is
/// not one.
///
/// Three answers, and none names a provider: which one is a question of its own,
/// with a screen of its own (`online_model_screen.dart`). The Ask panel shows
/// the way there only while it matters, and the on-device models only while
/// questions stay here.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/tokens.dart';
import '../../agent/online_route.dart';
import 'online_model_screen.dart';
import 'settings_parts.dart';

class AskBackendRow extends ConsumerWidget {
  const AskBackendRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backend = ref.watch(
      preferencesProvider.select(
        (p) => p.value?.agentBackend ?? AgentBackend.automatic,
      ),
    );
    final setup = ref.watch(onlineSetupProvider);
    final route = ref.watch(onlineRouteProvider);
    final phoneCannot = ref.watch(phoneCannotAnswerProvider);

    return ModeRow(
      label: 'Answers from',
      answer: switch (backend) {
        AgentBackend.local => 'On this phone',
        AgentBackend.online => 'Online',
        AgentBackend.automatic when route != null => 'Automatic, now online',
        AgentBackend.automatic when phoneCannot => 'Automatic',
        AgentBackend.automatic => 'Automatic, now on this phone',
      },
      // Only said when it is true. A standing warning about a network call the
      // app is not making would be noise, and noise is how a real disclosure
      // stops being read.
      note: switch (route) {
        OnlineRoute(isComplete: true) =>
          'Questions and the transcript excerpts that answer them are sent to '
              '${route.recipient}',
        OnlineRoute() =>
          'The online model below is not set up. Until it is, answers will '
              'fail.',
        null when backend == AgentBackend.automatic && phoneCannot =>
          'This phone has too little memory to answer by itself. Set up the '
              'online model below to ask questions.',
        null => null,
      },
      onTap: () => unawaited(
        _choose(
          context,
          ref,
          backend: backend,
          setup: setup,
          phoneCannot: phoneCannot,
          summariesGoOnline: ref.read(onlineSummaryRouteProvider) != null,
        ),
      ),
    );
  }

  static Future<void> _choose(
    BuildContext context,
    WidgetRef ref, {
    required AgentBackend backend,
    required OnlineRoute setup,
    required bool phoneCannot,
    required bool summariesGoOnline,
  }) async {
    final chosen = await showSettingsSheet<AgentBackend>(
      context,
      title: 'Answers come from',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<AgentBackend>(
            title: 'Automatic',
            detail: switch (phoneCannot) {
              false => 'On this phone, because it can run a model of its own',
              true when setup.isComplete =>
                'Online, because this phone has too little memory to answer by '
                    'itself',
              true =>
                'Online once a model is set up, because this phone has too '
                    'little memory to answer by itself',
            },
            selected: backend == AgentBackend.automatic,
            value: AgentBackend.automatic,
          ),
          SheetOption<AgentBackend>(
            title: 'On this phone',
            detail: summariesGoOnline
                ? 'Questions stay on the phone. Transcripts are still sent to '
                      '${setup.recipient} for their summaries.'
                : 'Nothing leaves the phone, even with a key stored',
            selected: backend == AgentBackend.local,
            value: AgentBackend.local,
          ),
          SheetOption<AgentBackend>(
            title: 'Online',
            detail: setup.isComplete
                ? 'Your questions and the excerpts that answer them are sent '
                      'to ${setup.recipient}'
                : 'Anthropic, OpenAI, OpenRouter or a server of your own. You '
                      'set it up after choosing this',
            selected: backend == AgentBackend.online,
            value: AgentBackend.online,
          ),
        ],
      ),
    );

    if (chosen == null || !context.mounted) return;
    await ref.read(preferencesStoreProvider).putAgentBackend(chosen);
    // Without the rest of it, every answer would fail.
    if (chosen != AgentBackend.online || setup.isComplete) return;
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const OnlineModelScreen()),
    );
  }
}
