// DESIGN BRIEF: someone who wants to hear a recording back — to check what
// was said, or whether the microphone heard it at all.
// LANGUAGE: instrument · live · candid → the row states what happens to the
// audio, and the sheet states the cost of keeping it as a number.

// Framework: Flutter
// Screen: Settings → Keep audio

/// **Job:** decide whether a recording's audio outlives its transcript.
///
/// The preference existed from the start (`recording.retain_audio`) and no
/// screen ever set it, so audio was deleted at the end of every live recording
/// and the player had nothing to play. Off stays the default for a phone that
/// was never asked; the first run puts the question, and this row is where the
/// answer is changed.
///
/// Deferred capture keeps its audio regardless until the transcript is written
/// (`CaptureSession`); this row decides what happens after that.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../capture/audio/wav.dart';
import 'settings_parts.dart';

class KeepAudioRow extends ConsumerWidget {
  const KeepAudioRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keep = ref.watch(
      preferencesProvider.select((p) => p.value?.retainAudio ?? false),
    );

    return ModeRow(
      label: 'Audio',
      answer: keep ? 'Kept' : 'Removed after transcription',
      note: keep ? 'About $_perHour for each hour recorded' : null,
      onTap: () => unawaited(_choose(context, ref, keep: keep)),
    );
  }

  static final String _perHour = formatBytes(keptAudioBytesPerHour);

  static Future<void> _choose(
    BuildContext context,
    WidgetRef ref, {
    required bool keep,
  }) async {
    final chosen = await showSettingsSheet<bool>(
      context,
      title: 'Audio',
      blurb:
          'Applies to recordings from now on. Audio already removed '
          'cannot come back.',
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
        children: [
          SheetOption<bool>(
            title: 'Kept',
            detail:
                'Play any recording back and export it. It takes about $_perHour '
                'an hour, and you can remove it from Storage at any time.',
            selected: keep,
            value: true,
          ),
          SheetOption<bool>(
            title: 'Removed after transcription',
            detail: 'Only the transcript stays, with nothing to play back',
            selected: !keep,
            value: false,
          ),
        ],
      ),
    );

    if (chosen == null) return;
    await ref
        .read(preferencesStoreProvider)
        .put(PreferenceKey.retainAudio, storedFlag(value: chosen));
  }
}
