/// The app's two destinations, with the state of the recorder above their tabs.
///
/// RECORDINGS · ASK: finding a recording, and asking about all of them. People and
/// topics had a tab of their own, which was empty until somebody found out how
/// to fill it. They fill themselves now, and are found where recordings are: in
/// the archive's search, and behind a button in its header.
///
/// Record is on the first of them only. Ask is for asking, and an offer to
/// record there was noise beside the question field. A recording that exists is
/// another matter: an open microphone has to be visible on every tab.
///
/// `IndexedStack` rather than swapping children: both subtrees stay alive, so
/// an answer in progress survives a look at the archive and back. That is the
/// point of tabs being *places*.
///
/// No go_router. Two destinations and an imperative `Navigator` for detail
/// routes is less machinery than a router configuration, and the back gesture
/// keeps working without anyone thinking about it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logging.dart';
import '../features/agent/online_route.dart';
import '../features/agent/ui/ask_screen.dart';
import '../features/capture/capture_controller.dart';
import '../features/capture/ui/record_control.dart';
import '../features/import/import_providers.dart';
import '../features/library/ui/minutes_screen.dart';
import '../shared/motion.dart';
import '../shared/widgets/surfaces.dart';
import 'bootstrap.dart';
import 'theme/theme.dart';
import 'theme/tokens.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  /// How long the app has been in front before older recordings are read into
  /// the index. The model for it takes seconds and gigabytes to load, and those
  /// belong to whatever the app was opened for: the first frames, a press on
  /// Record, a question.
  static const _settling = Duration(seconds: 10);

  int _index = 0;
  Timer? _settled;
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<void>? _arrivals;

  @override
  void initState() {
    super.initState();
    final launchedAt = DateTime.now();

    // Kept audio an earlier version left where the system may delete it is
    // brought to safety at launch, not whenever something next records.
    unawaited(
      ref
          .read(chunkDirectoryProvider.future)
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stack) =>
                logError('audio', 'no place for recordings', error, stack),
          ),
    );

    // Summaries owed by a process that did not live to write them — killed,
    // swiped away, or frozen in the background. Recovery runs once, before
    // anything can legitimately be mid-cleanup; after that the queue drains
    // whenever summaries become possible (the model arrives, the device probe
    // answers) and whenever the app comes back to the front.
    //
    // Not before the imports are known, which is whatever a killed process left
    // in staging and anything shared while the app was closed: they need the
    // memory a language model would take. [imports] also listens for what
    // arrives next.
    final queue = ref.read(summaryQueueProvider);
    final imports = ref.read(importControllerProvider.notifier);
    final importsRecovered = imports.start();
    final recovered = Future.wait([
      queue.recoverInterrupted(),
      importsRecovered,
    ]);
    void drain() => unawaited(recovered.then((_) => queue.drain()));
    ref.listenManual<LlmReadiness>(summaryReadinessProvider, (_, next) {
      if (next == LlmReadiness.ready) drain();
    }, fireImmediately: true);
    // Another key, model or address: what the online model refused with the last
    // one may go through now. Not the first answer, which is no change, nor the
    // same one again, which is what any other setting gives.
    ref.listenManual<AsyncValue<OnlineRoute>>(settledOnlineSetupProvider, (
      previous,
      next,
    ) {
      if (next.isLoading || !(previous?.hasValue ?? false)) return;
      if (identical(previous?.value, next.value)) return;
      if (ref.read(onlineSummaryRouteProvider) == null) return;
      unawaited(recovered.then((_) => queue.drainAgain()));
    });

    unawaited(_purgeDeleted(launchedAt, after: importsRecovered));
    // A file shared from another app brings the archive forward, because its
    // tray is where the answer to "did that work?" is. Back to the root too —
    // a pushed detail screen would cover it.
    _arrivals = imports.arrivals.listen((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() => _index = 0);
    });
    // Files wait while a recording holds the recogniser, and go when it stops.
    ref.listenManual<RecordUiState>(captureControllerProvider, (previous, next) {
      final wasBusy = previous is! RecordIdle && previous is! RecordFailed;
      final isFree = next is RecordIdle || next is RecordFailed;
      if (wasBusy && isFree) unawaited(imports.resume());
    });

    // Search by meaning's backfill: whatever predates the model, or changed
    // since it was read. When the model arrives, at launch and on resume —
    // and only while the app is open; the queue checks that, and the user's
    // power setting, before each recording.
    Future<void> embedOwed() async {
      try {
        await recovered;
        if (!mounted) return;
        await (await ref.read(embeddingQueueProvider.future))?.drain();
      } on Object catch (error) {
        logWarning('embed', 'recordings are still not embedded', error);
      }
    }

    void embed() => unawaited(embedOwed());
    ref.listenManual(embeddingQueueProvider, (_, next) {
      if (next.value != null) embed();
    }, fireImmediately: true);

    // The index's backfill: whatever nobody has read for people and topics yet.
    // When its model arrives, at launch and on resume, and after the summaries
    // that are owed: they are read with the rest, and one that starts later
    // would stop it.
    Future<void> readOlder() async {
      try {
        await recovered;
        await queue.drain();
        if (!mounted) return;
        final index = await ref.read(indexServiceProvider.future);
        await index?.catchUp();
      } on Object catch (error, stack) {
        logError('index', 'older recordings are still not read', error, stack);
      }
    }

    // Once each time, and no poll: `catchUp` goes through all there is.
    void catchUp() {
      _settled?.cancel();
      _settled = Timer(_settling, () => unawaited(readOlder()));
    }

    ref.listenManual(indexServiceProvider, (_, next) {
      if (next.value != null) catchUp();
    }, fireImmediately: true);

    _lifecycle = AppLifecycleListener(
      onResume: () {
        drain();
        embed();
        catchUp();
      },
    );
  }

  /// Removes the recordings deleted in earlier runs, audio and all.
  ///
  /// Only those: one deleted since [launchedAt] may still have its *Undo* on
  /// screen. [after] is the import recovery, which tells a file it has already
  /// imported by its row, deleted or not.
  Future<void> _purgeDeleted(
    DateTime launchedAt, {
    required Future<void> after,
  }) async {
    try {
      // Read before the first await: the shell may be gone after it.
      final repository = ref.read(recordingRepositoryProvider);
      final audioHome = ref.read(chunkDirectoryProvider.future);
      await after;
      await repository.purgeDeleted(
        deletedBefore: launchedAt,
        audioHome: await audioHome,
      );
    } on Object catch (error, stack) {
      logError('library', 'could not purge deleted recordings', error, stack);
    }
  }

  @override
  void dispose() {
    _settled?.cancel();
    unawaited(_arrivals?.cancel());
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);

    // The record bar hides while the keyboard is up, even with a recording to
    // report: while typing, the bar is unreachable by intent *and* sits
    // directly in the mis-tap path of what is typed into — and a mis-tapped
    // record button, in a product about consent, is the worst available
    // mis-tap. The tabs go with it, so that what is typed into sits
    // directly on the keyboard. Both return the moment the keyboard dismisses.
    // Hidden and not taken away: the record control is what a request from the
    // launcher or the tile is served by, and what remembers that a recording's
    // screen was hidden by hand.
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    final asking = _index == 1;

    return Scaffold(
      backgroundColor: colors.void_,
      body: IndexedStack(
        index: _index,
        children: [
          // A recording opened from an answer has its title arrive with the
          // page, not from a row of a list that is not on screen.
          HeroMode(enabled: !asking, child: const MinutesScreen()),
          const AskScreen(),
        ],
      ),
      // The bar scrolls rather than overflows when text is scaled up: at 2x
      // the record bar and the tabs together exceed what a short viewport
      // leaves for them, and an overflow stripe is not a design.
      bottomNavigationBar: Offstage(
        offstage: keyboardUp,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Ask has a primary action of its own, which is to ask. Only
              // a recording that exists, or one that failed, shows there.
              // The gesture bar is under the tabs, which make room for it.
              // Left in, the bar above them would do so a second time.
              MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: RecordControl(
                  onGoToRecordings: asking
                      ? () => setState(() => _index = 0)
                      : null,
                ),
              ),
              // The one line here: what is above it belongs to the page,
              // and what is under it leads to another. The list ends in a
              // fade ([ScrollEdgeFade]) and needs none.
              const Rule(),
              _TabBar(
                index: _index,
                onSelect: (next) => setState(() => _index = next),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  // Icon + label, not tracked caps. A glyph is faster to hit than a word, and
  // the words stay because an icon-only bar makes the user guess. "Recordings"
  // rather than "Archive": an archive is where finished things go, and this is
  // where one starts and where yesterday's is read (G17).
  static const _destinations = [
    (Icons.graphic_eq, 'Recordings'),
    (Icons.forum_outlined, 'Ask'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return SafeArea(
      top: false,
      child: Row(
        children: [
          for (final (position, (icon, label)) in _destinations.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: position == index,
                label: label,
                // Without this the label and the Text node both reach the
                // screen reader, which announces every tab twice.
                excludeSemantics: true,
                child: Pressable(
                  onTap: () => onSelect(position),
                  child: ConstrainedBox(
                    // A minimum, not a fixed height: at 2x text scale a fixed
                    // 48dp clips the label, and clipping is the accessibility
                    // failure the floor exists to prevent.
                    constraints: const BoxConstraints(
                      minHeight: MinuteMetrics.touchTarget,
                    ),
                    child: Center(
                      // A 120 ms cross-fade of colour and nothing more. Tabs
                      // are places you already know; anything larger would be
                      // motion for its own sake, and this app spends its motion
                      // budget on things that are actually happening.
                      child: AnimatedContainer(
                        duration: MinuteMotion.micro,
                        curve: MinuteMotion.enterCurve,
                        padding: const EdgeInsets.symmetric(
                          vertical: MinuteSpace.sm,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              icon,
                              size: 20,
                              color: position == index
                                  ? colors.text
                                  : colors.mute,
                            ),
                            const SizedBox(height: MinuteSpace.xs),
                            Text(
                              label,
                              style: MinuteType.label.copyWith(
                                color: position == index
                                    ? colors.text
                                    : colors.mute,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
