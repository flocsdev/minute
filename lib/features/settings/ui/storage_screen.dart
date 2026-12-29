// DESIGN BRIEF: someone whose phone just said it was full, deciding what of
// this app's gigabyte they can afford to lose.
// LANGUAGE: instrument · live · candid → real byte counts, and a destructive
// action that names exactly what survives it.

// Framework: Flutter
// Screen: Settings → Storage

/// **Job:** understand what this app is holding, and get some of it back.
/// **Hero:** the total, then the split between models and audio.
///
/// The split matters more than the total: models are replaceable downloads and
/// audio is the only irreplaceable thing here. A user deciding what to delete
/// needs to know which of the two they are looking at before they can decide
/// anything, so the breakdown sits directly under the figure rather than behind
/// a tap.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/result.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../settings_controller.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import 'settings_parts.dart';

class StorageScreen extends ConsumerWidget {
  const StorageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(settingsControllerProvider);
    return SettingsSubScreen(
      title: 'Storage',
      children: [
        if (async case AsyncData(:final value)) ...[
          _Breakdown(state: value),
          const SectionHeader(label: 'EXPORT'),
          const _Export(),
        ],
      ],
    );
  }
}

class _Breakdown extends ConsumerWidget {
  const _Breakdown({required this.state});

  final SettingsState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final total = state.modelBytes + state.audioBytes;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Used by Minute',
                  style: MinuteType.body.copyWith(color: colors.text),
                ),
              ),
              Text(
                formatBytes(total),
                style: MinuteType.reading_.copyWith(color: colors.text),
              ),
            ],
          ),
          const SizedBox(height: MinuteSpace.xs),
          _Line(
            label: 'Models',
            bytes: state.modelBytes,
            note: 'downloadable again',
          ),
          _Line(
            label: 'Audio',
            bytes: state.audioBytes,
            note: 'cannot be recovered',
          ),
          const SizedBox(height: MinuteSpace.md),
          // The one primary action on this screen, and it destroys the only
          // irreplaceable thing the app holds — so it takes `alert` rather than
          // `bright`. This is the single case where the primary action is a
          // hue, because destruction is a machine state worth shouting.
          ActionButton(
            label: 'Delete audio, keep transcripts',
            destructive: true,
            onTap: state.audioBytes == 0
                ? null
                : () => _confirmFreeUp(context, ref, state.audioBytes),
          ),
          if (state.audioBytes == 0)
            Text(
              'No audio is being kept.',
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmFreeUp(
    BuildContext context,
    WidgetRef ref,
    int audioBytes,
  ) async {
    final colors = MinuteTheme.colorsOf(context);
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: colors.panel,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(MinuteSpace.gutter),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                // The confirm names the object and the amount. "Are you sure?"
                // names neither.
                'Delete ${formatBytes(audioBytes)} of audio?',
                style: MinuteType.heading.copyWith(color: colors.text),
              ),
              const SizedBox(height: MinuteSpace.xs),
              Text(
                'Every transcript and summary is kept. Timecodes stay, but '
                'they stop playing back.',
                style: MinuteType.reading.copyWith(color: colors.mute),
              ),
              const SizedBox(height: MinuteSpace.lg),
              // The action keeps the same name it had on the screen behind
              // this sheet. Three names for one action is three actions.
              ActionButton(
                label: 'Delete audio, keep transcripts',
                destructive: true,
                onTap: () {
                  MinuteHaptics.destructiveConfirmed();
                  Navigator.of(context).pop(true);
                },
              ),
              const SizedBox(height: MinuteSpace.sm),
              QuietAction(
                label: 'Keep everything',
                onTap: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed ?? false) {
      await ref.read(settingsControllerProvider.notifier).freeUpSpace();
    }
  }
}

/// One component of the total, with what losing it would actually cost.
class _Line extends StatelessWidget {
  const _Line({required this.label, required this.bytes, required this.note});

  final String label;
  final int bytes;
  final String note;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: MinuteSpace.xxs),
      child: Row(
        children: [
          Expanded(
            child: Readings(
              [label, note],
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ),
          const SizedBox(width: MinuteSpace.sm),
          Text(
            formatBytes(bytes),
            style: MinuteType.secondary.copyWith(
              color: colors.mute,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one door out of the device, described as a door.
class _Export extends ConsumerWidget {
  const _Export();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            // Says plainly what leaves the device and on whose instruction.
            // Everything else in this app stays put; this is the one door out,
            // and the copy should read like a door rather than a feature.
            'Export writes every minute and index entry as Markdown and hands '
            'them to you. Nothing is uploaded.',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
          const SizedBox(height: MinuteSpace.xs),
          QuietAction(
            label: 'Export everything',
            onTap: () => _exportArchive(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _exportArchive(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref.read(exportServiceProvider).exportArchive();
    if (!context.mounted) return;

    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (result) {
          Ok(:final value) => 'Exported ${formatCount(value, "file", "files")}.',
          Err(:final failure) => failure.message,
        }),
      ),
    );
  }
}
