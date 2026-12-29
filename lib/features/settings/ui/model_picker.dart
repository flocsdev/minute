// DESIGN BRIEF: someone who wants a job done by a different model — usually
// because the automatic answer is too slow on their phone, or because there
// is nothing on the phone yet.
// LANGUAGE: instrument · live · candid → a row that leads with the model's
// name, and a sheet that offers what this phone can use now and fetches the
// rest from where the user already is.

// Framework: Flutter
// Screen: Settings → a job's model

/// **Job:** name the model that does a job, and let the user change it.
/// **Hero:** the model's name.
///
/// ## The row
///
/// Leads with the model — `Parakeet`, in the strong weight — because that is
/// the fact the row exists to state. It used to be the quietest text on the
/// line, 13pt grey after "Automatic · ", while the job label that never changes
/// took the bright 15pt slot. Whether Minute picked it or the user did is a
/// tag beside it (`AUTO` / `CHOSEN`) rather than a word glued to the name.
///
/// ## The sheet
///
/// Three parts, in the order the user needs them
/// (`docs/design/01-settings-revamp.md` §3.3):
///
/// 1. **On this phone** — Automatic, then every downloaded model this phone
///    can run. All selectable.
/// 2. **Get another** — up to three this phone can run, best first, each with
///    its own download. A finished one moves up and says `Ready. Tap to use it.`;
///    it is *not* selected for the user, because a job's model changing by
///    itself minutes after a tap is the silent switch the rest of the app works
///    to avoid.
/// 3. **The rest** — one line that counts what this phone cannot run and opens
///    the Models screen filtered to this kind.
///
/// This replaces a sheet that listed every catalog entry, most of them
/// disabled. The reason it did that — *the user should know a model exists and
/// what it would cost* — still holds, and is met by the counted link rather
/// than by fourteen rows the user could not tap.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/memory_probe.dart';
import '../../../core/models/model_catalog.dart';
import '../../../core/models/model_selection.dart';
import '../../../core/settings/preferences.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../model_state_line.dart';
import '../settings_controller.dart';
import 'models_screen.dart';
import 'settings_parts.dart';

/// One job's model: its name, who picked it, and a way to change it.
class ModelPickerRow extends ConsumerWidget {
  const ModelPickerRow({
    required this.roles,
    required this.job,
    required this.state,
    this.sameAs,
    this.offerSplit = false,
    super.key,
  });

  /// Usually one. Cleanup and summaries share a row while they agree, and a
  /// choice made on it is written to both.
  final List<ModelRole> roles;

  /// The job, in the user's words, as the row's second line says it.
  final String job;

  final SettingsState state;

  /// Another job using the same model, said instead of repeating its size:
  /// `Same model as cleanup`.
  final String? sameAs;

  /// Whether the sheet offers to give summaries their own model.
  final bool offerSplit;

  ModelRole get _role => roles.first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final selection = state.selections[_role];
    final spec = selection?.spec;

    if (spec == null) {
      return _EmptyModelRow(
        role: _role,
        state: state,
        onTap: () => _open(context, ref),
      );
    }

    final auto = selection?.origin != SelectionOrigin.pinned;
    final facts = [job, sameAs ?? formatBytes(spec.totalBytes)];
    final warning = warningLine(selection, state.reading);
    final warns = selection?.warning == SelectionWarning.aboveTier;

