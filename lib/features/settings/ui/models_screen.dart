// DESIGN BRIEF: someone reclaiming space, or deliberately fetching a better
// model — the rare, deliberate visit, not the common one.
// LANGUAGE: instrument · live · candid → a ledger sorted by what is true of
// each file on this phone, with real byte counts and a word for every state.

// Framework: Flutter
// Screen: Settings → Models

/// **Job:** see every model file this app can hold, and add or remove one.
/// **Hero:** the byte total.
///
/// ## Sorted by state, not by catalog
///
/// This screen was "Downloads": every catalog entry in catalog order, split by
/// kind, with a grey `✓` as the only difference between a file on the phone
/// and one that was not. Answering *"what do I have?"* meant reading all
/// twenty-eight rows. It is now four shelves, in the order the questions come
/// (`docs/design/01-settings-revamp.md` §3.5):
///
/// - **On this phone** — and which jobs each file is doing.
/// - **Downloading** — only while something is.
/// - **Available** — what this phone can run and does not have.
/// - **Not for this phone** — collapsed and counted. Listed, not hidden: the
///   user is owed the fact that a model exists and why they cannot have it.
///
/// Every row states its condition through `describeModel`, the same words the
/// picker and the Settings index use.
///
/// ## Delete asks
///
/// It used to be one tap with no confirmation, and could take the model a job
/// was running on. The confirm now names the file and its size, and says what
/// each job it was doing will do instead — computed by the same `selectModel`
/// the app runs at launch, so it is right rather than reassuring.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/db/tables/models.dart';
import '../../../core/models/model_catalog.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../device_fit.dart';
import '../llm_benchmark_controller.dart';
import '../model_state_line.dart';
import '../settings_controller.dart';
import 'settings_parts.dart';

/// Which kinds of model the list shows.
enum ModelFilter {
  all('All'),
  speech('Speech'),
  voices('Voices'),
  language('Language');

  const ModelFilter(this.label);

  final String label;

  /// The filter a picker for [kind] opens the list on.
  static ModelFilter of(ModelKind kind) => switch (kind) {
    ModelKind.asr || ModelKind.asrStreaming || ModelKind.vad => speech,
    ModelKind.speakerEmbedding || ModelKind.speakerSegmentation => voices,
    ModelKind.llm || ModelKind.embedding => language,
  };

  bool includes(ModelKind kind) => this == all || of(kind) == this;
}

class ModelsScreen extends ConsumerStatefulWidget {
  const ModelsScreen({this.initialFilter = ModelFilter.all, super.key});

  final ModelFilter initialFilter;

  @override
  ConsumerState<ModelsScreen> createState() => _ModelsScreenState();
}

class _ModelsScreenState extends ConsumerState<ModelsScreen> {
  late ModelFilter _filter = widget.initialFilter;
  bool _showNotForThisPhone = false;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(settingsControllerProvider);
    // Which shelf a row sits on depends on whether it is downloading, so the
    // list re-sorts when a transfer changes phase — and only then. Byte counts
    // go straight to the row showing them.
    ref.watch(
      modelDownloadsProvider.select(
        (all) => [
          for (final MapEntry(:key, :value) in (all.value ?? const {}).entries)
            '$key:${value.phase.name}',
        ].join(','),
      ),
    );

