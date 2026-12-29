// DESIGN BRIEF: someone who only ever records lectures, or only meetings, and
// is tired of correcting the same guess.
// LANGUAGE: instrument · live · candid → the row states what every summary is
// written as, and Automatic says exactly what it goes by.

// Framework: Flutter
// Screen: Settings → Summarize as

/// **Job:** choose what a new recording is summarized as.
///
/// A default, not a rule: a recording given its own shape on its own screen
/// keeps it, whatever this says.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/tokens.dart';
import '../../cleanup/summary_shape.dart';
import 'settings_parts.dart';

class SummaryShapeRow extends ConsumerWidget {
  const SummaryShapeRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(preferencesProvider).value?.summaryShape;

    return ModeRow(
      label: 'Summarize as',
      answer: current?.label ?? 'Automatic',
      onTap: () => unawaited(_choose(context, ref, current: current)),
    );
  }

  static Future<void> _choose(
    BuildContext context,
    WidgetRef ref, {
    required SummaryShape? current,
  }) async {
    // The stored form is the value, because null is already "backed out".
    final chosen = await showSettingsSheet<String>(
      context,
      title: 'Summarize as',
      blurb: 'Any recording can be changed on its own screen.',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<String>(
            title: 'Automatic',
            detail: 'Picked from how many people spoke and for how long',
            selected: current == null,
            value: automaticSentinel,
          ),
          for (final shape in SummaryShape.values)
            SheetOption<String>(
              title: shape.label,
              detail: shape.description,
              selected: shape == current,
              value: shape.name,
            ),
        ],
      ),
    );

    if (chosen == null) return;
    await ref
        .read(preferencesStoreProvider)
        .put(PreferenceKey.summaryShape, chosen);
  }
}
