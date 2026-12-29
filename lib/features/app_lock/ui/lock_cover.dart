// DESIGN BRIEF: whoever is holding the phone. Mostly the owner, who wants to be
// through this in half a second, and once in a while somebody else.
// LANGUAGE: instrument · live · candid → a page of the app with nothing on it
// that is private, one way in, and the truth about the microphone.
// Framework: Flutter
// Screen: over every other one, while Minute is locked

/// What stands over the app while it is locked.
///
/// **Job:** be opened. **Hero:** Unlock, where Record is on the page underneath.
///
/// STATES: blank, while the setting is read — the page and nothing on it.
/// Veiled, on the way out of sight on iOS — the name of the app. Locked — the
/// word, and Unlock. Recording and paused — the word and the time as on the
/// recording screen, over either: an open microphone is never hidden, and what
/// it hears always is. Not recording, and ended — in the same place, when
/// Record was pressed outside the app and nothing began, or a recording stopped
/// by itself: the reason is on the page underneath. Failed — what happened and what to do, above the button
/// to try again with. No title, no transcript and no Stop on any of them.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../capture/capture_controller.dart';
import '../../capture/quick_start.dart';
import '../app_lock.dart';
import '../app_lock_controller.dart';

class LockCover extends StatelessWidget {
  const LockCover({
    required this.kind,
    required this.onUnlock,
    this.failure,
    this.missed = MissedRecording.none,
    super.key,
  });

  final LockCoverKind kind;

  /// What became of a recording that nobody saw end, or not begin.
  final MissedRecording missed;
  final VoidCallback onUnlock;

  /// Why the last try did not unlock.
  final String? failure;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final locked = kind == LockCoverKind.locked;
    // Not a `Scaffold`. Snack bars go to every one there is, and the ones meant
    // for the page underneath can name a recording.
    return Material(
      color: colors.void_,
      child: kind == LockCoverKind.blank
          ? null
          : Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: locked ? 'Minute is locked' : 'Minute',
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const ScreenHeader(title: 'Minute'),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MinuteSpace.gutter,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (locked)
                              Text(
                                'Locked',
                                style: MinuteType.reading.copyWith(
                                  color: colors.mute,
                                ),
                              ),
                            if (locked && missed != MissedRecording.none)
                              _Missed(missed)
                            else
                              const _Recorder(),
                          ],
                        ),
                      ),
                    ),
                    if (locked) ...[
                      if (failure case final failure?) _Failure(failure),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          MinuteSpace.gutter,
                          MinuteSpace.sm,
                          MinuteSpace.gutter,
                          MinuteSpace.lg,
                        ),
                        child: ActionButton(label: 'Unlock', onTap: onUnlock),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// That there is a recording, and for how long. Nothing when there is none.
class _Recorder extends ConsumerWidget {
  const _Recorder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final state = ref.watch(captureControllerProvider);
    // The words and the colours of the recording screen, which is what is
    // underneath.
    final (word, tone) = switch (RecorderReport.of(state)) {
      RecorderReport.idle => (null, null),
      RecorderReport.recording => ('Recording', colors.live),
      RecorderReport.paused => ('Paused', colors.warn),
    };
    if (word == null || state is! RecordCapturing) {
      return const SizedBox.shrink();
    }
    final elapsed = formatClock(state.capture.elapsed);

    return Semantics(
      label: '$word, $elapsed',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: MinuteSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tag(word.toUpperCase(), tone: tone),
            const SizedBox(height: MinuteSpace.md),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Text(
                elapsed,
                style: MinuteType.readout.copyWith(color: colors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where the time would be, and in the colour of what failed.
class _Missed extends StatelessWidget {
  const _Missed(this.missed);

  final MissedRecording missed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: MinuteSpace.xl),
    child: Semantics(
      liveRegion: true,
      child: Text(
        switch (missed) {
          MissedRecording.none => '',
          MissedRecording.notBegun => 'Not recording. Unlock to see why.',
          MissedRecording.ended => 'The recording has ended. Unlock to see it.',
        },
        style: MinuteType.reading.copyWith(
          color: MinuteTheme.colorsOf(context).alert,
        ),
      ),
    ),
  );
}

/// Right above the action to try again with.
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
