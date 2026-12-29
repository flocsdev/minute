import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/shared/widgets/readings.dart';

void main() {
  // In a test every character is as wide as the text is high: 13 here.
  Future<void> show(
    WidgetTester tester,
    List<String> parts, {
    required double width,
    bool elideLast = false,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: Readings(
            parts,
            style: MinuteType.reading_,
            elideLast: elideLast,
          ),
        ),
      ),
    ),
  );

  final second = find.text('in 2 recordings');

  testWidgets('are on one line where they fit', (tester) async {
    await show(tester, ['person', 'in 2 recordings'], width: 800);
    expect(
      tester.getTopLeft(second).dy,
      tester.getTopLeft(find.text('person')).dy,
    );
    expect(
      tester.getTopLeft(second).dx - tester.getTopRight(find.text('person')).dx,
      20,
    );
  });

  testWidgets('stand further apart in larger text', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Readings(
            const ['person', 'in 2 recordings'],
            style: MinuteType.reading_,
          ),
        ),
      ),
    );
    expect(
      tester.getTopLeft(second).dx - tester.getTopRight(find.text('person')).dx,
      40,
    );
  });

  testWidgets('break between two of them, and the next line starts with the second', (
    tester,
  ) async {
    await show(tester, ['person', 'in 2 recordings'], width: 260);
    expect(tester.getTopLeft(second).dx, 0);
    expect(
      tester.getTopLeft(second).dy,
      tester.getBottomLeft(find.text('person')).dy + MinuteSpace.xs,
    );
    expect(
      tester.getSize(second).height,
      tester.getSize(find.text('person')).height,
    );
  });

  testWidgets('break one that is longer than the line between its words', (
    tester,
  ) async {
    // Room for "Monday 3 November" and one character of the year.
    await show(tester, ['Monday 3 November 2025', '2 min'], width: 19 * 13);
    // The style's tracking takes 0.2 off every character.
    final date = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Monday 3 November 2025'),
        matching: find.byType(RichText),
      ),
    );
    final year = date.getBoxesForSelection(
      const TextSelection(baseOffset: 18, extentOffset: 22),
    );
    expect(year, hasLength(1), reason: 'the year is in one piece');
    expect(year.single.left, closeTo(0, 1));
    expect(year.single.top, greaterThan(0));
  });

  testWidgets('cut a long last one short on a line of its own', (tester) async {
    const alias = 'also called Maya from the window shop';
    await show(tester, ['person', alias], width: 260, elideLast: true);
    final last = find.text(alias);
    expect(
      tester.getSize(last).height,
      tester.getSize(find.text('person')).height,
    );
    expect(tester.getSize(last).width, lessThanOrEqualTo(260));
  });

  testWidgets('are read out as one line, and drawn with nothing between', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await show(tester, ['person', 'in 2 recordings'], width: 260);
    expect(find.bySemanticsLabel('person, in 2 recordings'), findsOneWidget);
    expect(
      tester.widgetList<Text>(find.byType(Text)).map((text) => text.data),
      ['person', 'in 2 recordings'],
    );
    handle.dispose();
  });
}