    return switch (async) {
      AsyncData(:final value) => SettingsSubScreen(
        title: 'Models',
        children: _children(value),
      ),
      AsyncError(:final error) => SettingsSubScreen(
        title: 'Models',
        children: [_ReadFailed(error: error)],
      ),
      // LOADING: the file list is unknown until the registry has stat'd every
      // path, and that is fast. A skeleton would flash.
      _ => const SettingsSubScreen(title: 'Models', children: []),
    };
  }

  List<Widget> _children(SettingsState state) {
    final downloads = ref.read(modelDownloadsProvider).value ?? const {};
    final asksOnDevice = ref.watch(onlineRouteProvider) == null;

    final shelves = <ModelShelf, List<ModelTile>>{
      for (final shelf in ModelShelf.values) shelf: [],
    };
    for (final tile in state.tiles) {
      if (!_filter.includes(tile.spec.kind)) continue;
      // A retired model is listed only while its file is still here to
      // delete. Offering it would be offering something known not to work.
      if (tile.spec.isRetired && !tile.status.isPresent) continue;
      final live = ModelTile.overlay(tile, downloads[tile.spec.id]);
      shelves[shelfFor(live)]?.add(tile);
    }

    List<ModelRole> usedBy(ModelTile t) =>
        state.rolesUsing(t.spec, asksOnDevice: asksOnDevice);

    // In use first, then the largest: the files that matter most to keep, and
    // the ones that would free the most if not.
    final onPhone = shelves[ModelShelf.onPhone] ?? []
      ..sort((a, b) {
        final used = usedBy(b).length.compareTo(usedBy(a).length);
        if (used != 0) return used;
        return b.spec.totalBytes.compareTo(a.spec.totalBytes);
      });
    // Smallest first: a list of things to fetch reads as a price list.
    final available = shelves[ModelShelf.available] ?? []
      ..sort((a, b) => a.spec.totalBytes.compareTo(b.spec.totalBytes));
    final downloading = shelves[ModelShelf.downloading] ?? [];
    final notForThisPhone = shelves[ModelShelf.notForThisPhone] ?? [];

    Widget row(ModelTile t) =>
        _ModelRow(tile: t, usedBy: usedBy(t), state: state);

    return [
      _Total(state: state),
      _FilterBar(
        selected: _filter,
        onSelected: (f) => setState(() => _filter = f),
      ),
      if (onPhone.isNotEmpty)
        SettingsGroup(
          label: 'ON THIS PHONE',
          count: onPhone.length,
          children: onPhone.map(row).toList(),
        ),
      if (downloading.isNotEmpty)
        SettingsGroup(
          label: 'DOWNLOADING',
          count: downloading.length,
          children: downloading.map(row).toList(),
        ),
      if (available.isNotEmpty)
        SettingsGroup(
          label: 'AVAILABLE',
          count: available.length,
          children: available.map(row).toList(),
        ),
      if (notForThisPhone.isNotEmpty)
        SettingsGroup(
          label: 'NOT FOR THIS PHONE',
          count: notForThisPhone.length,
          trailing: _ToggleLabel(
            expanded: _showNotForThisPhone,
            onTap: () =>
                setState(() => _showNotForThisPhone = !_showNotForThisPhone),
          ),
          children: _showNotForThisPhone
              ? notForThisPhone.map(row).toList()
              : const [],
        ),
    ];
  }
}

/// What the whole catalog costs, before any individual row.
///
/// The number people arrive wanting. Putting it under the twentieth row would
/// make them add it up themselves.
class _Total extends StatelessWidget {
  const _Total({required this.state});

  final SettingsState state;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final kept = state.tiles.where((t) => t.status.isPresent).length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.sm,
        MinuteSpace.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Model files on this phone',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
          const SizedBox(height: MinuteSpace.xxs),
          Text(
            formatBytes(state.modelBytes),
            style: MinuteType.heading.copyWith(
              fontFamily: MinuteFonts.mono,
              color: colors.text,
            ),
          ),
          const SizedBox(height: MinuteSpace.xxs),
          Text(
            '${formatCount(kept, 'model', 'models')} kept. Deleting one never '
            'deletes a transcript.',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
        ],
      ),
    );
  }
}

