// DESIGN BRIEF: the handful of controls Settings is built from, in one place.
// LANGUAGE: instrument · live · candid → groups are tint steps, rows have a
// shape per kind, and every model state is a word. No switches with mystery
// labels, no second filled button.

// Framework: Flutter

/// Shared furniture for Settings and its sub-screens.
///
/// ## Why the rows have three shapes
///
/// Settings used to render every row through one body — label, grey answer,
/// chevron — whether the row picked a model, picked a time, or opened another
/// screen. Two near-identical pairs then sat on top of each other
/// (`Transcription` / `Transcription happens`, `Cleanup` / `Model cleanup`),
/// and the only way to tell them apart was to read both and guess. A row's
/// kind is now visible before a word of it is read
/// (`docs/design/01-settings-revamp.md` §3.2):
///
/// - a **model** row is two lines and leads with the model's name
///   (`ModelPickerRow`, in `model_picker.dart`);
/// - a [ModeRow] is one line, grey question, bright answer;
/// - a [SettingsNavRow] is one line, bright label, grey summary. A
///   [SettingsLinkRow] is the same row when it opens the browser instead.
///
/// A [SwitchRow] is none of these: it is changed in place and leads nowhere.
///
/// ## Why groups are panels
///
/// Every row used to end in a hairline and every section began with one, so
/// a section break and a row break were the same mark. `00-system.md` §6 says
/// grouping is spacing plus tint steps; [SettingsGroup] is that rule applied.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/models/model_downloader.dart';
import '../../../core/result.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/outside.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../model_state_line.dart';
import '../settings_controller.dart';

