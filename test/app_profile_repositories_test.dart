import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/profile_repositories_scenario.dart';

void main() {
  for (final size in [const Size(320, 568), const Size(800, 1040)]) {
    testWidgets(
      'Profile repository browser is scoped and offline at ${size.width}dp',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        SharedPreferences.setMockInitialValues({});
        await exerciseProfileRepositories(tester);
      },
    );
  }
}
