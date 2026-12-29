// DESIGN BRIEF: someone who just sent a recording to Minute from another app,
// or picked one, and wants to know it is being read — and where it will be
// filed, because an interview from three weeks ago lands three weeks down.
// LANGUAGE: instrument · live · candid → a panel per file stating its phase in
// a word, its progress as a determinate reading, and nothing that moves unless
// the machine is working on it.
// Framework: Flutter
// Screen: Archive — the import tray, between the header and the list

/// Files on their way into the archive.
///
/// **Job:** say where each import is, and get the user to it when it is done.
/// **Hero:** the phase word and the meter. The file name is how the user
/// recognises which one; everything else recedes.
///
/// The state matrix is the phase list in `import_queue.dart`, and every phase
/// is drawn — none falls through to a default:
///
/// - waiting / paused → `WAITING` / `PAUSED`, and why, in a sentence;
/// - preparing → `DOWNLOADING MODEL` with real bytes, or `STARTING`;
/// - reading → `READING`, `0:25:31 of 1:02:10`, a determinate meter;
/// - transcribing → `TRANSCRIBING`, `chunk 12 of 125`;
/// - filed → `FILED`, the date it went under, *Open*;
/// - duplicate → `ALREADY IMPORTED`, *Open* the original — a file handed over
///   twice is answered with where it already is, never imported again;
/// - failed → `IMPORT FAILED` in `alert`, the reason, and what survived.
///
/// EMPTY STATE: nothing at all. A tray with no files in it is not information.
/// EDGE: twenty files at once. Three panels, then *and 17 more queued* — the
/// tray must never push the archive itself off the screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../library/ui/minute_detail_screen.dart';
import '../import_providers.dart';
import '../import_queue.dart';

class ImportTray extends ConsumerWidget {
  const ImportTray({super.key});

  static const _visible = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(importControllerProvider);
    final colors = MinuteTheme.colorsOf(context);

    // Work first, then what is finished: the file being read is the one the
    // user is waiting on, and a filed one has already said everything it will.
    final ordered = [
      ...jobs.where((j) => !j.isFinished),
      ...jobs.where((j) => j.isFinished),
    ];
    final shown = ordered.take(_visible).toList();
    final hidden = ordered.length - shown.length;
    final active = jobs.where((j) => !j.isFinished).toList();

    return Unfolding(
      child: shown.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                MinuteSpace.gutter,
                0,
                MinuteSpace.gutter,
                MinuteSpace.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, job) in shown.indexed) ...[
                    if (i > 0) const SizedBox(height: MinuteSpace.sm),
                    _ImportPanel(
                      key: ValueKey(job.id),
                      job: job,
                      queuedAhead: active.indexOf(job),
                    ),
                  ],
                  if (hidden > 0) ...[
                    const SizedBox(height: MinuteSpace.sm),
                    Text(
                      'and $hidden more queued',
                      style: MinuteType.secondary.copyWith(color: colors.mute),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// One file.
class _ImportPanel extends ConsumerWidget {
  const _ImportPanel({required this.job, required this.queuedAhead, super.key});

  final ImportJob job;

  /// Files ahead of this one that are still being worked on. -1 when this one
  /// is finished.
  final int queuedAhead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final reading = _Reading.of(job, queuedAhead: queuedAhead);
    final failed = job.phase is ImportFailed;
    final controller = ref.read(importControllerProvider.notifier);

    return Panel(
      // The left bar is the failure's second channel after the word — never
      // colour alone (`00-system.md` §4).
      accent: failed ? colors.alert : null,
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.lg,
        MinuteSpace.md,
        MinuteSpace.lg,
        MinuteSpace.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // A live region on the phase word only: a screen reader hears
              // READING → TRANSCRIBING → FILED, not every tick of the meter.
              Semantics(
                liveRegion: true,
                label: 'Import ${reading.word.toLowerCase()}',
                excludeSemantics: true,
                child: Tag(reading.word, tone: failed ? colors.alert : null),
              ),
              const Spacer(),
              if (reading.fraction case final fraction?)
                Text(
                  '${(fraction * 100).floor()}%',
                  style: MinuteType.reading_.copyWith(color: colors.mute),
                ),
            ],
          ),
          const SizedBox(height: MinuteSpace.sm),
          Text(
            job.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: MinuteType.title.copyWith(color: colors.text),
          ),
          if (!job.isFinished) ...[
            const SizedBox(height: MinuteSpace.sm),
            WorkMeter(fraction: reading.fraction),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: MinuteSpace.sm),
                  child: Text(
                    reading.detail,
                    style:
                        (reading.isMachineReading
                                ? MinuteType.reading_
                                : MinuteType.secondary)
                            .copyWith(
                              color: failed ? colors.text : colors.mute,
                            ),
                  ),
                ),
              ),
              // A duplicate of a file still queued has no recording yet (-1).
              if (job.recordingId case final id? when id > 0)
                if (job.phase is ImportTranscribing ||
                    job.phase is ImportFiled ||
                    job.phase is ImportDuplicate ||
                    failed)
                  _Action(label: 'Open', onTap: () => _open(context, ref, id)),
              if (job.isCancellable)
                _Action(
                  label: 'Cancel',
                  semanticLabel: 'Cancel importing ${job.name}',
                  onTap: () => controller.cancel(job.id),
                ),
              if (job.isFinished)
                _Action(
                  label: 'Dismiss',
                  semanticLabel: 'Dismiss ${job.name}',
                  onTap: () => controller.dismiss(job.id),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref, int id) async {
    final recording = await ref.read(recordingRepositoryProvider).byId(id);
    if (recording == null || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MinuteDetailScreen(recording: recording),
      ),
    );
  }
}