/// The point where a label and its answer stop fitting on one line.
///
/// Measured against the type ramp rather than a magic breakpoint. At 2.0x a
/// `RenderFlex` overflow is a bug rather than a compromise, and stacking keeps
/// every word readable for a user who has already asked for fewer per line.
bool stackedRows(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(15) > 20;

/// Says why [change] was not made, when it was not.
Future<void> showFailure(
  ScaffoldMessengerState messenger,
  Future<AppFailure?> change,
) async {
  if (await change case final failure?) {
    messenger.showSnackBar(SnackBar(content: Text(failure.message)));
  }
}

/// A labelled panel of rows: the unit Settings is grouped by.
///
/// The space *between* groups (24) is twice the padding inside a row (12), so
/// the eye reads structure before it reads a word. Inside the panel, a hairline
/// sits between two tappable rows — the one place two things would otherwise be
/// ambiguous — and nowhere else.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    required this.children,
    this.label,
    this.count,
    this.trailing,
    super.key,
  });

  /// `TRANSCRIPTION`, `ON THIS PHONE`. Null for an unlabelled panel.
  final String? label;

  /// How many are in it, after the label.
  final int? count;

  /// At the end of the label's line: a control that expands the group.
  final Widget? trailing;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final label = this.label;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.xl,
        MinuteSpace.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null)
            Padding(
              padding: const EdgeInsets.only(
                left: MinuteSpace.xs,
                bottom: MinuteSpace.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Readings(
                        [label, if (count case final count?) '$count'],
                        style: MinuteType.label.copyWith(color: colors.mute),
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          if (children.isNotEmpty)
            Panel(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0) const Rule.inset(),
                    children[i],
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The padding every row inside a [SettingsGroup] shares.
const EdgeInsets settingsRowPadding = EdgeInsets.symmetric(
  horizontal: MinuteSpace.lg,
  vertical: MinuteSpace.md,
);

/// A line of text that has not arrived: its place, at rest.
///
/// Not a shimmer: nothing is working that the user could watch, and motion in
/// this app means a machine is busy (`00-system.md` §2).
class SkeletonBar extends StatelessWidget {
  const SkeletonBar({required this.width, super.key});

  final double width;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: 12,
    decoration: BoxDecoration(
      color: MinuteTheme.colorsOf(context).ridge,
      borderRadius: MinuteRadius.chip,
    ),
  );
}

/// `›`, in the answer's colour.
class Chevron extends StatelessWidget {
  const Chevron({super.key});

  @override
  Widget build(BuildContext context) => Text(
    '›',
    style: MinuteType.body.copyWith(color: MinuteTheme.colorsOf(context).mute),
  );
}

/// `↗`: the [Chevron] of a row that opens the browser, from the same face.
class _LeavesApp extends StatelessWidget {
  const _LeavesApp();

  @override
  Widget build(BuildContext context) => Text(
    '↗',
    style: MinuteType.body.copyWith(color: MinuteTheme.colorsOf(context).mute),
  );
}

/// A *when* or *where* question, and its current answer.
///
/// Grey question, bright answer: the answer is what the user came to read, so
/// it carries the luminance. That inversion is also what separates this shape
/// from a model row at a glance.
class ModeRow extends StatelessWidget {
  const ModeRow({
    required this.label,
    required this.answer,
    required this.onTap,
    this.note,
    super.key,
  });

  final String label;
  final String answer;

  /// A consequence the user chose to live with, said under the row.
  final String? note;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final labelStyle = MinuteType.body.copyWith(color: colors.mute);
    final answerStyle = MinuteType.body.copyWith(color: colors.text);
    final note = this.note;

    return Pressable(
      onTap: onTap,
      semanticLabel: ['$label, currently $answer', ?note].join('. '),
      child: Container(
        constraints: const BoxConstraints(minHeight: MinuteMetrics.touchTarget),
        padding: settingsRowPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stackedRows(context)) ...[
              Row(
                children: [
                  Expanded(child: Text(label, style: labelStyle)),
                  const Chevron(),
                ],
              ),
              const SizedBox(height: MinuteSpace.xxs),
              Text(answer, style: answerStyle),
            ] else
              Row(
                children: [
                  Text(label, style: labelStyle),
                  const SizedBox(width: MinuteSpace.md),
                  Expanded(
                    child: Text(
                      answer,
                      textAlign: TextAlign.end,
                      style: answerStyle,
                    ),
                  ),
                  const SizedBox(width: MinuteSpace.xs),
                  const Chevron(),
                ],
              ),
            if (note != null) ...[
              const SizedBox(height: MinuteSpace.xxs),
              Text(
                note,
                style: MinuteType.secondary.copyWith(color: colors.mute),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A row that opens another screen, stating its current answer on the way.
///
/// The answer is not decoration. A settings index whose rows read
/// `Storage ›` / `Privacy ›` makes the user open all of them to find out
/// anything; one that reads `Storage  1.4 GB ›` answers the common question
/// without a tap and only asks for one when the user wants to act on it.
class SettingsNavRow extends StatelessWidget {
  const SettingsNavRow({
    required this.label,
    required this.builder,
    this.answer,
    super.key,
  });

  final String label;

  /// The current state, in the same voice as the model rows: real numbers, no
  /// adjectives standing in for them. Null for a row that is one of a list of
  /// names, where there is nothing to answer.
  final String? answer;

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => _DoorRow(
    label: label,
    answer: answer,
    mark: const Chevron(),
    semanticLabel: [label, ?answer].join(', '),
    onTap: () =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: builder)),
  );
}

/// A [SettingsNavRow] whose door leads out of the app, to [page] in the user's
/// browser. The mark says so before the tap does.
class SettingsLinkRow extends StatelessWidget {
  const SettingsLinkRow({
    required this.label,
    required this.answer,
    required this.page,
    super.key,
  });

  final String label;
  final String answer;
  final Uri page;

  @override
  Widget build(BuildContext context) => _DoorRow(
    label: label,
    answer: answer,
    mark: const _LeavesApp(),
    semanticLabel: '$label, $answer, opens in your browser',
    onTap: () => unawaited(openInBrowser(context, page)),
  );
}

/// What the two rows that lead somewhere share: bright label, grey summary, and
/// a [mark] for where the door goes.
class _DoorRow extends StatelessWidget {
  const _DoorRow({
    required this.label,
    required this.answer,
    required this.mark,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final String? answer;
  final Widget mark;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final labelStyle = MinuteType.body.copyWith(color: colors.text);
    final answerStyle = MinuteType.secondary.copyWith(color: colors.mute);
    final answer = this.answer;

    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: Container(
        constraints: const BoxConstraints(minHeight: MinuteMetrics.touchTarget),
        padding: settingsRowPadding,
        child: stackedRows(context) || answer == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(label, style: labelStyle)),
                      mark,
                    ],
                  ),
                  if (answer != null) ...[
                    const SizedBox(height: MinuteSpace.xxs),
                    Text(answer, style: answerStyle),
                  ],
                ],
              )
            : Row(
                children: [
                  Text(label, style: labelStyle),
                  const SizedBox(width: MinuteSpace.md),
                  Expanded(
                    child: Text(
                      answer,
                      textAlign: TextAlign.end,
                      style: answerStyle,
                    ),
                  ),
                  const SizedBox(width: MinuteSpace.xs),
                  mark,
                ],
              ),
      ),
    );
  }
}

