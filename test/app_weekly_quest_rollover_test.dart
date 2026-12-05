import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/weekly_quest_rollover_scenario.dart';

void main() {
  for (final size in [const Size(320, 568), const Size(800, 1040)]) {
    testWidgets(
      'Progress preserves weekly quest rewards through local rollover at ${size.width}dp',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        SharedPreferences.setMockInitialValues({});
        await exerciseWeeklyQuestRollover(tester);
      },
    );
  }
}
