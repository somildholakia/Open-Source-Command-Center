import 'dart:ui' show SemanticsAction, SemanticsRole, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';

const routes = {
  '/': 'Home',
  '/activity': 'Activity',
  '/contributions': 'Contributions',
  '/progress': 'Progress',
  '/profile': 'Profile',
  '/settings': 'Settings',
};

Finder tab(String path) => find.byKey(ValueKey('navigation-$path'));

Future<GoRouter> showShell(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final router = GoRouter(
    routes: [
      ShellRoute(
        builder: (context, state, child) => MainShell(child: child),
        routes: [
          for (final route in routes.entries)
            GoRoute(
              path: route.key,
              pageBuilder: (context, state) => NoTransitionPage(
                child: Center(child: Text('Viewing ${route.value}')),
              ),
            ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('320dp and large text expose distinct reachable semantic tabs', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      final router = await showShell(tester, const Size(320, 568));
      expect(find.bySemanticsLabel('Main navigation'), findsOneWidget);
      for (final route in routes.entries.take(5)) {
        final target = tab(route.key);
        final data = tester.getSemantics(target).getSemanticsData();
        expect(data.label, route.value);
        expect(data.role, SemanticsRole.tab);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
        expect(
          data.flagsCollection.isSelected,
          route.key == '/' ? Tristate.isTrue : Tristate.isFalse,
        );
        expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      }
      expect(
        tester.getTopLeft(tab('/profile')).dy,
        greaterThan(tester.getTopLeft(tab('/')).dy),
      );

      // F6 leaves the page-local focus scope; Tab traverses global tabs.
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      await tester.pumpAndSettle();
      var activityFocused = false;
      for (var i = 0; i < 7 && !activityFocused; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        FocusManager.instance.primaryFocus?.context?.visitAncestorElements((
          element,
        ) {
          if (element.widget.key == const ValueKey('navigation-/activity')) {
            activityFocused = true;
            return false;
          }
          return true;
        });
      }
      expect(activityFocused, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Viewing Activity'), findsOneWidget);

      router.go('/settings');
      await tester.pumpAndSettle();
      expect(find.text('Viewing Settings'), findsOneWidget);
      expect(
        tester
            .getSemantics(tab('/profile'))
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(
        tester
            .getSemantics(tab('/'))
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
    'reduced motion reveals the focused rail tab without a scroll animation',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final router = await showShell(tester, const Size(640, 240));
      router.go('/profile');
      await tester.pumpAndSettle();

      final rail = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(rail.maxScrollExtent, greaterThan(0));
      expect(rail.pixels, 0);
      expect(tab('/profile').hitTestable(), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      // No elapsed time to finish an animation; the reveal must be immediate.
      await tester.pump();
      expect(rail.pixels, greaterThan(0));
      expect(tab('/profile').hitTestable(), findsOneWidget);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'Navigation: Profile',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('short landscape rail scrolls instead of clipping Profile', (
    tester,
  ) async {
    await showShell(tester, const Size(640, 304));
    final scroll = find.byType(Scrollable);
    await tester.scrollUntilVisible(tab('/profile'), 80, scrollable: scroll);
    await tester.tap(tab('/profile'));
    await tester.pumpAndSettle();
    expect(find.text('Viewing Profile'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