/// A question with two answers, changed where it is asked. The word stands
/// beside the switch: which side is on is not something to know by heart.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.detail,
    super.key,
  });

  final String label;

  /// What turning it on does, under the row, where the page does not say it.
  final String? detail;

  final bool value;

  /// Null while it cannot be changed.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final detail = this.detail;
    final change = onChanged;
    final onTap = change == null ? null : () => change(!value);

    return Semantics(
      container: true,
      toggled: value,
      enabled: onTap != null,
      label: [label, ?detail].join('. '),
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: MinuteMetrics.touchTarget,
          ),
          padding: settingsRowPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: MinuteType.body.copyWith(color: colors.text),
                    ),
                  ),
                  const SizedBox(width: MinuteSpace.md),
                  Text(
                    value ? 'On' : 'Off',
                    style: MinuteType.body.copyWith(
                      color: value ? colors.text : colors.mute,
                    ),
                  ),
                  const SizedBox(width: MinuteSpace.md),
                  _SwitchMark(on: value),
                ],
              ),
              if (detail != null) ...[
                const SizedBox(height: MinuteSpace.xs),
                Text(
                  detail,
                  style: MinuteType.secondary.copyWith(color: colors.mute),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The switch itself: luminance and position, and square like the rest.
class _SwitchMark extends StatelessWidget {
  const _SwitchMark({required this.on});

  final bool on;

  static const double _knob = 18;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return AnimatedContainer(
      duration: MinuteMotion.micro,
      curve: MinuteMotion.enterCurve,
      width: 44,
      height: _knob + 2 * MinuteSpace.xs,
      padding: const EdgeInsets.all(MinuteSpace.xs),
      alignment: on
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      decoration: BoxDecoration(
        color: on ? colors.bright : colors.line,
        borderRadius: MinuteRadius.control,
      ),
      child: Container(
        width: _knob,
        height: _knob,
        decoration: BoxDecoration(
          color: on ? colors.onBright : colors.panel,
          borderRadius: const BorderRadius.all(Radius.circular(3)),
        ),
      ),
    );
  }
}

/// `EXPORT`, `THE EXCEPTION` — tracked caps over a full-width rule.
///
/// For the prose sub-screens (Storage, Privacy), where a section is a passage
/// of text rather than a panel of rows.
class SectionHeader extends StatelessWidget {
  const SectionHeader({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MinuteSpace.gutter,
            MinuteSpace.xl,
            MinuteSpace.gutter,
            MinuteSpace.xs,
          ),
          child: Semantics(
            header: true,
            child: Text(
              label,
              style: MinuteType.label.copyWith(color: colors.mute),
            ),
          ),
        ),
        const Rule(),
      ],
    );
  }
}

/// The standard frame for a Settings sub-screen: a back button, a display
/// title, and a scrolling body.
///
/// The title is [MinuteType.display] rather than the small centred label
/// Material puts in an `AppBar`. A sub-screen that arrives with the same title
/// in the top-left is unmistakably the same app as the one you left.
class SettingsSubScreen extends StatelessWidget {
  const SettingsSubScreen({
    required this.title,
    required this.children,
    super.key,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Scaffold(
      backgroundColor: colors.void_,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                left: MinuteSpace.xs,
                right: MinuteSpace.gutter,
                bottom: MinuteSpace.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  BackButton(color: colors.text),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.4,
                        child: Text(
                          title,
                          style: MinuteType.display.copyWith(
                            color: colors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: MinuteSpace.xxxl),
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A sheet's title and the one sentence that says what the choice is for.
class SheetHeader extends StatelessWidget {
  const SheetHeader({required this.title, this.blurb, super.key});

  final String title;
  final String? blurb;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final blurb = this.blurb;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.xs,
        MinuteSpace.gutter,
        MinuteSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: MinuteType.heading.copyWith(color: colors.text),
            ),
          ),
          if (blurb != null) ...[
            const SizedBox(height: MinuteSpace.xxs),
            Text(
              blurb,
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ],
        ],
      ),
    );
  }
}

