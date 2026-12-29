import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/shared/motion.dart';
import 'package:minute/shared/widgets/surfaces.dart';

/// A label leaves out the semantics of what is inside, which is where the tap
/// would have come from.
void main() {
  Future<void> show(
    WidgetTester tester,
    Widget child, {
    bool reduceMotion = false,
  }) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: child),
      ),
    ),
  );

  for (final (name, build) in <(String, Widget Function(VoidCallback?))>[
    (
      'Pressable',
      (onTap) => Pressable(
        onTap: onTap,
        semanticLabel: 'Do it',
        child: const Text('Do'),
      ),
    ),
    ('ActionButton', (onTap) => ActionButton(label: 'Do it', onTap: onTap)),
  ]) {
    testWidgets('a labelled $name can be pressed by a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await show(tester, build(() => taps++));

      final target = find.semantics.byLabel('Do it');
      expect(target, findsOne);
      expect(
        target,
        isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
      );
      // The only one: what is inside is not a second target.
      expect(find.semantics.byAction(SemanticsAction.tap), findsOne);
      tester.semantics.tap(target);
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('a labelled $name with nothing to do offers no tap', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await show(tester, build(null));
      expect(
        find.semantics.byLabel('Do it'),
        isSemantics(isButton: true, isEnabled: false, hasTapAction: false),
      );
      handle.dispose();
    });
  }

  testWidgets('one that is not enabled offers no tap either', (tester) async {
    final handle = tester.ensureSemantics();
    await show(
      tester,
      Pressable(
        onTap: () {},
        enabled: false,
        semanticLabel: 'Do it',
        child: const Text('Do'),
      ),
    );
    expect(find.semantics.byAction(SemanticsAction.tap), findsNothing);
    handle.dispose();
  });

  testWidgets('one without a label keeps the tap of what is inside', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await show(
      tester,
      Pressable(onTap: () => taps++, child: const Text('Do')),
    );
    expect(find.semantics.byAction(SemanticsAction.tap), findsOne);
    tester.semantics.tap(find.semantics.byLabel('Do'));
    expect(taps, 1);
    handle.dispose();
  });

  group('Unfolding', () {
    Widget panel(double height) =>
        Unfolding(child: SizedBox(width: 100, height: height));
    double height(WidgetTester tester) =>
        tester.getSize(find.byType(Unfolding)).height;

    testWidgets('takes a new height over a moment', (tester) async {
      await show(tester, panel(0));
      await show(tester, panel(80));
      await tester.pump(const Duration(milliseconds: 60));
      expect(height(tester), allOf(greaterThan(0), lessThan(80)));
      await tester.pumpAndSettle();
      expect(height(tester), 80);
    });

    testWidgets('takes it at once under reduced motion, and back', (
      tester,
    ) async {
      await show(tester, panel(0), reduceMotion: true);
      for (final next in [80.0, 20.0, 0.0]) {
        await show(tester, panel(next), reduceMotion: true);
        expect(tester.takeException(), isNull);
        expect(height(tester), next);
        expect(tester.hasRunningAnimations, isFalse);
      }
    });
  });
}
