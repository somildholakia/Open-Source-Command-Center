import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/offline_account_scenario.dart';

void main() {
  for (final profile in [
    (label: 'compact phone', size: const Size(320, 568), textScale: 1.0),
    (label: 'tablet rail', size: const Size(800, 1100), textScale: 1.3),
  ]) {
    testWidgets(
      'offline startup, relaunch, retry, and account replacement on ${profile.label}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = profile.size;
        tester.platformDispatcher.textScaleFactorTestValue = profile.textScale;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        SharedPreferences.setMockInitialValues({});
        String? clipboard;
        Completer<void>? pendingCopy;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            await pendingCopy?.future;
            clipboard = (call.arguments as Map)['text'] as String;
          } else if (call.method == 'Clipboard.getData') {
            return {'text': clipboard};
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await exerciseOfflineAccount(
          tester,
          holdNextClipboardCopy: () {
            final gate = pendingCopy = Completer<void>();
            return () {
              pendingCopy = null;
              gate.complete();
            };
          },
        );
      },
    );
  }
}
