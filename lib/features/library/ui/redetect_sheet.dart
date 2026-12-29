// DESIGN BRIEF: someone reading back a meeting where two people's words came
// out under one name, or one person's under three.
// LANGUAGE: instrument · live · candid → *Not sure* and a row of plain numbers
// to tap, a sentence saying when a number helps and what it forces, and what
// changes and what stays; one bright button with the verb on it.

// Framework: Flutter
// Screen: Minute detail → Re-detect speakers

/// **Job:** separate the voices in one recording again.
/// **Hero:** the count row, on *Not sure*. That is the default and the better
/// answer, also from somebody who was there and counted: measured on whole
/// meetings, a number puts more of what was said under the wrong person and
/// loses more people (`docs/eng/15-speaker-models-plan.md` §10). It forces the
/// clustering into that many voices, and what does not come out as a voice of
/// its own goes under somebody else's. So the sheet offers a number as the
/// second try. It is a one-tap row rather than a stepper: the range is small,
/// and a number is faster to hit than to count up to.
///
/// No second confirmation, for the reason the *Transcribe again* sheet gives:
/// names are kept, what goes was the machine's own guess, and the sheet already
/// says what changes beside a button that names the action.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../settings/ui/settings_parts.dart';
import '../recording.dart';

/// What the user asked for. [expectedSpeakers] null is *Not sure*.
class RedetectChoice {
  const RedetectChoice(this.expectedSpeakers);
  final int? expectedSpeakers;
}

/// The counts offered. Past eight, a phone on a table is not hearing a
/// meeting it can separate, and *Not sure* is the honest answer.
const List<int> redetectCounts = [1, 2, 3, 4, 5, 6, 7, 8];

/// Opens the sheet. The result is what to run, or null if the user backed
/// out.
Future<RedetectChoice?> showRedetectSheet(
  BuildContext context, {
  required Recording recording,
  required int voicesNow,
}) => showSettingsSheet<RedetectChoice>(
  context,
  title: 'Re-detect speakers',
  blurb: voicesNow == 0
      ? 'No one is attributed in this recording now.'
      : 'This recording has ${formatCount(voicesNow, 'voice', 'voices')} now.',
  builder: (context) => _RedetectBody(recording: recording),
);

class _RedetectBody extends ConsumerStatefulWidget {
  const _RedetectBody({required this.recording});

  final Recording recording;

  @override
  ConsumerState<_RedetectBody> createState() => _RedetectBodyState();
}

class _RedetectBodyState extends ConsumerState<_RedetectBody> {
  int? _count;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final spec = ref.watch(speakerModelSpecProvider).value;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
      children: [
        Padding(
          padding: settingsRowPadding,
          child: Row(
            children: [
              Text(
                'Model',
                style: MinuteType.body.copyWith(color: colors.mute),
              ),
              const SizedBox(width: MinuteSpace.md),
              Expanded(
                child: Text(
                  spec?.displayName ?? '…',
                  textAlign: TextAlign.end,
                  style: MinuteType.body.copyWith(color: colors.text),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MinuteSpace.gutter,
            MinuteSpace.md,
            MinuteSpace.gutter,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'How many people spoke?',
                style: MinuteType.bodyStrong.copyWith(color: colors.text),
              ),
              const SizedBox(height: MinuteSpace.xs),
              _CountRow(
                selected: _count,
                onSelected: (count) => setState(() => _count = count),
              ),
              const SizedBox(height: MinuteSpace.xs),
              Text(
                switch (_count) {
                  null => redetectNotSureNote,
                  final count => redetectCountNote(count),
                },
                style: MinuteType.secondary.copyWith(color: colors.mute),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MinuteSpace.gutter,
            MinuteSpace.lg,
            MinuteSpace.gutter,
            MinuteSpace.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                // Measured on the S23: 116 s for 14 minutes, profile build.
                'Listens to the whole recording again — about a minute and a '
                'half for every ten minutes of audio.',
                style: MinuteType.reading.copyWith(color: colors.text),
              ),
              const SizedBox(height: MinuteSpace.sm),
              const _Consequence(
                label: 'REPLACED',
                text:
                    'who said each line; where no voice is clear, the line '
                    'has no name',
              ),
              const SizedBox(height: MinuteSpace.xs),
              const _Consequence(
                label: 'REMOVED',
                text: 'voices you never named, left with no lines',
              ),
              const SizedBox(height: MinuteSpace.xs),
              const _Consequence(
                label: 'KEPT',
                text: 'the names you gave voices, and the words',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
          child: ActionButton(
            label: 'Re-detect speakers',
            onTap: spec == null
                ? null
                : () => Navigator.of(context).pop(RedetectChoice(_count)),
          ),
        ),
      ],
    );
  }
}

/// Said under the count row while it reads *Not sure*.
///
/// The last sentence is what it costs: a voice nobody has named needs a share
/// of the recording to be left in it (`redetectedVoices`).
const String redetectNotSureNote =
    'The best choice to start with. Give a number if it finds too many voices '
    'or too few. Somebody who says very little may be left without a name.';

/// Said under the count row while it reads a number. *Groups*, because two of
/// them can still be the same voice of the archive.
String redetectCountNote(int count) =>
    'Minute will sort what was said into exactly '
    '${formatCount(count, 'group', 'groups')}, even if that puts two people '
    'under one voice.';

/// `Not sure  1  2  3  4  5  6  7  8` — one tap, selected by luminance.
class _CountRow extends StatelessWidget {
  const _CountRow({required this.selected, required this.onSelected});

  final int? selected;
  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: MinuteSpace.xxs,
    runSpacing: MinuteSpace.xxs,
    children: [
      _CountChip(
        label: 'Not sure',
        semanticLabel: 'Not sure how many',
        selected: selected == null,
        onTap: () => onSelected(null),
      ),
      for (final count in redetectCounts)
        _CountChip(
          label: '$count',
          semanticLabel: formatCount(count, 'person', 'people'),
          selected: selected == count,
          onTap: () => onSelected(count),
          mono: true,
        ),
    ],
  );
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
    this.mono = false,
  });

  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback onTap;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final base = selected ? MinuteType.bodyStrong : MinuteType.body;
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        semanticLabel: semanticLabel,
        child: AnimatedContainer(
          duration: MinuteMotion.micro,
          constraints: const BoxConstraints(
            minHeight: MinuteMetrics.touchTarget,
            minWidth: MinuteMetrics.touchTarget,
          ),
          padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.md),
          decoration: BoxDecoration(
            // Selected is a `ridge` step and `text`, never a hue — the same
            // rule as the Models filter bar.
            color: selected ? colors.ridge : Colors.transparent,
            borderRadius: MinuteRadius.control,
          ),
          // Centred without `alignment:` on the container, which would make it
          // fill the row — one chip per line in a Wrap.
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              label,
              style: (mono ? base.copyWith(fontFamily: MinuteFonts.mono) : base)
                  .copyWith(color: selected ? colors.text : colors.mute),
            ),
          ),
        ),
      ),
    );
  }
}

/// `REPLACED  who said each line` — a mono tag in the margin, the consequence
/// in words. No hue: nothing here has happened yet.
class _Consequence extends StatelessWidget {
  const _Consequence({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 76),
          child: Text(
            label,
            style: MinuteType.label.copyWith(color: colors.mute),
          ),
        ),
        const SizedBox(width: MinuteSpace.sm),
        Expanded(
          child: Text(
            text,
            style: MinuteType.secondary.copyWith(color: colors.text),
          ),
        ),
      ],
    );
  }
}
