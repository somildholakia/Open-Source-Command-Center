import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/progress_share_scenario.dart';

void main() {
  testWidgets(
    'Progress rolls saved quests into Monday, retains data and copies current values',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      String? clipboard;
      var failWrite = false;
      var writeCount = 0;
      final firstSuccess = Completer<void>();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          writeCount++;
          if (failWrite) {
            failWrite = false;
            throw PlatformException(code: 'clipboard-unavailable');
          }
          await firstSuccess.future;
          clipboard = (call.arguments as Map)['text'] as String;
        } else if (call.method == 'Clipboard.getData') {
          return clipboard == null ? null : {'text': clipboard};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await exerciseProgressShare(
        tester,
        rejectNextCopy: () => failWrite = true,
        gatedCopy: (release: firstSuccess.complete, writes: () => writeCount),
      );
    },
  );
}