/// All, Speech, Voices, Language.
///
/// Selected is luminance — a `ridge` step and `text` — never a hue.
class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onSelected});

  final ModelFilter selected;
  final ValueChanged<ModelFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter - MinuteSpace.sm,
        MinuteSpace.md,
        MinuteSpace.gutter,
        0,
      ),
      child: Wrap(
        spacing: MinuteSpace.xxs,
        children: [
          for (final filter in ModelFilter.values)
            Semantics(
              selected: filter == selected,
              child: Pressable(
                onTap: () => onSelected(filter),
                semanticLabel: '${filter.label} models',
                // Centred by factor, not by `alignment:` — an aligned
                // Container fills the width it is offered, which in a Wrap is
                // one chip per line.
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: MinuteMetrics.touchTarget,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: AnimatedContainer(
                      duration: MinuteMotion.micro,
                      padding: const EdgeInsets.symmetric(
                        horizontal: MinuteSpace.md,
                        vertical: MinuteSpace.xs,
                      ),
                      decoration: BoxDecoration(
                        color: filter == selected
                            ? colors.ridge
                            : Colors.transparent,
                        borderRadius: MinuteRadius.control,
                      ),
                      child: Text(
                        filter.label,
                        style:
                            (filter == selected
                                    ? MinuteType.bodyStrong
                                    : MinuteType.body)
                                .copyWith(
                                  color: filter == selected
                                      ? colors.text
                                      : colors.mute,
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

class _ToggleLabel extends StatelessWidget {
  const _ToggleLabel({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    semanticLabel: expanded ? 'Hide' : 'Show',
    child: Container(
      constraints: const BoxConstraints(
        minHeight: MinuteMetrics.touchTarget,
        minWidth: MinuteMetrics.touchTarget,
      ),
      alignment: Alignment.centerRight,
      child: Text(
        expanded ? 'Hide' : 'Show',
        style: MinuteType.body.copyWith(
          color: MinuteTheme.colorsOf(context).text,
        ),
      ),
    ),
  );
}

/// One model file: its name, and the one state line every surface shares.
class _ModelRow extends ConsumerWidget {
  const _ModelRow({
    required this.tile,
    required this.usedBy,
    required this.state,
  });

  final ModelTile tile;
  final List<ModelRole> usedBy;
  final SettingsState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final live = watchLiveTile(ref, tile);
    final line = describeModel(live, usedBy: usedBy, reading: state.reading);
    final gated = !live.status.availableOnThisDevice && !live.status.isPresent;
    final canFetch =
        shelfFor(live) == ModelShelf.available ||
        (live.status.state == ModelState.corrupt && !gated);

    return Pressable(
      onTap: () => unawaited(_showModelSheet(context, tile, usedBy)),
      semanticLabel: [live.spec.displayName, ?line.tag, line.detail].join(', '),
      child: Padding(
        padding: settingsRowPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    live.spec.displayName,
                    style: MinuteType.title.copyWith(
                      // A gated model is listed, not hidden — the user should
                      // know it exists and why they cannot have it.
                      color: gated ? colors.mute : colors.text,
                    ),
                  ),
                ),
                if (canFetch && !live.isDownloading && !live.verifying)
                  // Inline only here: fetching is the one action this shelf is
                  // for. Everything else lives in the row's sheet.
                  DownloadControl(tile: live)
                else
                  const Chevron(),
              ],
            ),
            const SizedBox(height: MinuteSpace.xxs),
            ModelStateText(line: line),
            if (live.isDownloading) DownloadControl(tile: live),
          ],
        ),
      ),
    );
  }
}

/// Everything about one file, and what can be done to it.
Future<void> _showModelSheet(
  BuildContext context,
  ModelTile tile,
  List<ModelRole> usedBy,
) => showSettingsSheet<void>(
  context,
  title: tile.spec.displayName,
  blurb: tile.spec.subtitle,
  builder: (context) => _ModelSheetBody(tile: tile, usedBy: usedBy),
);

class _ModelSheetBody extends ConsumerWidget {
  const _ModelSheetBody({required this.tile, required this.usedBy});

  final ModelTile tile;
  final List<ModelRole> usedBy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(settingsControllerProvider).value;
    // The tile as it is now: a download finishing while the sheet is open
    // changes which action it offers.
    final fresh =
        state?.tiles.where((t) => t.spec.id == tile.spec.id).firstOrNull ??
        tile;
    final live = watchLiveTile(ref, fresh);
    final spec = live.spec;
    final reading = state?.reading;
    final present = live.status.isPresent;
    final gated = !live.status.availableOnThisDevice && !present;
    final busy = live.isDownloading || live.verifying;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        MinuteSpace.lg,
      ),
      children: [
        _Fact(
          label: 'State',
          child: ModelStateText(
            line: describeModel(live, usedBy: usedBy, reading: reading),
          ),
        ),
        _Fact(label: 'Size', value: formatBytes(spec.totalBytes), mono: true),
        _Fact(
          label: 'Used by',
          value: spec.kind == ModelKind.vad
              ? 'Every recording'
              : usedBy.isEmpty
              ? 'Nothing right now'
              : capitalised(rolesLabel(usedBy)),
        ),
        _Fact(
          label: 'Needs',
          value: fitLine(spec, reading) ?? 'Any phone Minute runs on',
        ),
        if (loadedMemoryLine(spec) case final memory?)
          _Fact(label: 'Memory', value: memory),
        if (spec.kind == ModelKind.llm && !spec.isRetired && present && !busy)
          _Measured(spec: spec),
        if (busy || (!present && !gated))
          Align(
            alignment: Alignment.centerLeft,
            child: DownloadControl(tile: live),
          ),
        if (present && !busy)
          QuietAction(
            label: 'Delete ${formatBytes(live.status.bytesOnDisk)}',
            destructive: true,
            onTap: () => unawaited(_confirmDelete(context, ref, live)),
          ),
      ],
    );
  }
}

