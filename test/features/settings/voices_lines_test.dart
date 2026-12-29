/// What the Voices row says in each state of *Learn voices again* — as plain
/// data, so every state is checked without pumping a widget.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/settings/ui/voices_row.dart';
import 'package:minute/features/speakers/voice_learning_controller.dart';
import 'package:minute/features/speakers/voice_learning_service.dart';

const coverage = VoiceCoverage(total: 6, named: 4, unknown: 3, unknownNamed: 2);

void main() {
  test('running says how far it has read, as a count', () {
    final lines = voicesLines(
      coverage,
      'CAM++',
      const VoiceLearningRunning(done: 3, total: 12),
    );
    expect(lines.headline, 'Learning voices, 3 of 12 recordings read');
    expect(lines.failed, isFalse);
  });

  test('before it knows the total, it says what it is doing', () {
    final lines = voicesLines(coverage, 'CAM++', const VoiceLearningRunning());
    expect(lines.headline, 'Finding the voices to learn');
  });

  test('finished says what it learned and why the rest was not', () {
    final lines = voicesLines(
      coverage,
      'CAM++',
      const VoiceLearningFinished(
        VoiceLearningOutcome(
          learned: 2,
          unlearned: 1,
          recordingsRead: 12,
          stoppedEarly: false,
        ),
      ),
    );
    expect(lines.headline, 'Learned 2 voices from 12 recordings');
    expect(lines.detail, startsWith('1 voice still unknown to CAM++'));
  });

  test('stopped for a recording says so, and how far it got', () {
    final lines = voicesLines(
      coverage,
      'CAM++',
      const VoiceLearningFinished(
        VoiceLearningOutcome(
          learned: 1,
          unlearned: 2,
          recordingsRead: 4,
          stoppedEarly: true,
        ),
      ),
    );
    expect(lines.headline, 'Stopped for a recording after learning 1 voice');
    expect(lines.detail, isNull);
  });

  test('a failure is a word, the reason, and that nothing changed', () {
    final lines = voicesLines(
      coverage,
      'CAM++',
      const VoiceLearningFailed('Not enough memory free right now.'),
    );
    expect(
      lines.headline,
      "Couldn't learn voices. Not enough memory free right now.",
    );
    expect(lines.detail, 'Nothing was changed.');
    expect(lines.failed, isTrue);
  });

  test('with no kept audio to read, it says that rather than "0 of 0"', () {
    final lines = voicesLines(
      coverage,
      'CAM++',
      const VoiceLearningFinished(
        VoiceLearningOutcome(
          learned: 0,
          unlearned: 3,
          recordingsRead: 0,
          stoppedEarly: false,
        ),
      ),
    );
    expect(lines.headline, 'No kept audio has these voices in it');
  });
}