/// A small caps label inside a sheet: `ON THIS PHONE`, `GET ANOTHER`.
class SheetLabel extends StatelessWidget {
  const SheetLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      MinuteSpace.gutter,
      MinuteSpace.lg,
      MinuteSpace.gutter,
      MinuteSpace.xs,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: MinuteType.label.copyWith(
          color: MinuteTheme.colorsOf(context).mute,
        ),
      ),
    ),
  );
}

/// The selected look every settings sheet shares.
///
/// Luminance, never hue: the chosen row steps up to `ridge`, its title goes to
/// the strong weight, and the tick is drawn in `text` rather than `mute` — the
/// old grey tick at 13pt was the faintest mark on the sheet, on the one row
/// that mattered.
class SheetChoice extends StatelessWidget {
  const SheetChoice({
    required this.title,
    required this.selected,
    required this.onTap,
    this.detail,
    this.trailing,
    this.extra,
    super.key,
  });

  final String title;
  final String? detail;
  final bool selected;

  /// A reading beside the title — the size, in mono.
  final String? trailing;

  /// A line under the detail in `text`: `Ready. Tap to use it.`.
  final String? extra;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final detail = this.detail;
    final trailing = this.trailing;
    final extra = this.extra;

    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: MinuteMotion.micro,
          constraints: const BoxConstraints(
            minHeight: MinuteMetrics.touchTarget,
          ),
          color: selected ? colors.ridge : Colors.transparent,
          padding: const EdgeInsets.symmetric(
            horizontal: MinuteSpace.gutter,
            vertical: MinuteSpace.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style:
                          (selected ? MinuteType.bodyStrong : MinuteType.body)
                              .copyWith(color: colors.text),
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: MinuteSpace.xxs),
                      Text(
                        detail,
                        style: MinuteType.secondary.copyWith(
                          color: colors.mute,
                        ),
                      ),
                    ],
                    if (extra != null) ...[
                      const SizedBox(height: MinuteSpace.xxs),
                      Text(
                        extra,
                        style: MinuteType.secondary.copyWith(
                          color: colors.text,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: MinuteSpace.sm),
                Text(
                  trailing,
                  style: MinuteType.reading_.copyWith(color: colors.mute),
                ),
              ],
              const SizedBox(width: MinuteSpace.sm),
              SizedBox(
                width: MinuteSpace.lg,
                child: selected
                    ? Text(
                        '✓',
                        style: MinuteType.bodyStrong.copyWith(
                          color: colors.text,
                        ),
                        semanticsLabel: 'selected',
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One choice inside a settings bottom sheet that returns a value.
class SheetOption<T> extends StatelessWidget {
  const SheetOption({
    super.key,
    required this.title,
    required this.detail,
    required this.selected,
    required this.value,
  });

  final String title;
  final String detail;
  final bool selected;
  final T value;

  @override
  Widget build(BuildContext context) => SheetChoice(
    title: title,
    detail: detail,
    selected: selected,
    onTap: () => Navigator.of(context).pop(value),
  );
}

/// The frame every settings sheet opens in.
///
/// Scroll-controlled and capped at 92% of the screen, sized to its content
/// below that. The default modal sheet stops at 9/16 of the screen, which put a
/// fifteen-option picker in a half-height window.
///
/// [dismissible] is false for a sheet someone writes in: a tap beside it or a
/// stray drag would throw the words away, so its own buttons close it.
Future<T?> showSettingsSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  String? blurb,
  bool dismissible = true,
}) {
  final colors = MinuteTheme.colorsOf(context);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: colors.panel,
    isScrollControlled: true,
    useSafeArea: true,
    // The one place depth is allowed. Everything else in this app is tint.
    showDragHandle: dismissible,
    isDismissible: dismissible,
    enableDrag: dismissible,
    // Measured from the space the route gives the sheet rather than from
    // the screen, so a sheet opened under a keyboard or a split view is
    // still capped against what it actually has.
    builder: (context) => LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.92),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The room the handle would have taken.
            if (!dismissible) const SizedBox(height: MinuteSpace.lg),
            SheetHeader(title: title, blurb: blurb),
            Flexible(
              child: SafeArea(top: false, child: Builder(builder: builder)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// [tile] with this row's live download laid over it.
///
/// Watched per row, by id: bytes arrive a few times a second, and nothing but
/// the row showing them has to rebuild.
ModelTile watchLiveTile(WidgetRef ref, ModelTile tile) {
  final live = ref.watch(
    modelDownloadsProvider.select((all) => all.value?[tile.spec.id]),
  );
  return ModelTile.overlay(tile, live);
}

/// A download in progress: how far, in what the phone has received, and the way
/// to stop it.
class DownloadMeter extends StatelessWidget {
  const DownloadMeter({
    required this.progress,
    required this.onCancel,
    this.percent = false,
    super.key,
  });

  final DownloadProgress progress;
  final VoidCallback onCancel;

  /// Leads the byte counts with the share they come to.
  final bool percent;

  @override
  Widget build(BuildContext context) {
    // Down, never to the nearest: 100% is a file that is here.
    final share = '${(progress.fraction * 100).floor()}%';
    final stacked = stackedRows(context);
    final reading = Semantics(
      label: '${progress.modelName} download',
      value: '$share, ${progress.byteSummary}',
      excludeSemantics: true,
      child: Readings(
        [if (percent) share, progress.byteSummary],
        style: MinuteType.reading_.copyWith(
          color: MinuteTheme.colorsOf(context).mute,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: MinuteSpace.sm),
        // Determinate, because the total is known. Real numbers under it,
        // because "downloading…" tells nobody anything.
        WorkMeter(fraction: progress.fraction),
        const SizedBox(height: MinuteSpace.xxs),
        if (stacked) ...[
          const SizedBox(height: MinuteSpace.xs),
          reading,
          QuietAction(label: 'Cancel', onTap: onCancel),
        ] else
          Row(
            children: [
              Expanded(child: reading),
              InlineAction(label: 'Cancel', endPadding: 0, onTap: onCancel),
            ],
          ),
      ],
    );
  }
}

/// Download, or the download in progress: one control for every place a model
/// can be fetched from.
///
/// [primary] makes the idle state the screen's one [ActionButton] — used only
/// where downloading is genuinely the single thing to do (nothing on the phone
/// can do this job yet). Everywhere else it is a [QuietAction].
class DownloadControl extends ConsumerWidget {
  const DownloadControl({
    required this.tile,
    this.primary = false,
    this.onStarted,
    super.key,
  });

  /// Already overlaid with its live download (see [watchLiveTile]).
  final ModelTile tile;

  final bool primary;

  /// Told when the user starts a download here, so a picker can remember to
  /// say `Ready. Tap to use it.` when it lands.
  final VoidCallback? onStarted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final controller = ref.read(settingsControllerProvider.notifier);
    final spec = tile.spec;
    final download = tile.download;

    if (download != null) {
      return DownloadMeter(
        progress: download,
        onCancel: () => unawaited(controller.cancel(spec)),
      );
    }

    if (tile.verifying) {
      return Padding(
        padding: const EdgeInsets.only(top: MinuteSpace.sm),
        child: Text(
          'Checking file…',
          style: MinuteType.secondary.copyWith(color: colors.mute),
        ),
      );
    }

    final label = fetchLabel(tile);
    void start() {
      onStarted?.call();
      unawaited(controller.download(spec));
    }

    if (primary) {
      return Padding(
        padding: const EdgeInsets.only(top: MinuteSpace.md),
        child: ActionButton(
          // The first time, it is the only thing here that names the model.
          label: label == 'Download'
              ? '$label ${spec.displayName} (${formatBytes(spec.totalBytes)})'
              : label,
          onTap: start,
        ),
      );
    }
    return QuietAction(label: label, onTap: start);
  }
}

/// A state line: the word as a [Tag], then the detail.
class ModelStateText extends StatelessWidget {
  const ModelStateText({required this.line, super.key});

  final ModelStateLine line;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final tone = switch (line.tone) {
      ModelTone.inUse => colors.text,
      ModelTone.quiet => colors.mute,
      ModelTone.failed => colors.alert,
    };
    final tag = line.tag;

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: MinuteSpace.sm,
      runSpacing: MinuteSpace.xxs,
      children: [
        if (tag != null) Tag(tag, tone: tone),
        Text(
          line.detail,
          style: MinuteType.secondary.copyWith(
            color: line.tone == ModelTone.failed ? colors.alert : colors.mute,
          ),
        ),
      ],
    );
  }
}
