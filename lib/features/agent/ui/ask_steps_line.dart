// Framework: Flutter
// Screen: Ask → what the machine is doing, and what it did

/// One line under a question. It is *candid* doing real work: a local model can
/// be twenty seconds from its first word, and saying what it is at is both the
/// honest thing and the reassuring one.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../library/ui/detail_sections.dart';
import '../ask_step_words.dart';
import '../ask_threads.dart';

/// While it works: what it is doing now, over the app's own mark for work whose
/// length nobody knows.
class AskWorkingLine extends ConsumerWidget {
  const AskWorkingLine({
    required this.steps,
    required this.writing,
    this.status,
    super.key,
  });

  final List<AskStep> steps;

  /// True once the answer has begun to arrive.
  final bool writing;

  /// What the agent last said about itself, as it said it.
  final String? status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final words = workNow(
      steps,
      nameOf: _namesAt(ref, DateTime.now()),
      writing: writing,
      status: status,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.md,
      ),
      // Said aloud when the words change, which is a few times an answer.
      child: Semantics(
        container: true,
        liveRegion: true,
        label: words,
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StateFade(
              stateKey: words,
              child: Text(
                words,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: MinuteType.secondary.copyWith(color: colors.mute),
              ),
            ),
            const SizedBox(height: MinuteSpace.sm),
            const JobMeter(),
          ],
        ),
      ),
    );
  }
}

/// Afterwards: `Looked in 2 recordings`, which opens into the steps. An answer
/// whose working cannot be checked is one the reader has to take on trust.
class AskStepsLine extends ConsumerStatefulWidget {
  const AskStepsLine({required this.steps, required this.at, super.key});

  final List<AskStep> steps;

  /// When the answer was written.
  final DateTime at;

  @override
  ConsumerState<AskStepsLine> createState() => _AskStepsLineState();
}

class _AskStepsLineState extends ConsumerState<AskStepsLine> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final style = MinuteType.secondary.copyWith(color: colors.mute);
    final nameOf = _namesAt(ref, widget.at);
    final words = workDone(widget.steps, nameOf: nameOf);
    void toggle() => setState(() => _open = !_open);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          label: words,
          hint: _open ? 'Hides the steps' : 'Shows the steps',
          excludeSemantics: true,
          onTap: toggle,
          child: Pressable(
            onTap: toggle,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: MinuteMetrics.touchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: MinuteSpace.gutter,
                vertical: MinuteSpace.xs,
              ),
              child: Row(
                children: [
                  Flexible(child: Text(words, style: style)),
                  const SizedBox(width: MinuteSpace.xs),
                  Icon(
                    _open ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: colors.mute,
                  ),
                ],
              ),
            ),
          ),
        ),
        Unfolding(
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MinuteSpace.gutter,
                    0,
                    MinuteSpace.gutter,
                    MinuteSpace.md,
                  ),
                  child: Column(
                    children: [
                      for (final step in widget.steps)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: MinuteSpace.xs,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ItemMark(style: style),
                              const SizedBox(width: MinuteSpace.sm),
                              Expanded(
                                child: Text(
                                  stepDone(step, nameOf: nameOf),
                                  style: style,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// What the archive's files were called at [at], as far as that is known yet.
FileName _namesAt(WidgetRef ref, DateTime at) {
  final names = ref.watch(archiveNamesProvider).value;
  return (file) => names?.sourceOf(file, at);
}
