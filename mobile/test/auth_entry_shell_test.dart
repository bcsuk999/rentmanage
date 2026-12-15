import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentmanage/api.dart';
import 'package:rentmanage/app_theme.dart';
import 'package:rentmanage/login_page.dart';

void main() {
  testWidgets('logo glides from the splash centre to the header', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: AuthEntryShell(
          api: ApiClient('http://localhost:1'),
          onSignedIn: (_) {},
        ),
      ),
    );
    await tester.pump();

    final logo = find.byKey(const ValueKey('auth-logo'));
    final sheet = find.byKey(const ValueKey('auth-sheet'));
    final screenHeight = 2400 / 3.0;

    // Splash: 220 wide, centred near the middle, sheet fully below the screen.
    expect(tester.getSize(logo).width, 220);
    final splashLogoCentre = tester.getCenter(logo).dy;
    final expectedCentre =
        screenHeight / 2 + (-0.08) * (screenHeight - 220 / (1020 / 816)) / 2;
    expect(splashLogoCentre, closeTo(expectedCentre, 1));
    expect(tester.getTopLeft(sheet).dy, greaterThanOrEqualTo(screenHeight));

    // Hold for the two seconds, then let the 550ms glide run.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 600));

    // Login: 180 wide, top of the safe area + 16, sheet in place.
    expect(tester.getSize(logo).width, 180);
    expect(tester.getTopLeft(logo).dy, closeTo(16, 1));
    expect(tester.getTopLeft(sheet).dy, lessThan(screenHeight));
  });

  testWidgets('backdrop keeps its size when the keyboard opens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    // 900 physical px = a 300 logical px keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: AuthEntryShell(
          api: ApiClient('http://localhost:1'),
          onSignedIn: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 600));

    // The Scaffold body is now 300px shorter (the sheet ends at the keyboard),
    // but the silk waves still cover the whole 800px screen: BoxFit.fill must
    // not squeeze them.
    final sheet = find.byKey(const ValueKey('auth-sheet'));
    expect(tester.getBottomLeft(sheet).dy, closeTo(500, 0.1));
    expect(tester.getSize(find.byType(SvgPicture)).height, closeTo(800, 0.1));
  });

  testWidgets('Remember me checkbox is tappable once the sheet has arrived', (
    tester,
  ) async {
    // Short screen: the faded splash pill sits right over the checkbox row,
    // which is exactly the case that used to swallow the tap.
    tester.view.physicalSize = const Size(1080, 2100);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: AuthEntryShell(
          api: ApiClient('http://localhost:1'),
          onSignedIn: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 600));

    final checkbox = find.byType(Checkbox);
    expect(tester.widget<Checkbox>(checkbox).value, isFalse);
    await tester.tap(checkbox);
    await tester.pump();
    expect(tester.widget<Checkbox>(checkbox).value, isTrue);
  });

  testWidgets('reduced motion snaps to the login state after the hold', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: buildLightTheme(),
          home: AuthEntryShell(
            api: ApiClient('http://localhost:1'),
            onSignedIn: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    // No entrance spring: the splash logo is already full size.
    final logo = find.byKey(const ValueKey('auth-logo'));
    expect(tester.getSize(logo).width, 220);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    // The glide is skipped entirely.
    expect(tester.getSize(logo).width, 180);
  });
}
