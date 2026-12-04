import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sign_out_scenario.dart';

void main() {
  for (final profile in [
    (label: 'compact phone', size: const Size(320, 568), textScale: 1.0),
    (label: 'tablet rail', size: const Size(800, 1100), textScale: 1.3),
  ]) {
    testWidgets('app sign-out waits for the provider on ${profile.label}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = profile.size;
      tester.platformDispatcher.textScaleFactorTestValue = profile.textScale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({});
      await exerciseSignOut(tester);
    });
  }
}
