// DESIGN BRIEF: someone who has read about a stolen phone and thought of this
// app, or who is holding the new one.
// LANGUAGE: instrument · live · candid → what is in the file, what is not, and
// the one thing that cannot be undone, each said once and in plain words.

// Framework: Flutter
// Screen: Settings → Backup

/// **Job:** get the archive off this phone in one file, and back onto one.
/// **Hero:** when the last backup was made, and the button that makes another.
///
/// Making comes first and restoring last, because they are not equals: one is
/// done every month and costs nothing, the other once and costs whatever is on
/// the phone.
///
/// STATES: never made — says so. Made — the date, and what the file is called
/// where it was put. Making — bytes and a way to stop, in the button's place.
/// Blocked by a recording — the button stays and says why it is off. Not saved,
/// failed, no room — a word and a sentence under the button. Restoring takes the
/// whole screen (`restore_screens.dart`). While the size is being measured the
/// line that states it is empty and keeps its height.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../settings/ui/settings_parts.dart';
import '../backup_controller.dart';
import '../backup_outlet.dart';
import '../backup_service.dart';
import 'backup_sheets.dart';
import 'byte_meter.dart';
import 'restore_flow.dart';

/// `Backup   Made 12 Dec ›`, in Settings.
class BackupRow extends ConsumerWidget {
  const BackupRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(
      preferencesProvider.select((p) => p.value?.lastBackupAt),
    );
    return SettingsNavRow(
      label: 'Backup',
      answer: last == null ? 'Never made' : 'Made ${formatShortDay(last)}',
      builder: (_) => const BackupScreen(),
    );
  }
}

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  /// Included unless they say otherwise. Leaving something out of a backup is a
  /// decision, and it cannot be made after the phone is gone.
  bool _withAudio = true;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(backupControllerProvider);
    final colors = MinuteTheme.colorsOf(context);
    final size = ref.watch(archiveSizeProvider).value;
    final reading = MinuteType.reading.copyWith(color: colors.text);
    final aside = MinuteType.secondary.copyWith(color: colors.mute);
    return RestoreCover(
      child: SettingsSubScreen(
        title: 'Backup',
        children: [
          _Passage(
            children: [
              Text(
                'A backup is one encrypted file with everything Minute holds. '
                'Keep it somewhere other than this phone.',
                style: reading,
              ),
            ],
          ),
          SettingsGroup(
            children: [
              const _LastBackup(),
              if ((size?.audioBytes ?? 0) > 0)
                ModeRow(
                  label: 'Audio',
                  answer: _withAudio ? 'Included' : 'Left out',
                  note: _withAudio
                      ? null
                      : 'Restored recordings will not play back',
                  onTap: () => unawaited(_chooseAudio(size?.audioBytes ?? 0)),
                ),
            ],
          ),
          _Making(
            state: state,
            size: size,
            withAudio: _withAudio,
            onMake: _make,
          ),
          const SectionHeader(label: 'WHAT IS IN IT'),
          _Passage(
            children: [
              Text(
                'Recordings, transcripts, summaries, people and topics, voices, '
                'Ask threads and settings.',
                style: reading,
              ),
              const SizedBox(height: MinuteSpace.sm),
              Text(
                'Not models, which can be downloaded again, and not API keys, '
                "which stay in this phone's secure storage.",
                style: aside,
              ),
            ],
          ),
          const SectionHeader(label: 'THE PASSPHRASE'),
          _Passage(
            children: [
              Text(
                'Without the passphrase nobody can open the file, Minute '
                'included. It is not stored anywhere and cannot be reset.',
                style: reading,
              ),
            ],
          ),
          const SectionHeader(label: 'RESTORE'),
          _Restoring(state: state),
        ],
      ),
    );
  }

  Future<void> _chooseAudio(int bytes) async {
    final chosen = await showSettingsSheet<bool>(
      context,
      title: 'Audio',
      blurb: 'Applies to the next backup you make.',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<bool>(
            title: 'Included',
            detail: 'Adds ${formatBytes(bytes)} to the file',
            selected: _withAudio,
            value: true,
          ),
          SheetOption<bool>(
            title: 'Left out',
            detail:
                'A smaller file. Transcripts and summaries come back, and '
                'nothing plays.',
            selected: !_withAudio,
            value: false,
          ),
        ],
      ),
    );
    if (chosen != null && mounted) setState(() => _withAudio = chosen);
  }

  Future<void> _make() async {
    final passphrase = await askForNewPassphrase(context);
    if (passphrase == null || !mounted) return;
    await ref
        .read(backupControllerProvider.notifier)
        .make(passphrase: passphrase, includeAudio: _withAudio);
  }
}

class _Passage extends StatelessWidget {
  const _Passage({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: MinuteSpace.gutter,
      vertical: MinuteSpace.md,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// The one reading on this screen, in the shape of the row under it.
class _LastBackup extends ConsumerWidget {
  const _LastBackup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final last = ref.watch(
      preferencesProvider.select((p) => p.value?.lastBackupAt),
    );
    final label = Text(
      'Last backup',
      style: MinuteType.body.copyWith(color: colors.mute),
    );
    final answer = Text(
      last == null
          ? 'Never made'
          : '${formatShortDay(last)}, ${formatTimeOfDay(last)}',
      textAlign: stackedRows(context) ? null : TextAlign.end,
      style: MinuteType.body.copyWith(color: colors.text),
    );
    return MergeSemantics(
      child: Padding(
        padding: settingsRowPadding,
        child: stackedRows(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label,
                  const SizedBox(height: MinuteSpace.xxs),
                  answer,
                ],
              )
            : Row(
                children: [
                  label,
                  const SizedBox(width: MinuteSpace.md),
                  Expanded(child: answer),
                ],
              ),
      ),
    );
  }
}

/// The button, or what it started, and how the last one ended.
class _Making extends ConsumerWidget {
  const _Making({
    required this.state,
    required this.size,
    required this.withAudio,
    required this.onMake,
  });

