/// The record bar, wired.
///
/// Separated from [RecordBar] so the bar stays a dumb, previewable widget and
/// this holds the Riverpod reads, the haptics, and the navigation to the
/// recording screen.
///
/// Every recording starts here. What asks for one outside the app, such as the
/// tile on Android and Shortcuts on iOS, presses this control ([QuickStart])
/// instead of starting one of its own, so whoever mounts it keeps it mounted.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/result.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/system_settings.dart';
import '../../../shared/widgets/record_bar.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../settings/ui/models_screen.dart';
import '../capture_controller.dart';
import '../capture_session.dart';
import '../quick_start.dart';
import 'recording_screen.dart';

class RecordControl extends ConsumerStatefulWidget {
  const RecordControl({this.onGoToRecordings, super.key});

  /// The way to Record, on a screen whose primary action is another one, and
  /// null where Record is.
  ///
  /// Nothing here offers to start a recording there: what is left is the state
  /// of one that exists, and why one failed or ended. It stays mounted all the
  /// same, because it is also what opens the recording screen.
  final VoidCallback? onGoToRecordings;

  @override
  ConsumerState<RecordControl> createState() => _RecordControlState();
}

class _RecordControlState extends ConsumerState<RecordControl> {
  /// The recording screen is open, or on its way.
  bool _presenting = false;

  /// This recording has had its screen. It opens by itself once, and stays
  /// away when somebody hides it: the state changes with every tick of the
  /// clock, and each of those would bring it back.
  bool _presented = false;

  /// A recording was asked for and has not begun or failed yet. The state says
  /// so only once the work before it is under way, and a second press in
  /// between would start a second one.
  bool _starting = false;

  late final VoidCallback _stopServing;

  bool get _offersToRecord => widget.onGoToRecordings == null;

  static const double _bandShareOfScreen = 0.4;

  @override
  void initState() {
    super.initState();
    _stopServing = ref
        .read(quickStartProvider)
        .serve(() => unawaited(_onQuickStart()));
  }