/// A trailing text action. `QuietAction`'s grammar — text only, 48 dp of
/// target, no ripple — with the padding on the left, because it sits at the
/// panel's right edge rather than at the start of a line.
class _Action extends StatelessWidget {
  const _Action({required this.label, required this.onTap, this.semanticLabel});

  final String label;
  final String? semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel ?? label,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: MinuteMetrics.touchTarget,
          minWidth: MinuteMetrics.touchTarget,
        ),
        padding: const EdgeInsets.only(left: MinuteSpace.lg),
        alignment: Alignment.centerRight,
        child: Text(label, style: MinuteType.body.copyWith(color: colors.text)),
      ),
    );
  }
}

/// What a phase reads as: a word, a sentence or a reading, and a fraction.
class _Reading {
  const _Reading(
    this.word,
    this.detail, {
    this.fraction,
    this.isMachineReading = false,
  });

  factory _Reading.of(ImportJob job, {required int queuedAhead}) =>
      switch (job.phase) {
        ImportWaiting(reason: ImportWaitReason.recording) => const _Reading(
          'WAITING',
          'Waits for the recording to finish',
        ),
        ImportWaiting(reason: ImportWaitReason.pausedForRecording) =>
          const _Reading('PAUSED', 'Picks up again when the recording stops'),
        ImportWaiting() => _Reading(
          'WAITING',
          queuedAhead <= 0
              ? 'Next'
              : 'Queued behind ${formatCount(queuedAhead, 'file', 'files')}',
        ),
        ImportPreparing(:final receivedBytes, :final totalBytes)
            when totalBytes > 0 =>
          _Reading(
            'DOWNLOADING MODEL',
            '${formatBytes(receivedBytes)} of ${formatBytes(totalBytes)}',
            fraction: receivedBytes / totalBytes,
            isMachineReading: true,
          ),
        ImportPreparing() => const _Reading(
          'STARTING',
          'Checking the speech model',
        ),
        ImportReading(:final read, :final total, :final fraction) => _Reading(
          'READING',
          total == Duration.zero
              ? '${formatClock(read)} read'
              : '${formatClock(read)} of ${formatClock(total)}',
          fraction: fraction,
          isMachineReading: true,
        ),
        ImportTranscribing(:final done, :final total, :final fraction) =>
          _Reading(
            'TRANSCRIBING',
            total == 0 ? 'Loading the recogniser' : 'chunk $done of $total',
            fraction: fraction,
            isMachineReading: total > 0,
          ),
        ImportFiled(:final recordedAt) => _Reading(
          'FILED',
          _filedUnder(recordedAt),
        ),
        ImportDuplicate() => const _Reading(
          'ALREADY IMPORTED',
          'This file is already in Recordings',
        ),
        ImportFailed(:final message) => _Reading('IMPORT FAILED', message),
      };

  final String word;
  final String detail;
  final double? fraction;

  /// Mono for numbers the machine measured, sans for sentences.
  final bool isMachineReading;

  static String _filedUnder(DateTime when) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(when.year, when.month, when.day);
    if (day == today) return 'Filed under today';
    final year = when.year == now.year ? '' : ' ${when.year}';
    return 'Filed under ${formatFullDate(when)}$year';
  }
}
