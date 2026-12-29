// Framework: Flutter
// Screen: Recordings → hold a recording

/// The menu a long press on a recording opens, wherever recordings are listed.
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/motion.dart';
import '../minute_status.dart';
import '../recording.dart';
import '../retranscribe_controller.dart';
import 'detail_actions.dart';
import 'detail_sections.dart';

/// Opens what can be done to [summary] on a long press anywhere on [builder]'s
/// widget, which stays pressed in while the menu is open.
///
/// A long press is nothing a screen reader can find, so [builder] is handed the
/// same actions, for the node that announces the recording.
class RecordingMenu extends ConsumerStatefulWidget {
  const RecordingMenu({
    required this.summary,
    required this.builder,
    super.key,
  });

  final RecordingSummary summary;
  final Widget Function(
    BuildContext context,
    Map<CustomSemanticsAction, VoidCallback> actions,
  )
  builder;

  @override
  ConsumerState<RecordingMenu> createState() => _RecordingMenuState();
}

class _RecordingMenuState extends ConsumerState<RecordingMenu> {
  bool _open = false;

  Future<void> _openMenu(Offset at, List<MenuAction> actions) async {
    // Or the keyboard of a search comes back when the menu closes.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _open = true);
    final act = await showMenuAt(context, at, actions);
    if (!mounted) return;
    setState(() => _open = false);
    act?.call();
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final id = summary.recording.id;
    // Nothing here is read per row: the list has the recording and whether it
    // has a summary, and the rest is one answer for the whole app or a look
    // into the jobs that are running.
    final actions = watchRecordingActions(
      context,
      ref,
      summary.recording,
      hasSummary: summary.hasSummary,
      summaryActive: ref.watch(
        summaryStatusProvider(id).select((job) => job?.isActive ?? false),
      ),
      transcriptSettled: isTranscriptSettled(
        summary.recording,
        retranscribing: ref.watch(
          retranscribeProvider.select(
            (jobs) => jobs[id] is RetranscribeRunning,
          ),
        ),
      ),
      sayFailedSummary: true,
    );

    final ridge = MinuteTheme.colorsOf(context).ridge;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // [builder] says it, with a name for each action and not one gesture.
      excludeFromSemantics: true,
      onLongPressStart: (details) =>
          unawaited(_openMenu(details.globalPosition, actions)),
      child: PressScale(
        pressed: _open,
        // And on a ground of its own. The scale says that a press landed; with
        // a menu over the middle of the list it does not say on which row.
        child: AnimatedContainer(
          duration: MinuteMotion.micro,
          curve: MinuteMotion.enterCurve,
          decoration: BoxDecoration(
            color: _open ? ridge : ridge.withValues(alpha: 0),
            borderRadius: MinuteRadius.control,
          ),
          child: widget.builder(context, {
            for (final action in actions)
              CustomSemanticsAction(label: action.label): action.act,
          }),
        ),
      ),
    );
  }
}
