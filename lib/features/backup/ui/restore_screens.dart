// DESIGN BRIEF: someone who has just agreed to give up what is on this phone,
// watching to see that they get the other thing back.
// LANGUAGE: instrument · live · candid → real bytes while it reads, a plain
// sentence about what is safe right now, and an end that says what is here.

// Framework: Flutter
// Screens: a restore while it runs, and how it ended

/// **Job:** say what is happening to the archive, and whether it can still be
/// stopped.
///
/// These stand outside the app as well as in it. While the files are moved there
/// is no database and no provider to read (`lib/app/minute_root.dart`), so
/// neither screen reads one.
library;

import 'package:flutter/material.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/surfaces.dart';
import '../backup_format.dart';
import 'byte_meter.dart';

/// A page with a title and no way back, because there is nothing behind it.
class _RestorePage extends StatelessWidget {
  const _RestorePage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MinuteTheme.colorsOf(context).void_,
    body: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenHeader(title: title),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                MinuteSpace.gutter,
                MinuteSpace.md,
                MinuteSpace.gutter,
                MinuteSpace.xxxl,
              ),
              children: children,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Reading the backup, and then putting it in place.
class RestoreProgressScreen extends StatelessWidget {
  const RestoreProgressScreen({
    required this.progress,
    this.onCancel,
    super.key,
  });

  /// Null once it is being put in place, which is short and cannot be stopped.
  final ({int done, int total})? progress;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final progress = this.progress;
    return _RestorePage(
      title: 'Restoring',
      children: [
        Text(
          progress == null
              ? 'Putting the backup in place. This takes a moment and cannot be '
                    'stopped.'
              : 'Reading the whole backup and checking it. Until that is done, '
                    'nothing on this phone changes.',
          style: MinuteType.reading.copyWith(color: colors.text),
        ),
        const SizedBox(height: MinuteSpace.lg),
        if (progress == null)
          const Align(
            alignment: Alignment.centerLeft,
            child: WorkMeter(fraction: null, width: 64),
          )
        else
          ByteMeter(
            what: 'Restoring',
            done: progress.done,
            total: progress.total,
            onCancel: onCancel,
          ),
      ],
    );
  }
}

/// How it ended, and the way back into the app.
class RestoreEndScreen extends StatelessWidget {
  const RestoreEndScreen._({
    required this.title,
    required this.body,
    required this.action,
    required this.onContinue,
    this.note,
    this.failed = false,
    super.key,
  });

  factory RestoreEndScreen.done(
    BackupManifest? manifest, {
    required VoidCallback onContinue,
    Key? key,
  }) => RestoreEndScreen._(
    key: key,
    title: 'Restored',
    body: manifest == null
        ? 'This phone now holds what was in the backup.'
        : 'This phone now holds the backup from '
              '${formatDateAndTime(manifest.createdAt)}, with '
              '${formatCount(manifest.recordings, 'recording', 'recordings')}'
              '${manifest.includesAudio || manifest.recordings == 0 ? '' : ' and no audio to play back'}.',
    note:
        'Models are not part of a backup. If one is missing here, Settings says '
        'so and can download it.',
    action: 'Open Minute',
    onContinue: onContinue,
  );

  factory RestoreEndScreen.undone({
    required VoidCallback onContinue,
    Key? key,
  }) => RestoreEndScreen._(
    key: key,
    title: 'Not restored',
    failed: true,
    body:
        'The backup could not be put in place. Everything that was on this '
        'phone is still here.',
    note:
        'Restart the phone, check that it has free space, and restore the '
        'backup again.',
    action: 'Open Minute',
    onContinue: onContinue,
  );

  factory RestoreEndScreen.stuck({
    required VoidCallback onContinue,
    Key? key,
  }) => RestoreEndScreen._(
    key: key,
    title: 'Not finished',
    failed: true,
    body:
        'A restore stopped halfway and this phone will not let Minute finish '
        'it. Nothing was deleted: the backup and what was here before are both '
        'on this phone.',
    note:
        'Minute stays closed until it is finished, so that nothing is lost. '
        'Restart the phone and open Minute again.',
    action: 'Try again',
    onContinue: onContinue,
  );

  final String title;
  final String body;
  final String? note;
  final bool failed;
  final String action;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final note = this.note;
    return _RestorePage(
      title: title,
      children: [
        if (failed) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Tag('FAILED', tone: colors.alert),
          ),
          const SizedBox(height: MinuteSpace.md),
        ],
        Semantics(
          liveRegion: true,
          child: Text(
            body,
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: MinuteSpace.md),
          Text(note, style: MinuteType.secondary.copyWith(color: colors.mute)),
        ],
        const SizedBox(height: MinuteSpace.xl),
        Align(
          alignment: Alignment.centerLeft,
          child: ActionButton(label: action, onTap: onContinue),
        ),
      ],
    );
  }
}
