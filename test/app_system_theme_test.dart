import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/theme/theme_preference.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/system_theme_scenario.dart';

void main() {
  testWidgets(
    'System theme follows the platform and survives a fresh app root',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      addTearDown(() => ThemePreference.notifier.value = ThemeMode.dark);
      SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});

      await exerciseSystemTheme(
        tester,
        launch: () => tester.pumpWidget(App(authService: AuthService())),
        setPlatformTheme: (step) async {
          tester.platformDispatcher.platformBrightnessTestValue =
              step.brightness;
          await tester.pumpAndSettle();
        },
      );
    },
  );
}
