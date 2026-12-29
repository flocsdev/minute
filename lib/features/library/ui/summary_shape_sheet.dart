// DESIGN BRIEF: someone whose lecture came back as a list of decisions, or who
// knows before the summary is written that this was an interview.
// LANGUAGE: instrument · live · candid → five plain names, each with what it
// gives; the one in force is marked, and what choosing costs is said first.

// Framework: Flutter
// Screen: Minute detail → Summarize as

/// **Job:** say what kind of conversation this was.
/// **Hero:** the list. Each option is described by what comes back, not by what
/// was recorded, so it can be chosen without knowing how a summary is made.
///
/// Automatic is not here: it belongs to the default in Settings
/// (`SummaryShapeRow`), and by the time someone opens this they are correcting
/// it.
library;

import 'package:flutter/widgets.dart';

import '../../../app/theme/tokens.dart';
import '../../cleanup/summary_shape.dart';
import '../../settings/ui/settings_parts.dart';

/// The shape chosen, or null if the user backed out.
///
/// [consequence] is what another choice sets off, when there is a summary it
/// replaces.
Future<SummaryShape?> showSummaryShapeSheet(
  BuildContext context, {
  required SummaryShape? current,
  required String? consequence,
}) => showSettingsSheet<SummaryShape>(
  context,
  title: 'Summarize as',
  blurb: consequence,
  builder: (context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
    children: [
      for (final shape in SummaryShape.values)
        SheetOption<SummaryShape>(
          title: shape.label,
          detail: shape.description,
          selected: shape == current,
          value: shape,
        ),
    ],
  ),
);
