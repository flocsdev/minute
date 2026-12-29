// DESIGN BRIEF: someone checking where a recording came from, or what the phone
// used to write it down. A rare question, so it is one tap away and not on the
// page.
// LANGUAGE: instrument · live · candid → a list of readings: a grey question, a
// bright answer, mono where the machine measured it.

// Framework: Flutter
// Screen: Minute detail → Details

/// **Job:** say what is known about a recording that nobody needs to read it.
/// **Hero:** the answers. Read only, so nothing here looks like it opens.
library;

import 'package:flutter/widgets.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/models/model_catalog.dart';
import '../../../core/models/spoken_language.dart';
import '../../../shared/formatters.dart';
import '../../cleanup/summary_shape.dart';
import '../../settings/ui/settings_parts.dart';
import '../recording.dart';

/// One line of the sheet. [measured] when the machine took the reading.
typedef RecordingDetail = ({String label, String value, bool measured});

/// Everything there is to say about [recording], in the order it is shown. A
/// line that would only say "no" is left out, except the audio's: whether it is
/// kept is a question people have.
///
/// [onlineModelName] is what the model that wrote [summary] is called, when it
/// was not one of the phone's.
List<RecordingDetail> recordingDetails(
  Recording recording, {
  Note? summary,
  String? onlineModelName,
  int correctedLines = 0,
}) {
  String modelName(String id) => catalogSpecFor(id)?.displayName ?? id;

  final audio = switch (recording) {
    Recording(audioRetained: false) => 'Not kept',
    Recording(audioBytes: final bytes?) => '${formatBytes(bytes)} kept',
    _ => 'Kept',
  };
  final writtenBy = switch (summary) {
    Note(generatedBy: final id?, generatedOn: final place?) =>
      '${onlineModelName ?? id} on $place',
    Note(generatedBy: final id?) => modelName(id),
    _ => null,
  };

  return [
    (
      label: 'Recorded',
      value: formatDateAndTime(recording.startedAt),
      measured: true,
    ),
    (
      label: 'Length',
      value: formatTimecodeShort(recording.duration),
      measured: true,
    ),
    (label: 'Audio', value: audio, measured: true),
    if (recording.importedFrom case final name?)
      (label: 'Imported from', value: name, measured: false),
    (
      label: 'Speech model',
      value: modelName(recording.asrModelId),
      measured: false,
    ),
    (
      label: 'Language',
      value: switch (recording.asrLanguage) {
        null => 'Detected',
        final code => spokenLanguageFor(code)?.name ?? code,
      },
      measured: false,
    ),
    if (recording.wasResampled)
      (
        label: 'Captured at',
        value:
            '${formatSampleRate(recording.effectiveSampleRate)} → '
            '${formatSampleRate(16000)}',
        measured: true,
      ),
    if (correctedLines > 0)
      (label: 'Corrected lines', value: '$correctedLines', measured: true),
    if (writtenBy != null)
      (
        label: 'Summary',
        value: switch (recording.summaryShape) {
          null => 'Written by $writtenBy',
          final shape => '${shape.label}, written by $writtenBy',
        },
        measured: false,
      ),
  ];
}

Future<void> showDetailsSheet(
  BuildContext context, {
  required Recording recording,
  required Note? summary,
  required String? onlineModelName,
  required int correctedLines,
}) => showSettingsSheet<void>(
  context,
  title: 'Details',
  builder: (context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
    children: [
      for (final detail in recordingDetails(
        recording,
        summary: summary,
        onlineModelName: onlineModelName,
        correctedLines: correctedLines,
      ))
        _DetailRow(detail),
    ],
  ),
);

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.detail);

  final RecordingDetail detail;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final label = Text(
      detail.label,
      style: MinuteType.body.copyWith(color: colors.mute),
    );
    final value = (detail.measured ? MinuteType.reading_ : MinuteType.body)
        .copyWith(color: colors.text);

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MinuteSpace.gutter,
          vertical: MinuteSpace.sm,
        ),
        child: stackedRows(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label,
                  Text(detail.value, style: value),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  label,
                  const SizedBox(width: MinuteSpace.lg),
                  Expanded(
                    child: Text(
                      detail.value,
                      textAlign: TextAlign.end,
                      style: value,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