  @override
  void dispose() {
    _stopServing();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(captureControllerProvider);

    // The recording screen is full-screen and owns the session while it is up.
    // Pushed from here rather than from the tap handler: between the tap and
    // the recording there may be a download, and nothing to show until it is
    // over.
    ref.listen<RecordUiState>(captureControllerProvider, (previous, next) {
      if (next.onPress != RecordPress.open) {
        _presented = false;
      } else if (!_presented) {
        unawaited(_present());
      }
    });

    final (label, mode, semantic) = switch (state) {
      RecordIdle() => ('Record', RecordBarMode.idle, null),

      RecordFailed(:final message, recordingEnded: true) => (
        'Record',
        RecordBarMode.idle,
        'Record. Starts recording. Last recording: $message',
      ),

      RecordFailed(:final message) => (
        'Record',
        RecordBarMode.idle,
        'Record. Starts recording. Last attempt: $message',
      ),

      // 226 MiB is not instant, and pretending otherwise reads as a hang.
      // Real byte counts, never a bare percentage.
      RecordDownloadingModel(
        :final modelName,
        :final receivedBytes,
        :final totalBytes,
      ) =>
        (
          'Downloading ${formatBytes(receivedBytes)} '
              'of ${formatBytes(totalBytes)}',
          RecordBarMode.busy,
          'Downloading $modelName',
        ),

      RecordPreparing() => (
        'Getting ready…',
        RecordBarMode.busy,
        'Loading the speech model',
      ),

      RecordCapturing(:final capture) => switch (capture.status) {
        CaptureStatus.starting => (
          'Starting…',
          RecordBarMode.live,
          'Starting to record',
        ),
        CaptureStatus.recording => (
          'REC  ${formatClock(capture.elapsed)}',
          RecordBarMode.live,
          'Recording, ${formatClock(capture.elapsed)}. Opens the recording '
              'screen.',
        ),
        CaptureStatus.paused || CaptureStatus.interrupted => (
          'Paused at ${formatClock(capture.elapsed)}',
          RecordBarMode.paused,
          'Paused at ${formatClock(capture.elapsed)}. Opens the recording '
              'screen.',
        ),
        CaptureStatus.finishing => (
          'Saving…',
          RecordBarMode.busy,
          'Saving the recording',
        ),
        CaptureStatus.discarding => (
          'Discarding…',
          RecordBarMode.busy,
          'Discarding the recording',
        ),
        _ => ('Record', RecordBarMode.idle, null),
      },
    };
    final barShown = _offersToRecord || mode != RecordBarMode.idle;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Directly above the bar that was tapped, and on the other tab as well:
        // a recording can end by itself while somebody is asking. A panel
        // arriving is a panel expanding, as in the import tray.
        Unfolding(
          child: switch (state) {
            // At large text on a small phone the band scrolls inside its share
            // of the screen, and never pushes out Record or the tabs.
            final RecordFailed failed => ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    MediaQuery.sizeOf(context).height * _bandShareOfScreen,
              ),
              child: SingleChildScrollView(
                child: _FailureBand(
                  failed,
                  onGoToRecordings: widget.onGoToRecordings,
                ),
              ),
            ),
            _ => const SizedBox(width: double.infinity),
          },
        ),
        // Animated when a recording begins or ends, and not when the tab
        // changes, which changes everything else at once: hence the key.
        Unfolding(
          key: ValueKey(_offersToRecord),
          child: AnimatedSwitcher(
            duration: enterDuration(context),
            reverseDuration: MinuteMotion.exit,
            switchInCurve: MinuteMotion.enterCurve,
            switchOutCurve: MinuteMotion.exitCurve,
            child: barShown
                ? RecordBar(
                    mode: mode,
                    label: label,
                    semanticLabel: semantic,
                    compact: !_offersToRecord,
                    onTap: mode == RecordBarMode.busy ? null : _onTap,
                  )
                // Without a key of its own the switcher takes it for the bar,
                // and drops the bar instead of fading it.
                : const SizedBox(
                    key: ValueKey('no bar'),
                    width: double.infinity,
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> _onTap() async {
    final press = ref.read(captureControllerProvider).onPress;
    // A bar that is fading out can still be tapped, and its recording is over.
    // That tap was for the recording there was, not for a new one.
    if (press == RecordPress.start && !_offersToRecord) return;
    await _press(press);
  }

  /// Record was pressed outside the app. That is not a tap on this bar, so it
  /// counts on Ask too, where the bar offers nothing.
  Future<void> _onQuickStart() async {
    if (!mounted) return;
    final press = ref.read(captureControllerProvider).onPress;
    if (press == RecordPress.start) {
      // The keyboard hides the bar, which is what says that a model is loading.
      FocusManager.instance.primaryFocus?.unfocus();
    }
    await _press(press);
    if (press != RecordPress.start || !mounted) return;

    // Why there is no recording is said here, and here may be covered by the
    // page the user was on. To them it would look as if they were recorded.
    if (ref.read(captureControllerProvider) is RecordFailed) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _press(RecordPress press) async {
    switch (press) {
      case RecordPress.none:
        return;
      case RecordPress.open:
        await _present();
      case RecordPress.start:
        if (_starting) return;
        _starting = true;
        try {
          // The haptic lands with the state change, before the model load
          // finishes — users judge responsiveness by the first feedback, not
          // the last.
          await MinuteHaptics.recordingStarted();
          await ref.read(captureControllerProvider.notifier).start();
        } finally {
          _starting = false;
        }
    }
  }

  Future<void> _present() async {
    if (_presenting || !mounted) return;
    _presenting = true;
    _presented = true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const RecordingScreen(),
      ),
    );
    _presenting = false;
  }
}

/// Why the last press of Record did not become a recording, or why the
/// recording ended by itself, and the way out.
///
/// It stays until it is dismissed or Record is tapped again. Someone who set
/// the phone down on the table has to find it when they look back, so it does
/// not time out.
class _FailureBand extends ConsumerWidget {
  const _FailureBand(this.failed, {required this.onGoToRecordings});

  final RecordFailed failed;

  /// Null where Record is right underneath.
  final VoidCallback? onGoToRecordings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final failure = failed.failure;
    final what = failed.recordingEnded ? 'Recording ended' : "Couldn't record";
    // The message says what to do, and that ends with Record or with the
    // recording itself. Two failures have somewhere to go first.
    final actions = [
      ?switch (failure.kind) {
        FailureKind.permissionDenied => QuietAction(
          label: 'Open Settings',
          onTap: () => unawaited(
            openSystemSettings(context, toAllow: 'the microphone'),
          ),
        ),
        FailureKind.modelMissing => QuietAction(
          label: 'Open Models',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (context) =>
                  const ModelsScreen(initialFilter: ModelFilter.speech),
            ),
          ),
        ),
        _ => null,
      },
      if (onGoToRecordings case final go?)
        QuietAction(
          label: 'Go to Recordings',
          onTap: () {
            // With large text this is a scroll away from the top of the band,
            // which is what has to be in view on the other tab.
            Scrollable.of(context).position.jumpTo(0);
            go();
          },
        ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.md,
        MinuteSpace.gutter,
        // The bar brings the rest.
        onGoToRecordings == null ? MinuteSpace.xs : MinuteSpace.sm,
      ),
      child: Panel(
        accent: colors.alert,
        // The dismiss target supplies its own space at the top and the right.
        padding: const EdgeInsets.fromLTRB(
          MinuteSpace.md,
          MinuteSpace.xs,
          MinuteSpace.xs,
          MinuteSpace.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    // Spoken with the message below, as one announcement.
                    child: ExcludeSemantics(
                      child: Tag(what.toUpperCase(), tone: colors.alert),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: ref
                      .read(captureControllerProvider.notifier)
                      .dismissFailure,
                  iconSize: 21,
                  color: colors.mute,
                  constraints: const BoxConstraints(
                    minWidth: MinuteMetrics.touchTarget,
                    minHeight: MinuteMetrics.touchTarget,
                  ),
                  tooltip: 'Dismiss',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: MinuteSpace.sm),
              child: Semantics(
                container: true,
                liveRegion: true,
                label: '$what. ${failure.message}',
                excludeSemantics: true,
                child: Text(
                  failure.message,
                  style: MinuteType.secondary.copyWith(color: colors.text),
                ),
              ),
            ),
            if (actions.isEmpty)
              const SizedBox(height: MinuteSpace.sm)
            else
              Wrap(
                children: [
                  // An action takes the whole line it is given.
                  for (final action in actions) IntrinsicWidth(child: action),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
