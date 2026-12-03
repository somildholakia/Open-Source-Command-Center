import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/password_reset_scenario.dart';

void main() {
  testWidgets(
    'password reset feedback follows the provider and keeps newer sign-in',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
      await exercisePasswordReset(tester);
    },
  );
}
