// DESIGN BRIEF: somebody going through what was promised, one thumb, saying
// "that one is done" and nothing else.
// LANGUAGE: instrument · live · candid → a box, because this one can be ticked,
// in the greys of the text: done is not a state of the machine and gets no hue.
// Framework: Flutter

/// The box in front of a to-do, on the list of all of them and on a recording's
/// own page, and what pressing it does.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../shared/motion.dart';
import '../to_do.dart';

/// A tick box with a finger's room around it, that starts at the page's edge:
/// its left side is on the gutter, and the words begin where its target ends.
class ToDoBox extends StatelessWidget {
  const ToDoBox({
    required this.done,
    required this.label,
    required this.style,
    required this.onTap,
    super.key,
  });

  final bool done;

  /// What it is a box for, to a screen reader.
  final String label;

  /// The words' own type, whose first line the box stands beside.
  final TextStyle style;
  final VoidCallback onTap;

  static const double width = MinuteMetrics.touchTarget;

  static double _lineOf(BuildContext context, TextStyle style) =>
      MediaQuery.textScalerOf(context).scale(style.fontSize ?? 0) *
      (style.height ?? 1);

  /// What the words beside it need above them, for their first line to be on
  /// the middle of the box at every text size.
  static double insetFor(BuildContext context, TextStyle style) =>
      math.max(0, (MinuteMetrics.touchTarget - _lineOf(context, style)) / 2);

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Semantics(
      container: true,
      checked: done,
      label: label,
      value: done ? 'Done' : 'Not done',
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: width,
          height: math.max(MinuteMetrics.touchTarget, _lineOf(context, style)),
          padding: const EdgeInsets.only(left: MinuteSpace.gutter),
          alignment: Alignment.centerLeft,
          // Drawn by Material for its tick. The room around it is pressed.
          child: IgnorePointer(
            child: SizedBox.square(
              dimension: Checkbox.width,
              child: Checkbox(
                value: done,
                onChanged: (_) {},
                activeColor: colors.mute,
                checkColor: colors.void_,
                side: BorderSide(color: colors.mute, width: 1.5),
                shape: const RoundedRectangleBorder(
                  borderRadius: MinuteRadius.chip,
                ),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: const VisualDensity(
                  horizontal: VisualDensity.minimumDensity,
                  vertical: VisualDensity.minimumDensity,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ticks [id] off or opens it again, and says so when that could not be saved.
/// True when it was.
Future<bool> saveToDo(
  BuildContext context,
  WidgetRef ref,
  ToDoId id, {
  required bool done,
}) => _save(
  context,
  () => ref.read(toDoRepositoryProvider).setDone(id, done: done),
  otherwise: done
      ? "Couldn't mark it as done. Try again."
      : "Couldn't open it again. Try again.",
);

/// Ticks off all of [ids] at once.
Future<bool> saveAllDone(
  BuildContext context,
  WidgetRef ref,
  Set<ToDoId> ids,
) => _save(
  context,
  () => ref.read(toDoRepositoryProvider).markDone(ids),
  otherwise: "Couldn't mark them as done. Nothing was changed. Try again.",
);

Future<bool> _save(
  BuildContext context,
  Future<void> Function() write, {
  required String otherwise,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  unawaited(MinuteHaptics.ticked());
  try {
    await write();
    return true;
  } on Object catch (error, stack) {
    logError('todo', 'could not save a tick', error, stack);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(otherwise)));
    return false;
  }
}
