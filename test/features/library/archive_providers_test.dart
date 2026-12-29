import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/cleanup/summary_shape.dart';
import 'package:minute/features/library/archive_providers.dart';
import 'package:minute/features/library/recording.dart';

import '../../support/summaries.dart';

void main() {
  List<RecordingSummary> of(List<SummaryShape?> shapes) => [
    for (final (id, shape) in shapes.indexed) summaryOf(id: id, shape: shape),
  ];

  test('kinds are offered once there are two to choose between', () {
    for (final shapes in const [
      <SummaryShape?>[],
      [null, null],
      [SummaryShape.meeting, SummaryShape.meeting],
      [SummaryShape.meeting, SummaryShape.general, null],
    ]) {
      expect(kindChoices(of(shapes), chosen: null), isEmpty);
    }
    expect(
      kindChoices(
        of(const [
          SummaryShape.voiceNote,
          null,
          SummaryShape.general,
          SummaryShape.meeting,
          SummaryShape.voiceNote,
        ]),
        chosen: null,
      ),
      [SummaryShape.meeting, SummaryShape.voiceNote],
    );
  });

  test('the one that is on stays, whatever became of its recordings', () {
    expect(
      kindChoices(of(const [SummaryShape.meeting]), chosen: SummaryShape.talk),
      [SummaryShape.meeting, SummaryShape.talk],
    );
    expect(
      kindChoices(of(const [null]), chosen: SummaryShape.talk),
      [SummaryShape.talk],
    );
  });

  test('a kind keeps its own, and no kind keeps all', () {
    final all = of(const [SummaryShape.talk, null, SummaryShape.meeting]);
    expect(ofKind(all, null), all);
    expect(ofKind(all, SummaryShape.meeting).single.recording.id, 2);
    expect(ofKind(all, SummaryShape.interview), isEmpty);
  });

  test('every kind but general has a name for many', () {
    for (final shape in SummaryShape.values) {
      expect(shape.plural == null, shape == SummaryShape.general);
    }
  });
}
