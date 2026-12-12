import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/in_app_achievement_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'support/achievement_notice_scenario.dart';

class _DelayedNoticePreferences extends InMemorySharedPreferencesStore {
  _DelayedNoticePreferences(this.gate) : super.withData({});

  final NoticePreferenceWriteGate gate;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.in_app_achievement_notices_v1') {
      await gate.beforeWrite();
    }
    return super.setValue(valueType, key, value);
  }
}

void main() {
  for (final size in [const Size(320, 568), const Size(800, 1040)]) {
    testWidgets('Achievement notice can be dismissed at ${size.width}dp', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var opened = 0;
      var visible = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                if (!visible) return const SizedBox.shrink();
                return InAppAchievementNotice(
                  titles: const ['First PR', 'First Merge'],
                  onDismiss: () => setState(() => visible = false),
                  onOpenProgress: () => opened++,
                );
              },
            ),
          ),
        ),
      );
      final dismiss = find.byKey(const ValueKey('dismiss-achievement-notice'));
      expect(find.text('2 achievements unlocked.'), findsOneWidget);
      expect(dismiss.hitTestable(), findsOneWidget);
      await tester.tap(dismiss);
      await tester.pumpAndSettle();
      expect(find.byType(InAppAchievementNotice), findsNothing);
      expect(opened, 0);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
      'Achievement notices require opt-in, foreground and a saved award at ${size.width}dp',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        SharedPreferences.setMockInitialValues({});
        final original = SharedPreferencesStorePlatform.instance;
        final gate = NoticePreferenceWriteGate();
        SharedPreferencesStorePlatform.instance = _DelayedNoticePreferences(
          gate,
        );
        addTearDown(() => SharedPreferencesStorePlatform.instance = original);
        await exerciseAchievementNotices(tester, preferenceWriteGate: gate);
      },
    );
  }
}
