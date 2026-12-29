// DESIGN BRIEF: the archive noticed two names might be one person, and is
// asking rather than deciding.
// LANGUAGE: instrument · live · candid → a question with its evidence
// attached, and two plain answers. No "smart merge", no confidence percentage.
// Framework: Flutter
// Screen: Merge suggestion (modal sheet)

/// *"Is 'M.O.' the same person as Maya Okonkwo?"*
///
/// The product rule this sheet exists to enforce is absolute:
/// **an automatic merge is a suggestion the user confirms, never a silent
/// fact** (`docs/design/00-system.md`). A wrong merge poisons a record and
/// compounds — risk 7 — and it is not the kind of mistake a person can spot
/// after the fact, because the evidence of the two subjects being separate is
/// exactly what the merge destroys.
///
/// Both answers are durable writes. *Different* is not "ask me later": the
/// rejected row stays in `wiki_suggestions`, and the unique index over
/// `(kind, target, candidate)` is what stops the next indexing run raising the
/// same question again.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../index_repository.dart';

Future<void> showMergeSuggestionSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: MinuteTheme.colorsOf(context).panel,
      builder: (context) => const _MergeSheet(),
    );

class _MergeSheet extends ConsumerStatefulWidget {
  const _MergeSheet();

  @override
  ConsumerState<_MergeSheet> createState() => _MergeSheetState();
}

class _MergeSheetState extends ConsumerState<_MergeSheet> {
  bool _busy = false;

  Future<void> _answer(MergeSuggestion suggestion, {required bool same}) async {
    if (_busy) return;
    setState(() => _busy = true);

    // Paired with the state change rather than the touch — a destructive
    // confirmation gets a medium impact, an ordinary one gets nothing
    // (docs/design/00-system.md).
    if (same) await MinuteHaptics.destructiveConfirmed();

    await ref
        .read(indexRepositoryProvider)
        .resolveSuggestion(suggestion.id, accepted: same);
    ref.invalidate(pendingSuggestionCountProvider);
    ref.invalidate(pendingSuggestionsProvider);

    if (!mounted) return;
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final suggestions = ref.watch(pendingSuggestionsProvider);

    return SafeArea(
      // Scrollable, not a bare Column. At 2x text scale the question, its
      // evidence and two 48dp-plus controls overflow a short sheet by ~270px,
      // and an overflow stripe is not a design — the same failure, and the
      // same fix, as the Minutes empty state.
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(MinuteSpace.gutter),
          child: switch (suggestions) {
            AsyncData(:final value) when value.isEmpty => _Done(colors: colors),
            AsyncData(:final value) => _Question(
              suggestion: value.first,
              remaining: value.length,
              busy: _busy,
              onSame: () => _answer(value.first, same: true),
              onDifferent: () => _answer(value.first, same: false),
            ),
            _ => const SizedBox(height: 120),
          },
        ),
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({
    required this.suggestion,
    required this.remaining,
    required this.busy,
    required this.onSame,
    required this.onDifferent,
  });

  final MergeSuggestion suggestion;
  final int remaining;
  final bool busy;
  final VoidCallback onSame;
  final VoidCallback onDifferent;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (remaining > 1)
          Text(
            '$remaining TO CHECK',
            style: MinuteType.label.copyWith(color: colors.mute),
          ),
        const SizedBox(height: MinuteSpace.sm),

        Text(
          "Is '${suggestion.candidateName}' the same person as "
          '${suggestion.targetName}?',
          style: MinuteType.heading.copyWith(color: colors.text),
        ),

        // The evidence. A question about identity that does not show its
        // working is asking the user to trust a guess they cannot check.
        if (suggestion.excerpt case final excerpt?
            when excerpt.trim().isNotEmpty) ...[
          const SizedBox(height: MinuteSpace.lg),
          const Rule(),
          const SizedBox(height: MinuteSpace.sm),
          if (suggestion.evidenceRecordingTitle case final title?)
            Text(
              title,
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          const SizedBox(height: MinuteSpace.xxs),
          Text(
            excerpt,
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
          const SizedBox(height: MinuteSpace.sm),
          const Rule(),
        ],

        const SizedBox(height: MinuteSpace.xl),

        // `Same person` is the only filled control on this sheet: it is the
        // one that changes the archive, and a screen gets one primary action.
        FilledButton(
          onPressed: busy ? null : onSame,
          style: FilledButton.styleFrom(
            backgroundColor: colors.bright,
            foregroundColor: colors.onBright,
            minimumSize: const Size.fromHeight(
              MinuteMetrics.transportHeight,
            ),
          ),
          child: const Text('Same person'),
        ),
        const SizedBox(height: MinuteSpace.sm),
        TextButton(
          onPressed: busy ? null : onDifferent,
          style: TextButton.styleFrom(
            minimumSize: const Size.fromHeight(MinuteMetrics.touchTarget),
          ),
          child: Text(
            'Different',
            style: MinuteType.body.copyWith(color: colors.text),
          ),
        ),

        const SizedBox(height: MinuteSpace.xs),
        Text(
          'Answering "different" keeps them apart for good — this will not be '
          'asked again.',
          style: MinuteType.secondary.copyWith(color: colors.mute),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.colors});

  final MinuteColors colors;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: MinuteSpace.lg),
      Text(
        'Nothing left to check.',
        style: MinuteType.heading.copyWith(color: colors.text),
      ),
      const SizedBox(height: MinuteSpace.lg),
      TextButton(
        onPressed: () => Navigator.of(context).maybePop(),
        child: Text(
          'Done',
          style: MinuteType.body.copyWith(color: colors.bright),
        ),
      ),
      const SizedBox(height: MinuteSpace.lg),
    ],
  );
}