/// What this model costs on this phone, measured — and the action that
/// measures it.
///
/// Quiet rather than `bright`: it is a diagnostic a few people will want, not
/// what this sheet is for.
class _Measured extends ConsumerWidget {
  const _Measured({required this.spec});

  final ModelSpec spec;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final result = ref.watch(llmBenchmarkResultProvider(spec.id));
    final run = ref.watch(llmBenchmarkControllerProvider)[spec.id];
    final running = run is BenchmarkRunning;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Fact(
          label: 'Measured',
          child: result == null
              ? Text(
                  'Not on this phone yet',
                  style: MinuteType.secondary.copyWith(color: colors.mute),
                )
              : Text(
                  benchmarkLines(result).join('\n'),
                  style: MinuteType.reading_.copyWith(color: colors.text),
                ),
        ),
        if (run case BenchmarkFailed(:final message))
          Padding(
            padding: const EdgeInsets.only(bottom: MinuteSpace.xs),
            child: ModelStateText(
              line: ModelStateLine(
                tag: 'FAILED',
                tone: ModelTone.failed,
                detail: message,
              ),
            ),
          ),
        QuietAction(
          label: switch (run) {
            BenchmarkRunning(:final stage) => benchmarkStageWord(stage),
            _ when result == null => 'Measure on this phone',
            _ => 'Measure again',
          },
          onTap: running
              ? null
              : () => unawaited(
                  ref
                      .read(llmBenchmarkControllerProvider.notifier)
                      .measure(spec),
                ),
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, this.value, this.child, this.mono = false});

  final String label;
  final String? value;
  final Widget? child;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final value = this.value;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MinuteSpace.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ),
          Expanded(
            flex: 5,
            child:
                child ??
                Text(
                  value ?? '',
                  style: (mono ? MinuteType.reading_ : MinuteType.secondary)
                      .copyWith(color: colors.text),
                ),
          ),
        ],
      ),
    );
  }
}

