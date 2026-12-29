import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/shared/widgets/scroll_edge_fade.dart';

/// The fade says that a list goes on past its edge, so what is checked is that
/// it says so only when that is true.
void main() {
  const viewport = Size(400, 600);
  const extent = ScrollEdgeFade.extent;
  final top = Rect.fromLTWH(0, 0, viewport.width, extent);
  final bottom = Rect.fromLTWH(
    0,
    viewport.height - extent,
    viewport.width,
    extent,
  );

  final scroll = ScrollController();
  tearDownAll(scroll.dispose);

  /// Rows that paint nothing, so that every rectangle drawn is a fade.
  Future<void> show(
    WidgetTester tester, {
    required int rows,
    Widget? first,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(
          size: viewport,
          child: ScrollEdgeFade(
            child: ListView(
              controller: scroll,
              children: [
                ?first,
                for (var i = 0; i < rows; i++) const SizedBox(height: 100),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  final faded = find
      .descendant(
        of: find.byType(ScrollEdgeFade),
        matching: find.byType(CustomPaint),
      )
      .first;

  void expectFades(List<Rect> edges) {
    expect(faded, paintsExactlyCountTimes(#drawRect, edges.length));
    var pattern = paints;
    for (final edge in edges) {
      pattern = pattern..rect(rect: edge);
    }
    if (edges.isNotEmpty) expect(faded, pattern);
  }

  Future<void> scrollTo(WidgetTester tester, double offset) async {
    scroll.jumpTo(offset);
    await tester.pump();
  }

  testWidgets('a list that fits has none', (tester) async {
    await show(tester, rows: 6);
    await tester.pump();
    expectFades([]);
  });

  testWidgets('it is at the edge the list goes on past', (tester) async {
    await show(tester, rows: 20);
    await tester.pump();
    expectFades([bottom]);

    await scrollTo(tester, 700);
    expectFades([top, bottom]);

    await scrollTo(tester, 1400);
    expectFades([top]);

    await scrollTo(tester, 0);
    expectFades([bottom]);
  });

  testWidgets('it follows a list that grows and shrinks by itself', (
    tester,
  ) async {
    await show(tester, rows: 3);
    await tester.pump();
    expectFades([]);
    await show(tester, rows: 20);
    await tester.pump();
    expectFades([bottom]);
    await show(tester, rows: 3);
    await tester.pump();
    expectFades([]);
  });

  testWidgets('what scrolls inside the list has no say in it', (tester) async {
    final inner = ScrollController();
    addTearDown(inner.dispose);
    await show(
      tester,
      rows: 3,
      first: SizedBox(
        height: 100,
        child: ListView(
          controller: inner,
          scrollDirection: Axis.horizontal,
          children: const [SizedBox(width: 2000)],
        ),
      ),
    );
    await tester.pump();
    inner.jumpTo(300);
    await tester.pump();
    expectFades([]);
  });

  testWidgets('a row under it can still be tapped', (tester) async {
    var taps = 0;
    await show(
      tester,
      rows: 20,
      first: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => taps++,
        child: const SizedBox(height: 100),
      ),
    );
    await tester.pump();
    await scrollTo(tester, 50);
    expectFades([top, bottom]);
    await tester.tapAt(const Offset(200, 4));
    expect(taps, 1);
  });
}
