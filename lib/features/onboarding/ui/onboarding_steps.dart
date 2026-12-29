/// What each step of the first run says.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/models/model_catalog.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../app_lock/app_lock_controller.dart';
import '../../app_lock/ui/app_lock_screen.dart';
import '../../backup/backup_controller.dart';
import '../../backup/ui/restore_flow.dart';
import '../../capture/audio/wav.dart';
import '../../settings/device_fit.dart';
import '../../settings/model_bundle.dart';
import '../../settings/model_state_line.dart';
import '../../settings/ui/capture_mode_row.dart';
import '../../settings/ui/settings_parts.dart';
import '../onboarding_controller.dart';

const _gutters = EdgeInsets.symmetric(horizontal: MinuteSpace.gutter);

class AboutStep extends StatelessWidget {
  const AboutStep({super.key});

  static const _lines = [
    'Record a conversation, a talk, or a thought.',
    'It is transcribed and summarized on this phone.',
    'Nothing leaves this phone unless you set up an online model. There is no '
        'account.',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: _gutters,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Title('Minute writes down what was said.'),
          const SizedBox(height: MinuteSpace.xl),
          for (final (index, line) in _lines.indexed)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : MinuteSpace.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ItemMark(style: MinuteType.body),
                  const SizedBox(width: MinuteSpace.md),
                  Expanded(
                    child: Text(
                      line,
                      style: MinuteType.body.copyWith(color: colors.text),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The other way to begin, for someone who has just changed phones. Quiet, and
/// next to the action because it is asked instead of it.
class HaveBackup extends ConsumerWidget {
  const HaveBackup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(backupControllerProvider);
    return Padding(
      // Clear of what scrolls away above it.
      padding: _gutters.copyWith(top: MinuteSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          switch (state) {
            BackupIdle(notice: RestoreFailed(:final message)) => Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: MinuteType.secondary.copyWith(
                  color: MinuteTheme.colorsOf(context).alert,
                ),
              ),
            ),
            RestorePicking() => const _Quiet('Copying the file you choose.'),
            _ => const SizedBox.shrink(),
          },
          QuietAction(
            label: 'I have a backup',
            onTap: state is BackupIdle
                ? () => unawaited(restoreFromBackup(context))
                : null,
          ),
        ],
      ),
    );
  }
}

/// EVERY STATE: before the phone has answered, the rows name their jobs and
/// offer nothing. After that each is absent, downloading, checking, failed or
/// ready, in the words the Models screen uses.
class ModelsStep extends ConsumerWidget {
  const ModelsStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(setUpDownloadsProvider);
    final speech = downloads.speech;
    final canRecord = ref.watch(
      speechBundleProvider.select((s) => s.value?.phase == BundlePhase.ready),
    );
    final single = downloads.count == 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _gutters,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Title(switch (downloads.count) {
                1 => 'One download',
                2 => 'Two downloads',
                _ => 'Three downloads',
              }),
              const SizedBox(height: MinuteSpace.sm),
              _Quiet(
                single
                    ? 'It runs on your phone. It is downloaded once.'
                    : 'These run on your phone. They are downloaded once.',
              ),
            ],
          ),
        ),
        SettingsGroup(
          children: [
            _BundleRow(
              name: 'Speech',
              purpose: _tellsSpeakersApart(speech.value)
                  ? 'Turns speech into text and tells speakers apart. Needed '
                        'to record.'
                  : 'Turns speech into text. Needed to record.',
              note: canRecord && (speech.value?.needsDownload ?? false)
                  ? 'Only the part that tells speakers apart is missing. You '
                        'can record without it.'
                  : null,
              bundle: speech,
            ),
            if (downloads.offersSummaries)
              _BundleRow(
                name: 'Summaries',
                purpose: 'Writes summaries and titles.',
                bundle: downloads.summaries,
              )
            else
              const Padding(
                padding: settingsRowPadding,
                child: _Quiet('$summariesDoNotFit $worksWithoutSummaries'),
              ),
            if (downloads.offersSearch)
              _BundleRow(
                name: 'Search',
                purpose: 'Lets Ask find things by meaning.',
                bundle: downloads.search,
              ),
          ],
        ),
        const SizedBox(height: MinuteSpace.md),
        Padding(
          padding: _gutters,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Quiet(
                single
                    ? 'Minute chose this for this phone. You can change it in '
                          'Settings.'
                    : 'Minute chose these for this phone. You can change them '
                          'in Settings.',
              ),
              // Nothing to say it about once they are here.
              if (!downloads.areAllHere) ...[
                const SizedBox(height: MinuteSpace.sm),
                const _Quiet(
                  'Large downloads. Use Wi-Fi if your mobile data is limited.',
                ),
              ],
            ],
          ),
        ),
        // Large text needs the room above the action for the rows.
        if (stackedRows(context)) ...[
          const SizedBox(height: MinuteSpace.md),
          const LaterNote(),
        ],
      ],
    );
  }
}