/// Names the file, the amount, and what every job it was doing does next.
Future<void> _confirmDelete(
  BuildContext context,
  WidgetRef ref,
  ModelTile tile,
) async {
  final colors = MinuteTheme.colorsOf(context);
  final state = ref.read(settingsControllerProvider).value;
  final spec = tile.spec;
  final size = formatBytes(tile.status.bytesOnDisk);

  final consequences = <String>[
    if (spec.kind == ModelKind.vad)
      // Record fetches what it needs before it starts (`requiredModelsProvider`).
      'Every recording needs this file. Record will download it again first.',
    for (final MapEntry(key: role, value: next)
        in (state?.afterDeleting(spec) ?? const {}).entries)
      switch ((role, next)) {
        (_, final next?) =>
          '${roleLabel(role)} will switch to ${next.displayName}.',
        (ModelRole.asr, null) => _nothingElseTranscribes(state, spec),
        (_, null) =>
          '${roleLabel(role)} will stop until you download another '
              '${kindNoun(spec.kind)} model.',
      },
    'Transcripts are never deleted.',
  ];

  // The search model leaves an index behind, and what to do with it is the
  // user's call (`docs/eng/11-semantic-search-plan.md` §0.9): kept by default,
  // because it is small and a re-download then searches at once.
  final indexBytes = spec.kind == ModelKind.embedding
      ? await ref.read(searchIndexActionsProvider).indexBytes()
      : 0;
  if (!context.mounted) return;
  final index = formatBytes(indexBytes);

  final choice = await showModalBottomSheet<_DeleteChoice>(
    context: context,
    backgroundColor: colors.panel,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(MinuteSpace.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              // The confirm names the object and the amount. "Are you sure?"
              // names neither.
              'Delete ${spec.displayName} and free $size?',
              style: MinuteType.heading.copyWith(color: colors.text),
            ),
            const SizedBox(height: MinuteSpace.xs),
            Text(
              consequences.join(' '),
              style: MinuteType.reading.copyWith(color: colors.mute),
            ),
            if (indexBytes > 0) ...[
              const SizedBox(height: MinuteSpace.xs),
              Text(
                // Candid about reuse, because the hope that another model
                // could pick it up is the natural one and it is false.
                'The search index ($index) is kept, so search by meaning '
                'works again the moment this model is back. No other model '
                'can use it — each reads your recordings its own way, so a '
                'different one starts over.',
                style: MinuteType.reading.copyWith(color: colors.mute),
              ),
            ],
            const SizedBox(height: MinuteSpace.lg),
            ActionButton(
              label: 'Delete $size',
              destructive: true,
              onTap: () {
                unawaited(MinuteHaptics.destructiveConfirmed());
                Navigator.of(context).pop(_DeleteChoice.model);
              },
            ),
            if (indexBytes > 0) ...[
              const SizedBox(height: MinuteSpace.sm),
              QuietAction(
                label: 'Also delete the $index search index',
                destructive: true,
                onTap: () {
                  unawaited(MinuteHaptics.destructiveConfirmed());
                  Navigator.of(context).pop(_DeleteChoice.modelAndIndex);
                },
              ),
            ],
            const SizedBox(height: MinuteSpace.sm),
            QuietAction(
              label: 'Keep',
              onTap: () => Navigator.of(context).pop(_DeleteChoice.keep),
            ),
          ],
        ),
      ),
    ),
  );

  if (choice == null || choice == _DeleteChoice.keep || !context.mounted) {
    return;
  }
  Navigator.of(context).pop();
  if (spec.kind == ModelKind.embedding) {
    // Nothing may still be reading the file, or writing vectors from it.
    await ref
        .read(searchIndexActionsProvider)
        .releaseModel(deleteIndex: choice == _DeleteChoice.modelAndIndex);
  }
  await ref.read(settingsControllerProvider.notifier).remove(spec);
}

enum _DeleteChoice { keep, model, modelAndIndex }

/// What Record does once [deleted], the last speech model, is gone. "Again"
/// only when it is the same model: the default can be a different one.
String _nothingElseTranscribes(SettingsState? state, ModelSpec deleted) {
  final next = state?.asrRecordFetches;
  final download = next == null
      ? 'a speech model'
      : next.id == deleted.id
      ? '${next.displayName} again'
      : next.displayName;
  return 'Nothing else can transcribe. Record will download $download before '
      'the next recording.';
}

class _ReadFailed extends StatelessWidget {
  const _ReadFailed({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.all(MinuteSpace.gutter),
      child: Text(
        "Couldn't read the model list. Everything already downloaded still "
        'works.\n\n$error',
        style: MinuteType.reading.copyWith(color: colors.text),
      ),
    );
  }
}
