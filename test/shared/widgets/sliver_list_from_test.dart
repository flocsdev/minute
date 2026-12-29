/// A list that opens in its middle, under a pinned header, without building
/// what is above it.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/shared/widgets/sliver_list_from.dart';

const _count = 10000;
const _headerExtent = 60.0;

/// Rows of very different heights, as paragraphs are.
double _extentOf(int index) => 40 + (index * 37 % 11) * 30;

class _Page extends StatelessWidget {
  const _Page({required this.list, this.built, this.start});

  final Key list;
  final Set<int>? built;
  final ListPlace? start;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 300)),
        const PinnedHeaderSliver(child: SizedBox(height: _headerExtent)),
        SliverListFrom.builder(
          key: list,
          start: start,
          itemCount: _count,
          itemBuilder: (context, index) {
            built?.add(index);
            return SizedBox(
              key: ValueKey(index),
              height: _extentOf(index),
              child: Text('$index'),
            );
          },
        ),
      ],
    ),
  );
}

void main() {
  double topOfRow(WidgetTester tester, int index) =>
      tester.getTopLeft(find.byKey(ValueKey(index))).dy;

  testWidgets('opens at a row far down, having built only what is seen', (
    tester,
  ) async {
    final built = <int>{};
    await tester.pumpWidget(
      _Page(list: GlobalKey(), built: built, start: const ListPlace(7000)),
    );

    expect(topOfRow(tester, 7000), moreOrLessEquals(_headerExtent));
    expect(built.length, lessThan(60));
    expect(built.every((i) => i > 6900), isTrue);
  });

  testWidgets('can open part of the way into a row, and says where it is', (
    tester,
  ) async {
    final list = GlobalKey();
    await tester.pumpWidget(
      _Page(list: list, start: const ListPlace(500, into: 25)),
    );

    expect(topOfRow(tester, 500), moreOrLessEquals(_headerExtent - 25));
    final top = SliverListFrom.topOf(list.currentContext);
    expect(top?.index, 500);
    expect(top?.into, moreOrLessEquals(25));
  });

  testWidgets('without a place it leaves the page at its top', (tester) async {
    final list = GlobalKey();
    await tester.pumpWidget(_Page(list: list));

    expect(topOfRow(tester, 0), 300 + _headerExtent);
    expect(SliverListFrom.topOf(list.currentContext), isNull);
  });

  testWidgets('scrolls back up to the first row without a jump', (
    tester,
  ) async {
    await tester.pumpWidget(
      _Page(list: GlobalKey(), start: const ListPlace(120)),
    );

    // Each drag moves whatever is on screen by exactly the drag, although the
    // rows arriving above are taller than the room that was guessed for them.
    const step = 50.0;
    var steps = 0;
    while (find.byKey(const ValueKey(0)).evaluate().isEmpty) {
      expect(steps++, lessThan(1000), reason: 'never reached the first row');
      final seen = tester
          .widgetList<SizedBox>(
            find.byWidgetPredicate(
              (w) => w is SizedBox && w.key is ValueKey<int>,
            ),
          )
          .map((w) => (w.key! as ValueKey<int>).value)
          .firstWhere((i) => topOfRow(tester, i) >= _headerExtent);
      final before = topOfRow(tester, seen);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(position.pixels - step);
      await tester.pump();
      expect(
        topOfRow(tester, seen) - before,
        moreOrLessEquals(step, epsilon: 0.01),
        reason: 'row $seen, step $steps',
      );
    }

    // And the page above the list is still there.
    await tester.drag(find.byType(Scrollable), const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(topOfRow(tester, 0), moreOrLessEquals(300 + _headerExtent));
    expect(tester.takeException(), isNull);
  });
}
