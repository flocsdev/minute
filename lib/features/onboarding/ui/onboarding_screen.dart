// DESIGN BRIEF: someone who has just installed the app and has never been told
// what it will download, or what it does with the audio.
// LANGUAGE: instrument · live · candid → three plain screens of the instrument
// explaining itself. No tour, no illustration, no dots: a count, real sizes,
// and one action.
// Framework: Flutter
// Screen: First run

/// The first run: what this is, what it downloads, and whether it keeps audio.
/// The last step also offers the lock, which is a question only for some.
///
/// **Job:** settle the three things the app used to decide without saying.
/// **Hero:** the title of each step.
///
/// The way back, the count and the action stay where they are from one step to
/// the next. Only what is between them changes.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/scroll_edge_fade.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../backup/ui/restore_flow.dart';
import '../../settings/ui/settings_parts.dart';
import '../onboarding_controller.dart';
import 'onboarding_steps.dart';

class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final state = ref.watch(onboardingControllerProvider);
    final controller = ref.read(onboardingControllerProvider.notifier);
    final step = state.step;
    // From the first step on, so that the second knows its action as it opens.
    final downloads = ref.watch(setUpDownloadsProvider);
    final offersDownloads =
        step == OnboardingStep.models &&
        downloads.offersAll(chose: state.choseDownloads);

    return RestoreCover(
      child: PopScope(
        canPop: step == OnboardingStep.about,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) controller.back();
        },
        child: Scaffold(
          backgroundColor: colors.void_,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopLine(
                  step: step,
                  onBack: step == OnboardingStep.about ? null : controller.back,
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: enterDuration(context),
                    switchInCurve: MinuteMotion.enterCurve,
                    // Only the arriving one: two half-transparent pages of text
                    // over each other can be read as neither.
                    layoutBuilder: (arriving, _) =>
                        arriving ?? const SizedBox.shrink(),
                    // Three rows are more than a small phone shows at once.
                    child: ScrollEdgeFade(
                      key: ValueKey(step),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(
                          top: MinuteSpace.xxl,
                          bottom: MinuteSpace.sm,
                        ),
                        child: switch (step) {
                          OnboardingStep.about => const AboutStep(),
                          OnboardingStep.models => const ModelsStep(),
                          OnboardingStep.audio => const AudioStep(),
                        },
                      ),
                    ),
                  ),
                ),
                // Clear of what scrolls away above it.
                const SizedBox(height: MinuteSpace.sm),
                if (step == OnboardingStep.models && !stackedRows(context))
                  const LaterNote(),
                if (offersDownloads) const NotNow(),
                if (step == OnboardingStep.about) const HaveBackup(),
                if (state.failure case final failure?) _Failure(failure),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MinuteSpace.gutter,
                    MinuteSpace.sm,
                    MinuteSpace.gutter,
                    MinuteSpace.lg,
                  ),
                  child: ActionButton(
                    label: switch (step) {
                      OnboardingStep.about => 'Set up',
                      OnboardingStep.models when offersDownloads =>
                        'Download all ${formatBytes(downloads.missingBytes)}',
                      OnboardingStep.models => 'Continue',
                      OnboardingStep.audio => 'Start',
                    },
                    onTap: switch (step) {
                      _ when state.finishing => null,
                      OnboardingStep.audio => () => unawaited(
                        controller.finish(),
                      ),
                      OnboardingStep.models when offersDownloads =>
                        () => unawaited(controller.downloadAll()),
                      _ => controller.next,
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The way back, and how far along this is.
class _TopLine extends StatelessWidget {
  const _TopLine({required this.step, required this.onBack});

  final OnboardingStep step;

  /// Null on the first step, where there is nothing to go back to.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final count = OnboardingStep.values.length;
    return Padding(
      padding: const EdgeInsets.only(
        left: MinuteSpace.xs,
        top: MinuteSpace.sm,
        right: MinuteSpace.gutter,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: MinuteMetrics.touchTarget,
        ),
        child: Row(
          children: [
            if (onBack != null)
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back, size: 22),
                color: MinuteTheme.colorsOf(context).text,
                tooltip: 'Back',
                constraints: const BoxConstraints(
                  minWidth: MinuteMetrics.touchTarget,
                  minHeight: MinuteMetrics.touchTarget,
                ),
              ),
            const Spacer(),
            Semantics(
              // The page changes in place, so the count is what says it did.
              liveRegion: true,
              label: 'Step ${step.number} of $count',
              excludeSemantics: true,
              child: Text(
                '${step.number} / $count',
                style: MinuteType.label.copyWith(
                  color: MinuteTheme.colorsOf(context).mute,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why nothing moved, right above the action to try again with.
class _Failure extends StatelessWidget {
  const _Failure(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: MinuteSpace.gutter,
      vertical: MinuteSpace.xs,
    ),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: MinuteType.secondary.copyWith(
          color: MinuteTheme.colorsOf(context).alert,
        ),
      ),
    ),
  );
}