/// Whether the speech download brings the speaker models. Nearly every phone's
/// does, so that is what is said until the phone has answered.
bool _tellsSpeakersApart(ModelBundle? speech) =>
    speech?.tiles.any((t) => t.spec.kind == ModelKind.speakerEmbedding) ?? true;

/// Said while going on would leave the speech model behind.
class LaterNote extends ConsumerWidget {
  const LaterNote({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final missing = ref.watch(
      speechBundleProvider.select((s) => s.value?.needsDownload ?? false),
    );
    if (!missing) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        MinuteSpace.xs,
      ),
      child: _Quiet(
        'You can also do this later. Record will download the speech model '
        'when you first use it.',
      ),
    );
  }
}

/// The way on without the downloads, while the action below is to fetch them.
/// Where [HaveBackup] is on the step before.
class NotNow extends ConsumerWidget {
  const NotNow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: _gutters,
    child: QuietAction(
      label: 'Not now',
      semanticLabel: 'Not now, go on without downloading',
      onTap: ref.read(onboardingControllerProvider.notifier).next,
    ),
  );
}

/// One job, what does it, and the way to get it.
class _BundleRow extends ConsumerWidget {
  const _BundleRow({
    required this.name,
    required this.purpose,
    required this.bundle,
    this.note,
  });

  final String name;
  final String purpose;

  /// What the state alone would get wrong.
  final String? note;
  final AsyncValue<ModelBundle?> bundle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final controller = ref.read(onboardingControllerProvider.notifier);
    final bundle = this.bundle.value;

    // Beside the name, or under everything when the text is too large to share
    // a line.
    final stacked = stackedRows(context);
    final fetching = bundle == null || !bundle.needsDownload
        ? null
        : (
            label: bundle.actionLabel,
            semanticLabel:
                '${bundle.actionLabel} $name, ${formatBytes(bundle.missingBytes)}',
            onTap: () => unawaited(controller.download(bundle)),
          );

    return Padding(
      padding: settingsRowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The height of the action, there or not, so a row does not jump
          // when its download starts.
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: MinuteMetrics.touchTarget,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: MinuteType.title.copyWith(color: colors.text),
                      ),
                      const SizedBox(height: MinuteSpace.xxs),
                      Text(
                        purpose,
                        style: MinuteType.secondary.copyWith(
                          color: colors.text,
                        ),
                      ),
                    ],
                  ),
                ),
                if (fetching case (
                  :final label,
                  :final semanticLabel,
                  :final onTap,
                ) when !stacked)
                  InlineAction(
                    label: label,
                    semanticLabel: semanticLabel,
                    endPadding: 0,
                    onTap: onTap,
                  ),
              ],
            ),
          ),
          const SizedBox(height: MinuteSpace.sm),
          switch ((bundle, this.bundle.hasError)) {
            (final bundle?, _) => ModelStateText(line: bundle.line),
            (null, true) => const ModelStateText(
              line: ModelStateLine(
                tag: 'UNKNOWN',
                detail:
                    "Couldn't read what is on this phone. Settings has every "
                    'download too.',
              ),
            ),
            // The line's room, for the moment it takes.
            (null, false) => const _Quiet(''),
          },
          if (note case final note?) ...[
            const SizedBox(height: MinuteSpace.xs),
            _Quiet(note),
          ],
          if (bundle != null && bundle.phase == BundlePhase.downloading)
            DownloadMeter(
              progress: bundle.progress,
              percent: true,
              onCancel: () => unawaited(controller.cancel(bundle)),
            ),
          if (fetching case (
            :final label,
            :final semanticLabel,
            :final onTap,
          ) when stacked)
            QuietAction(
              label: label,
              semanticLabel: semanticLabel,
              onTap: onTap,
            ),
        ],
      ),
    );
  }
}