    return Pressable(
      onTap: () => _open(context, ref),
      semanticLabel: [
        '$job, ${auto ? 'automatic' : 'chosen'}, ${spec.displayName}',
        ?warning,
      ].join('. '),
      child: Padding(
        padding: settingsRowPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    spec.displayName,
                    style: MinuteType.bodyStrong.copyWith(color: colors.text),
                  ),
                ),
                if (!stackedRows(context)) ...[
                  const SizedBox(width: MinuteSpace.sm),
                  Tag(auto ? 'AUTO' : 'CHOSEN'),
                ],
                const SizedBox(width: MinuteSpace.xs),
                const Chevron(),
              ],
            ),
            const SizedBox(height: MinuteSpace.xxs),
            if (stackedRows(context)) ...[
              Tag(auto ? 'AUTO' : 'CHOSEN'),
              const SizedBox(height: MinuteSpace.xxs),
            ],
            Readings(
              facts,
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
            if (warning != null) ...[
              const SizedBox(height: MinuteSpace.xxs),
              Text(
                warning,
                // `warn` is "approaching a limit", which a pick above this
                // phone's rating is. A pin that fell back is a fact already
                // handled, so it stays `mute`.
                style: MinuteType.secondary.copyWith(
                  color: warns ? colors.warn : colors.mute,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final split = await showModelPickerSheet(
      context,
      roles: roles,
      title: job,
      offerSplit: offerSplit,
    );
    if (!split || !context.mounted) return;
    await showModelPickerSheet(
      context,
      roles: const [ModelRole.summary],
      title: 'Summaries',
    );
  }
}

/// Nothing on this phone can do the job yet.
///
/// Says what that costs in the user's terms, and — for transcription, the one
/// job the app cannot work without — carries the screen's single primary
/// action: the download that fixes it.
class _EmptyModelRow extends ConsumerWidget {
  const _EmptyModelRow({
    required this.role,
    required this.state,
    required this.onTap,
  });

  final ModelRole role;
  final SettingsState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    // Ask draws on the same language models as cleanup. While cleanup's row
    // is already offering the download, offering it again here would put two
    // buttons for one file on one screen.
    final waitsOnCleanup =
        role == ModelRole.agent &&
        state.selections[ModelRole.cleanup]?.spec == null &&
        state.obtainableFor(ModelRole.cleanup).isNotEmpty;
    final suggestion = waitsOnCleanup
        ? null
        : state.obtainableFor(role).firstOrNull;
    final (title, consequence) = switch (role) {
      // The old speech model is on the phone and nothing may use it.
      ModelRole.asr when _retiredPresent(state, role) => (
        'Speech model retired',
        "${_whyRetired(state, role)}. Recordings can't be transcribed until "
            'you download it.',
      ),
      ModelRole.asr || ModelRole.asrStreaming => (
        'No speech model yet',
        "Recordings can't be transcribed until one is downloaded",
      ),
      // The old speaker model is on the phone and nothing may use it. Said,
      // rather than the row reading as though nothing was ever downloaded.
      ModelRole.speakerEmbedding when _retiredPresent(state, role) => (
        'Speaker model retired',
        "The old one couldn't reliably tell voices apart. New recordings "
            "won't say who spoke until you download its replacement.",
      ),
      ModelRole.speakerEmbedding => (
        'No speaker model yet',
        "Transcripts won't say who spoke",
      ),
      ModelRole.cleanup || ModelRole.summary => (
        'No language model yet',
        'Cleanup uses rules only, and there are no summaries',
      ),
      ModelRole.agent => (
        'No language model yet',
        "Ask can't answer on this device",
      ),
      ModelRole.search => (
        'No search model yet',
        'Ask finds the words you use, not the same thing said in other words',
      ),
    };
    final detail = switch (suggestion) {
      _ when waitsOnCleanup => 'Uses the cleanup model once one is downloaded',
      null => 'None fits this phone. $consequence.',
      _ => consequence,
    };

    return Padding(
      padding: settingsRowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Pressable(
            onTap: onTap,
            semanticLabel: '$title. $detail',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: MinuteType.bodyStrong.copyWith(
                          color: colors.text,
                        ),
                      ),
                    ),
                    const Chevron(),
                  ],
                ),
                const SizedBox(height: MinuteSpace.xxs),
                Text(
                  detail,
                  style: MinuteType.secondary.copyWith(color: colors.mute),
                ),
              ],
            ),
          ),
          if (suggestion != null)
            _SuggestedDownload(
              tile: suggestion,
              // Bright only for the job the app cannot work without. A fresh
              // install is missing three models, and three primaries is none.
              primary: role == ModelRole.asr,
            ),
        ],
      ),
    );
  }
}

List<ModelSpec> _retiredOnPhone(SettingsState state, ModelRole role) => [
  for (final tile in state.candidatesFor(role))
    if (tile.spec.isRetired && tile.status.isPresent) tile.spec,
];

bool _retiredPresent(SettingsState state, ModelRole role) =>
    _retiredOnPhone(state, role).isNotEmpty;

/// The catalog's own reason, and whose it is when more than one is here.
String _whyRetired(SettingsState state, ModelRole role) {
  final retired = _retiredOnPhone(state, role);
  if (retired case [final only]) return '${only.retiredBecause}';
  return [
    for (final spec in retired) '${spec.displayName}: ${spec.retiredBecause}',
  ].join('. ');
}

class _SuggestedDownload extends ConsumerWidget {
  const _SuggestedDownload({required this.tile, required this.primary});

