/// What the Details sheet says about a recording, line by line.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/ui/details_sheet.dart';

Recording _recording({
  bool audioRetained = true,
  int? audioBytes,
  String? importedFrom,
  String? asrModelId,
  String? asrLanguage,
  int sampleRate = 16000,
  SummaryShape? shape,
}) => Recording(
  id: 1,
  uuid: 'r1',
  title: 'Platform sync',
  startedAt: DateTime(2026, 7, 21, 14, 5),
  endedAt: DateTime(2026, 7, 21, 15, 12),
  duration: const Duration(hours: 1, minutes: 2, seconds: 5),
  kind: RecordingKind.meeting,
  audioPath: null,
  audioRetained: audioRetained,
  audioBytes: audioBytes,
  importedFrom: importedFrom,
  asrModelId: asrModelId ?? parakeetTdt06bUltraInt8.id,
  asrLanguage: asrLanguage,
  effectiveSampleRate: sampleRate,
  state: RecordingLifecycle.ready,
  errorMessage: null,
  summaryShape: shape,
);

Note _summary({String? generatedBy, String? generatedOn}) => Note(
  id: 1,
  uuid: 'n1',
  recordingId: 1,
  title: 'Summary',
  body: 'The audit closes.',
  kind: NoteKind.summary,
  generatedBy: generatedBy,
  generatedOn: generatedOn,
  generatedAt: null,
  updatedAt: DateTime(2026, 7, 21, 15, 13),
);

void main() {
  Map<String, String> said(
    Recording recording, {
    Note? summary,
    String? onlineModelName,
    int correctedLines = 0,
  }) => {
    for (final line in recordingDetails(
      recording,
      summary: summary,
      onlineModelName: onlineModelName,
      correctedLines: correctedLines,
    ))
      line.label: line.value,
  };

  test('the plain case leaves out what has nothing to say', () {
    expect(said(_recording(audioBytes: 115 * 1024 * 1024)), {
      'Recorded': 'Tuesday 21 July 2026, 14:05',
      'Length': '1:02:05',
      'Audio': '115 MB kept',
      'Speech model': parakeetTdt06bUltraInt8.displayName,
      'Language': 'Detected',
    });
  });

  test('an import, a forced language and another rate are said', () {
    final details = said(
      _recording(
        importedFrom: 'interview.m4a',
        asrLanguage: 'de',
        sampleRate: 48000,
      ),
    );
    expect(details['Imported from'], 'interview.m4a');
    expect(details['Language'], 'German');
    expect(details['Captured at'], '48 kHz → 16 kHz');
    expect(details['Audio'], 'Kept', reason: 'its size was never counted');
  });

  test('audio that is gone is said, and never with a size', () {
    final gone = _recording(audioRetained: false, audioBytes: 9000);
    expect(said(gone)['Audio'], 'Not kept');
  });

  test('the summary names its kind and the model that wrote it', () {
    final meeting = _recording(shape: SummaryShape.meeting);
    // A model that has left the catalog is still named, by its id.
    expect(
      said(meeting, summary: _summary(generatedBy: 'gone-model'))['Summary'],
      'Meeting, written by gone-model',
    );
    expect(
      said(_recording(), summary: _summary(generatedBy: 'gone'))['Summary'],
      'Written by gone',
    );
    // One written elsewhere says where.
    expect(
      said(
        meeting,
        summary: _summary(
          generatedBy: 'claude-sonnet-5',
          generatedOn: 'Anthropic',
        ),
      )['Summary'],
      'Meeting, written by claude-sonnet-5 on Anthropic',
    );
    // By the name its provider gave it, when that is known.
    expect(
      said(
        meeting,
        summary: _summary(
          generatedBy: 'claude-sonnet-5',
          generatedOn: 'Anthropic',
        ),
        onlineModelName: 'Claude Sonnet 5',
      )['Summary'],
      'Meeting, written by Claude Sonnet 5 on Anthropic',
    );
    expect(
      said(
        _recording(),
        summary: _summary(
          generatedBy: 'qwen3-30b',
          generatedOn: '192.168.1.20:1234',
        ),
      )['Summary'],
      'Written by qwen3-30b on 192.168.1.20:1234',
    );
    // One written by hand was not written by a model.
    expect(said(meeting, summary: _summary()), isNot(contains('Summary')));
  });

  test('corrected lines are counted, when there are any', () {
    final recording = _recording();
    expect(said(recording), isNot(contains('Corrected lines')));
    expect(said(recording, correctedLines: 3)['Corrected lines'], '3');
  });

  test('a speech model that has left the catalog is named by its id', () {
    expect(said(_recording(asrModelId: 'old-asr'))['Speech model'], 'old-asr');
  });
}