/// The last two questions, each with its usual answer given, and an offer under
/// them that nobody has to answer.
class AudioStep extends ConsumerWidget {
  const AudioStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:keep, :after) = ref.watch(
      onboardingControllerProvider.select(
        (s) => (keep: s.keepAudio, after: s.transcribeAfter),
      ),
    );
    final controller = ref.read(onboardingControllerProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _gutters,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Title('Keep the audio?'),
              const SizedBox(height: MinuteSpace.xl),
              _Answer(
                title: 'Keep audio',
                detail:
                    'You can play recordings back, transcribe them again when '
                    'better models arrive, and teach Minute who is speaking. '
                    'About ${formatBytes(keptAudioBytesPerHour)} per hour.',
                selected: keep,
                onTap: () => controller.chooseAudio(keep: true),
              ),
              const SizedBox(height: MinuteSpace.sm),
              _Answer(
                title: 'Transcript only',
                detail:
                    'Audio is deleted once it is transcribed. Smallest '
                    'footprint. No playback and no second try.',
                selected: !keep,
                onTap: () => controller.chooseAudio(keep: false),
              ),
              const SizedBox(height: MinuteSpace.md),
              const _Quiet('Either way it stays on this phone.'),
              const SizedBox(height: MinuteSpace.xxl),
              const _Title('Transcribe when?'),
              const SizedBox(height: MinuteSpace.xl),
              _Answer(
                title: transcribeWhileRecording.title,
                detail: transcribeWhileRecording.detail,
                selected: !after,
                onTap: () => controller.chooseTranscription(after: false),
              ),
              const SizedBox(height: MinuteSpace.sm),
              _Answer(
                title: transcribeAfterRecording.title,
                detail: transcribeAfterRecording.detail,
                selected: after,
                onTap: () => controller.chooseTranscription(after: true),
              ),
              const SizedBox(height: MinuteSpace.md),
              const _Quiet('You can change both answers in Settings.'),
            ],
          ),
        ),
        const _LockOffer(),
      ],
    );
  }
}

/// The lock from Settings, for whoever wants it from the start.
///
/// EVERY STATE: off, on, no screen lock on this phone. While the phone's prompt
/// is up it stays on and takes no tap. One that was not passed turns it off
/// again, and the reason stands above Start.
class _LockOffer extends ConsumerStatefulWidget {
  const _LockOffer();

  @override
  ConsumerState<_LockOffer> createState() => _LockOfferState();
}

class _LockOfferState extends ConsumerState<_LockOffer> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Whoever is sent away to set a screen lock comes back with one.
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(screenLockProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wanted = ref.watch(
      onboardingControllerProvider.select((s) => s.appLock),
    );
    final hasScreenLock = ref.watch(screenLockProvider).value;

    return SettingsGroup(
      children: [
        // One that is wanted can always be taken back.
        if (hasScreenLock == false && !wanted)
          const _LockUnavailable()
        else
          SwitchRow(
            label: 'App lock',
            detail: wanted
                ? '$appLockPromise When you tap Start it asks once, to turn '
                      'this on.'
                : appLockPromise,
            value: wanted,
            onChanged: (on) => ref
                .read(onboardingControllerProvider.notifier)
                .chooseLock(on: on),
          ),
      ],
    );
  }
}

/// In place of a switch that could not be moved.
class _LockUnavailable extends StatelessWidget {
  const _LockUnavailable();

  @override
  Widget build(BuildContext context) => Padding(
    padding: settingsRowPadding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'App lock',
          style: MinuteType.body.copyWith(
            color: MinuteTheme.colorsOf(context).text,
          ),
        ),
        const SizedBox(height: MinuteSpace.xs),
        const _Quiet(appLockNeedsScreenLock),
      ],
    ),
  );
}

/// One of two answers. The chosen one is a tint step up, with an edge in the
/// brightest ink there is and the strong weight: luminance, never a hue.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  static const double _edge = 1.5;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: MinuteMotion.micro,
          // With the edge, the inset every panel has.
          padding: const EdgeInsets.all(MinuteSpace.lg - _edge),
          decoration: BoxDecoration(
            color: selected ? colors.ridge : colors.panel,
            borderRadius: MinuteRadius.surface,
            // There on both, so choosing one moves nothing.
            border: Border.all(
              color: selected ? colors.bright : colors.panel,
              width: _edge,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: (selected ? MinuteType.bodyStrong : MinuteType.body)
                    .copyWith(color: colors.text),
              ),
              const SizedBox(height: MinuteSpace.xs),
              Text(
                detail,
                style: MinuteType.secondary.copyWith(color: colors.mute),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      textScaler: MinuteType.displayScaler(context),
      style: MinuteType.display.copyWith(
        color: MinuteTheme.colorsOf(context).text,
      ),
    ),
  );
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: MinuteType.secondary.copyWith(
      color: MinuteTheme.colorsOf(context).mute,
    ),
  );
}
