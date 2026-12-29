/// The archive strip follows what happens to the lines it draws.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

void main() {
  test('a line that gets its speaker late is drawn again', () async {
    // Keyed on the number of segments, the strip was read once per count and
    // kept the colours it had before the voice was confirmed.
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final repo = DriftRecordingRepository(db);
    final container = ProviderContainer(
      overrides: [recordingRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    final recording = await repo.startRecording(
      uuid: 'r1',
      title: 'Platform sync',
      startedAt: DateTime(2026, 3, 3),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await repo.appendSegments(recording.id, const [
      NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 3),
        text: 'The audit closes Thursday.',
      ),
    ]);

    final drawn = <List<int?>>[];
    container.listen(utteranceBoundsProvider(recording.id), (_, next) {
      if (next.value case final bounds?) {
        drawn.add([for (final turn in bounds) turn.speakerId]);
      }
    });
    await pumpEventQueue();
    expect(drawn.last, [null]);

    final speaker = await repo.enrollSpeaker(
      embedding: Float32List.fromList(const [1, 0, 0]),
      embeddingModelId: 'campplus',
    );
    await repo.attributeSegment(
      recordingId: recording.id,
      idx: 0,
      speakerId: speaker,
    );
    await pumpEventQueue();

    expect(drawn.last, [speaker]);
  });
}
