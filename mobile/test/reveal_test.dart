import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentmanage/motion.dart';

/// MaterialApp adds its own route FadeTransition, so pick the one whose
/// direct child is the text inside Reveal.
FadeTransition revealFade(WidgetTester tester) =>
    find
            .byWidgetPredicate(
              (w) =>
                  w is FadeTransition &&
                  w.child is Text &&
                  (w.child as Text).data == 'Payment record',
            )
            .evaluate()
            .first
            .widget
        as FadeTransition;

void main() {
  testWidgets('Reveal fades in without reading MediaQuery in initState', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Reveal(child: Text('Payment record'))),
    );

    expect(tester.takeException(), isNull);
    expect(revealFade(tester).opacity.value, lessThan(1.0));

    await tester.pumpAndSettle();
    expect(revealFade(tester).opacity.value, 1.0);
  });

  testWidgets('Reveal shows content immediately under reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const Reveal(child: Text('Payment record')),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(revealFade(tester).opacity.value, 1.0);
  });
}
