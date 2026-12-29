// DESIGN BRIEF: someone who has just read a transcript that wandered into a
// language nobody in the room spoke, and wants it done again properly — and
// to know, before they tap, what they keep and what they lose.
// LANGUAGE: instrument · live · candid → states what made the transcript
// that is there now, what will make the next one, and exactly what changes;
// one bright button with the verb on it.

// Framework: Flutter
// Screen: Minute detail → Transcribe again

/// **Job:** choose a language for one recording and start it again, knowing
/// the cost.
/// **Hero:** the Language row — it is the reason this sheet exists.
///
/// No second "are you sure" dialog. Nothing is lost unless the new
/// transcript finishes (`docs/eng/14-retranscribe-plan.md` §2), and the sheet
/// already says what gets replaced, beside a button that names the action.
/// A confirmation on top would be the kind users learn to dismiss unread.
///
/// The model is a reading, not a control: it is whatever Settings has
/// selected, and changing models is a decision about every future recording
/// that belongs there, not inside a one-off.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/models/model_catalog.dart';
import '../../../core/models/spoken_language.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../settings/ui/settings_parts.dart';
import '../../settings/ui/spoken_language_row.dart';
import '../recording.dart';

/// `Transcribed with Whisper small in German.`: what produced the transcript
/// that is there now.
String _transcribedWith(Recording recording) {
  final model =
      catalogSpecFor(recording.asrModelId)?.displayName ?? recording.asrModelId;
  final code = recording.asrLanguage;
  return code == null
      ? 'Transcribed with $model, which detected the language.'
      : 'Transcribed with $model in ${spokenLanguageFor(code)?.name ?? code}.';
}

/// Opens the sheet. The result is the language to transcribe in, or null if
/// the user backed out.
Future<LanguageChoice?> showRetranscribeSheet(
  BuildContext context, {
  required Recording recording,
  int correctedLines = 0,
}) => showSettingsSheet<LanguageChoice>(
  context,
  title: 'Transcribe again',
  blurb: _transcribedWith(recording),
  builder: (context) => _RetranscribeBody(
    recording: recording,
    correctedLines: correctedLines,
  ),
);

class _RetranscribeBody extends ConsumerStatefulWidget {
  const _RetranscribeBody({
    required this.recording,
    required this.correctedLines,
  });

  final Recording recording;

  /// Lines a person corrected by hand, which the new transcript will not have.
  final int correctedLines;

  @override
  ConsumerState<_RetranscribeBody> createState() => _RetranscribeBodyState();
}

class _RetranscribeBodyState extends ConsumerState<_RetranscribeBody> {
  /// Null until the user picks; read through [_language] so the default can
  /// arrive with the preferences.
  LanguageChoice? _picked;

  /// The recording's own language first — it is what this transcript was
  /// told, and most re-runs are a different *model* with the same language.
  /// Then the Settings value.
  String? get _language => _picked != null
      ? _picked?.code
      : widget.recording.asrLanguage ??
            ref.watch(
              preferencesProvider.select((p) => p.value?.spokenLanguage),
            );

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final spec = ref.watch(asrModelSpecProvider).value;
    final paths = ref.watch(asrModelPathsProvider);
    final language = _language;
    final pin = spec == null ? null : languagePinFor(spec, language);

    // NO MODEL: the selected recogniser is not on the phone. Said, and the
    // button is not offered as something that will fail.
    final missing = paths.hasValue && paths.value == null;
    final corrected = widget.correctedLines;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
      children: [
        _Reading(
          label: 'Model',
          value: spec?.displayName ?? '…',
          note: missing
              ? 'Not on this phone. Download it in Settings.'
              : 'The one selected in Settings',
        ),
        ModeRow(
          label: 'Language',
          answer: switch (pin) {
            LanguageSingle(:final code) =>
              spokenLanguageFor(code)?.name ?? code,
            _ =>
              language == null
                  ? 'Automatic'
                  : spokenLanguageFor(language)?.name ?? language,
          },
          note: spec == null || pin == null
              ? null
              : SpokenLanguageRow.noteFor(spec, pin),
          onTap: () async {
            final chosen = await showSpokenLanguagePicker(
              context,
              current: language,
              spec: spec,
              title: 'Language for this recording',
            );
            if (chosen != null && mounted) setState(() => _picked = chosen);
          },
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
                'The current transcript stays until the new one is finished.',
                style: MinuteType.reading.copyWith(color: colors.text),
              ),
              // Their own work, so it is a sentence and not an item in a list.
              if (corrected > 0) ...[
                const SizedBox(height: MinuteSpace.xs),
                Text(
                  '${formatCount(corrected, 'corrected line', 'corrected lines')} '
                  'will be replaced.',
                  style: MinuteType.reading.copyWith(color: colors.text),
                ),
              ],
              const SizedBox(height: MinuteSpace.sm),
              const _Consequence(
                label: 'REPLACED',
                text: "the model's cleanup, and the summary is written again",
              ),
              const SizedBox(height: MinuteSpace.xs),
              const _Consequence(
                label: 'KEPT',
                text: 'speaker names, matched by time',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
          child: ActionButton(
            label: 'Transcribe again',
            onTap: missing || spec == null
                ? null
                : () => Navigator.of(context).pop(LanguageChoice(language)),
          ),
        ),
      ],
    );
  }
}

/// A row that reports rather than offers: no chevron, no target.
class _Reading extends StatelessWidget {
  const _Reading({required this.label, required this.value, this.note});

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final note = this.note;
    return Semantics(
      label: ['$label, $value', ?note].join('. '),
      excludeSemantics: true,
      child: Padding(
        padding: settingsRowPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  label,
                  style: MinuteType.body.copyWith(color: colors.mute),
                ),
                const SizedBox(width: MinuteSpace.md),
                Expanded(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: MinuteType.body.copyWith(color: colors.text),
                  ),
                ),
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

/// `REPLACED  the model's cleanup, …` — a mono tag in the margin, the
/// consequence in words. No hue: nothing here has happened yet.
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
