import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/shared/widgets/surfaces.dart';

void main() {
  testWidgets('a meter draws how far the work has come', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: WorkMeter(fraction: 0.25, width: 200)),
      ),
    );

    final fill = find.descendant(
      of: find.byType(FractionallySizedBox),
      matching: find.byType(ColoredBox),
    );
    // It was 0 high: a fill nobody ever saw.
    expect(tester.getSize(fill), const Size(50, 2));
    expect(
      tester.widget<ColoredBox>(fill).color,
      isIn([MinuteColors.light.mute, MinuteColors.dark.mute]),
    );
  });
}