  final ModelTile tile;
  final bool primary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final live = watchLiveTile(ref, tile);
    final spec = live.spec;
    final busy = live.isDownloading || live.verifying;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (live.errorMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: MinuteSpace.xs),
            child: ModelStateText(line: describeModel(live)),
          )
        // The primary button names the model and its size itself; a quiet
        // one is just "Download", so the line above it has to.
        else if (!primary && !busy)
          Padding(
            padding: const EdgeInsets.only(top: MinuteSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Readings(
                  [spec.displayName, formatBytes(spec.totalBytes)],
                  style: MinuteType.secondary.copyWith(color: colors.mute),
                ),
                Text(
                  spec.subtitle,
                  style: MinuteType.secondary.copyWith(color: colors.mute),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: DownloadControl(tile: live, primary: primary && !busy),
        ),
      ],
    );
  }
}

/// The one honest sentence a selection owes the user, or null.
String? warningLine(ModelSelection? selection, MemoryReading? reading) =>
    switch (selection?.warning) {
      SelectionWarning.aboveTier => _aboveTierLine(selection?.spec, reading),
      SelectionWarning.pinnedModelMissing =>
        'The model you chose is not on this device, so '
            '${selection?.spec?.displayName ?? 'nothing'} is used instead',
      SelectionWarning.pinnedModelRetired =>
        'The model you chose was retired, so '
            '${selection?.spec?.displayName ?? 'nothing'} is used instead',
      null => null,
    };

/// A pin made before this device was gated — the picker no longer offers it
/// to anyone else, but a choice already stored is honoured and said out loud.
String _aboveTierLine(ModelSpec? spec, MemoryReading? reading) {
  final floor = spec?.minRamBytes;
  if (floor == null) return 'Heavier than this device is rated for';
  final needs = 'Needs a phone with ${nominalFloorGb(floor)} GB';
  final has = reading == null
      ? ''
      : ', and this one has ${nominalRamGb(reading.totalBytes)} GB';
  return '$needs$has. Minute will try anyway and may refuse the load.';
}

/// The one sentence a picker sheet opens with.
String _blurbFor(ModelRole role) => switch (role) {
  ModelRole.asr ||
  ModelRole.asrStreaming => 'Turns speech into text, on this phone.',
  // The consequence of switching, said where the switch is made: voices are
  // learned per model, and nothing else here would warn that the next
  // recording will not know anyone. Nothing is lost — switching back finds
  // everyone — so it is a sentence, not a confirmation.
  ModelRole.speakerEmbedding =>
    'Tells voices apart, on this phone. Each model learns voices its own '
        'way: after a switch, Settings can teach the new one the voices you '
        'have from kept audio.',
  ModelRole.cleanup =>
    'Rewrites a transcript when you ask, and writes summaries unless they '
        'have their own model.',
  ModelRole.summary => 'Writes the summary at the end of a recording.',
  ModelRole.agent => 'Answers questions across your recordings, on this phone.',
  ModelRole.search =>
    'Lets Ask find a conversation that said the same thing in other words, '
        'or in another language. Runs on this phone.',
};

/// Opens the picker for [roles]. Returns true when the user asked to give
/// summaries their own model, so the caller can open that picker next.
Future<bool> showModelPickerSheet(
  BuildContext context, {
  required List<ModelRole> roles,
  required String title,
  bool offerSplit = false,
}) async {
  final split = await showSettingsSheet<bool>(
    context,
    title: title,
    blurb: _blurbFor(roles.first),
    builder: (context) => _PickerBody(roles: roles, offerSplit: offerSplit),
  );
  return split ?? false;
}

/// The sheet's list. Watches the controller rather than taking a snapshot, so
/// a download that finishes while the sheet is open moves its row up.
class _PickerBody extends ConsumerStatefulWidget {
  const _PickerBody({required this.roles, required this.offerSplit});

  final List<ModelRole> roles;
  final bool offerSplit;

  @override
  ConsumerState<_PickerBody> createState() => _PickerBodyState();
}

class _PickerBodyState extends ConsumerState<_PickerBody> {
  /// Downloads started from this sheet. When one lands it says
  /// `Ready. Tap to use it.` rather than being selected behind the user's back.
  final Set<String> _fetched = {};

