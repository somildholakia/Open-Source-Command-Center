import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/features/activity/presentation/pages/activity_page.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/activity_contrast_test_helpers.dart';
import 'support/activity_feed_test_helpers.dart';
import 'support/fake_developer_provider.dart';

void main() {
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Activity preview small text stays readable in ${theme.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({'theme_mode': theme.name});
      final provider = FakeDeveloperProvider();
      await tester.pumpWidget(
        App(authService: AuthService(), developerProvider: provider),
      );
      await tester.pumpAndSettle();

      final preview = find.text('Preview app (local demo)');
      await tester.ensureVisible(preview);
      await tester.pumpAndSettle();
      await tester.tap(preview);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('navigation-/activity')));
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(ActivityPage));
      expect(
        Theme.of(page).brightness,
        theme == ThemeMode.light ? Brightness.light : Brightness.dark,
      );

      final measured = <String, String>{};
      for (final label in [
        'Sample feed',
        'PR Opened',
        'Issue Closed',
        '4 days ago',
        'flutter/packages',
        'End of sample feed',
      ]) {
        await revealActivityText(tester, label);
        final text = find.text(label);
        expect(text.hitTestable(), findsOneWidget);
        final ratio = activityTextContrast(tester, text);
        if (ratio < 4.5) measured[label] = ratio.toStringAsFixed(2);
      }
      expect(measured, isEmpty, reason: 'Text measured below 4.5:1');
      expect(provider.fetchActivityCalls, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