  final BackupState state;
  final ArchiveSize? size;
  final bool withAudio;
  final Future<void> Function() onMake;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final body = MinuteType.body.copyWith(color: colors.text);
    final size = this.size;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.lg,
        MinuteSpace.gutter,
        MinuteSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: switch (state) {
          BackupMaking(step: BackupStep.choosing) => [
            Text('Waiting for a place to keep it', style: body),
          ],
          // The share sheet, which counts nothing and stands over this.
          BackupMaking(step: BackupStep.handingOver, done: 0) => [
            Text('Encrypted. Putting it where you want it.', style: body),
          ],
          BackupMaking(:final step, :final done, :final total)
              when step != BackupStep.copying =>
            [
              Text(_doing(step), style: body),
              const SizedBox(height: MinuteSpace.md),
              ByteMeter(
                what: _doing(step),
                done: done,
                total: total,
                onCancel: ref.read(backupControllerProvider.notifier).cancel,
              ),
            ],
          BackupMaking() => [
            Text('Copying the archive', style: body),
            const SizedBox(height: MinuteSpace.md),
            const WorkMeter(fraction: null, width: 64),
            QuietAction(
              label: 'Cancel',
              onTap: ref.read(backupControllerProvider.notifier).cancel,
            ),
          ],
          _ => [
            ActionButton(
              label: 'Make a backup',
              onTap:
                  state is BackupIdle &&
                      ref.watch(backupBlockerProvider) == null
                  ? () => unawaited(onMake())
                  : null,
            ),
            const SizedBox(height: MinuteSpace.sm),
            if (ref.watch(backupBlockerProvider) case final reason?)
              Text(
                reason,
                style: MinuteType.secondary.copyWith(color: colors.mute),
              )
            else
              Readings([
                if (size == null)
                  ''
                else ...[
                  formatCount(size.recordings, 'recording', 'recordings'),
                  formatBytes(size.bytes(withAudio: withAudio)),
                ],
              ], style: MinuteType.reading_.copyWith(color: colors.mute)),
            ...switch (state) {
              BackupIdle(notice: BackupMade(:final saved)) => [
                _Notice(text: _whereItIs(saved)),
              ],
              BackupIdle(notice: BackupNotSaved()) => const [
                _Notice(
                  tag: 'NOT SAVED',
                  text:
                      'No place was chosen for the backup, so it was deleted. '
                      'Make it again and pick where to keep it.',
                ),
              ],
              BackupIdle(notice: BackupFailed(:final message)) => [
                _Notice(tag: 'FAILED', failed: true, text: message),
              ],
              _ => const <Widget>[],
            },
          ],
        },
      ),
    );
  }
}

String _doing(BackupStep step) => step == BackupStep.handingOver
    ? 'Saving it where you chose'
    : 'Making a backup';

String _whereItIs(SavedBackup saved) => switch (saved) {
  SavedBackup(name: null) =>
    'Backup made. Check that the file has arrived where you sent it.',
  SavedBackup(:final name, onThisPhone: true) =>
    'Backup saved as “$name”. It is on this phone, so copy it somewhere else '
        'too, or it is lost with the phone.',
  SavedBackup(:final name) =>
    'Backup saved as “$name”, where you chose to keep it.',
};

class _Restoring extends ConsumerWidget {
  const _Restoring({required this.state});

  final BackupState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final aside = MinuteType.secondary.copyWith(color: colors.mute);
    final blocker = ref.watch(restoreBlockerProvider);
    return _Passage(
      children: [
        Text(
          'Restoring replaces everything Minute holds on this phone. Nothing is '
          'merged.',
          style: MinuteType.reading.copyWith(color: colors.text),
        ),
        const SizedBox(height: MinuteSpace.xs),
        QuietAction(
          label: 'Restore from a backup',
          onTap: state is BackupIdle && blocker == null
              ? () => unawaited(restoreFromBackup(context))
              : null,
        ),
        ...switch (state) {
          RestorePicking() => [
            Text('Copying the file you choose.', style: aside),
          ],
          BackupMaking() => [
            Text('A backup is being made first.', style: aside),
          ],
          _ when blocker != null => [Text(blocker, style: aside)],
          BackupIdle(notice: RestoreFailed(:final message)) => [
            _Notice(tag: 'FAILED', failed: true, text: message),
          ],
          _ => const <Widget>[],
        },
      ],
    );
  }
}

/// How it ended: a word when it did not work, and a sentence either way.
class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.tag, this.failed = false});

  final String? tag;
  final String text;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final tag = this.tag;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.only(top: MinuteSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (tag != null) ...[
              Tag(tag, tone: failed ? colors.alert : null),
              const SizedBox(height: MinuteSpace.sm),
            ],
            Text(text, style: MinuteType.body.copyWith(color: colors.text)),
          ],
        ),
      ),
    );
  }
}