  ModelRole get _role => widget.roles.first;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);

    // One haptic beat when something fetched from here becomes usable — the
    // non-visual half of the row moving up.
    ref.listen(settingsControllerProvider, (previous, next) {
      final before = {
        for (final t in previous?.value?.usableFor(_role) ?? <ModelTile>[])
          t.spec.id,
      };
      final arrived = (next.value?.usableFor(_role) ?? <ModelTile>[]).any(
        (t) => _fetched.contains(t.spec.id) && !before.contains(t.spec.id),
      );
      if (arrived) unawaited(MinuteHaptics.thresholdCrossed());
    });

    final state = ref.watch(settingsControllerProvider).value;
    if (state == null) return const SizedBox.shrink();

    final current = state.choices[_role] ?? const AutomaticChoice();
    final automaticName = state.selections[_role]?.spec?.displayName;
    final usable = state.usableFor(_role);
    final obtainable = state.obtainableFor(_role).take(3).toList();
    final tooLarge = state.tooLargeFor(_role);
    final noun = kindNoun(_role.kind);

    return AnimatedSize(
      duration: enterDuration(context),
      curve: MinuteMotion.enterCurve,
      alignment: Alignment.topCenter,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          const SheetLabel('ON THIS PHONE'),
          SheetChoice(
            title: 'Automatic',
            detail: automaticName == null
                ? 'Nothing on this phone yet'
                : 'Picks $automaticName for this phone',
            selected: current is AutomaticChoice,
            onTap: () => _choose(const AutomaticChoice()),
          ),
          for (final tile in usable)
            SheetChoice(
              title: tile.spec.displayName,
              trailing: formatBytes(tile.spec.totalBytes),
              detail: _usableDetail(state, tile),
              extra: _fetched.contains(tile.spec.id)
                  ? 'Ready. Tap to use it.'
                  : null,
              selected:
                  current is PinnedChoice && current.modelId == tile.spec.id,
              onTap: () => _choose(PinnedChoice(tile.spec.id)),
            ),
          if (obtainable.isNotEmpty) ...[
            const SheetLabel('GET ANOTHER'),
            for (final (index, tile) in obtainable.indexed)
              _ObtainRow(
                tile: tile,
                // Bright only when nothing is on the phone: then downloading
                // really is the one thing to do here.
                primary: usable.isEmpty && index == 0,
                onStarted: () => setState(() => _fetched.add(tile.spec.id)),
              ),
          ],
          const SizedBox(height: MinuteSpace.sm),
          Pressable(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    ModelsScreen(initialFilter: ModelFilter.of(_role.kind)),
              ),
            ),
            child: Container(
              constraints: const BoxConstraints(
                minHeight: MinuteMetrics.touchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: MinuteSpace.gutter,
              ),
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tooLarge == 0
                          ? 'All $noun models'
                          : 'All $noun models, including $tooLarge too large for this '
                                'phone',
                      style: MinuteType.body.copyWith(color: colors.text),
                    ),
                  ),
                  const Chevron(),
                ],
              ),
            ),
          ),
          if (widget.offerSplit)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MinuteSpace.gutter,
              ),
              child: QuietAction(
                label: 'Use a different model for summaries',
                onTap: () => Navigator.of(context).pop(true),
              ),
            ),
        ],
      ),
    );
  }

  String _usableDetail(SettingsState state, ModelTile tile) {
    final others = [
      for (final role in state.rolesUsing(tile.spec))
        if (!widget.roles.contains(role)) role,
    ];
    if (others.isEmpty) return tile.spec.subtitle;
    return '${tile.spec.subtitle}. Also used by ${rolesLabel(others)}.';
  }

  Future<void> _choose(ModelChoice choice) async {
    final controller = ref.read(settingsControllerProvider.notifier);
    Navigator.of(context).pop(false);
    for (final role in widget.roles) {
      await controller.choose(role, choice);
    }
  }
}

/// A model this phone can run and does not have, with its own download.
class _ObtainRow extends ConsumerWidget {
  const _ObtainRow({
    required this.tile,
    required this.primary,
    required this.onStarted,
  });

  final ModelTile tile;
  final bool primary;
  final VoidCallback onStarted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final live = watchLiveTile(ref, tile);
    final spec = live.spec;
    final failed = live.errorMessage != null;
    final busy = live.isDownloading || live.verifying;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.sm,
        MinuteSpace.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  spec.displayName,
                  style: MinuteType.body.copyWith(color: colors.text),
                ),
              ),
              const SizedBox(width: MinuteSpace.sm),
              Text(
                formatBytes(spec.totalBytes),
                style: MinuteType.reading_.copyWith(color: colors.mute),
              ),
            ],
          ),
          const SizedBox(height: MinuteSpace.xxs),
          if (failed)
            ModelStateText(line: describeModel(live))
          else
            Text(
              spec.subtitle,
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: DownloadControl(
              tile: live,
              primary: primary && !busy,
              onStarted: onStarted,
            ),
          ),
        ],
      ),
    );
  }
}
