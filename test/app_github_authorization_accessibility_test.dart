import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/github_authorization_scenario.dart';

void main() {
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'GitHub device authorization fits a 320 dp phone at 200% in ${theme.name}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        SharedPreferences.setMockInitialValues({'theme_mode': theme.name});
        String? clipboard;
        final release = Completer<void>();
        var writes = 0;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            writes++;
            await release.future;
            if (writes == 2) throw PlatformException(code: 'clipboard-denied');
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

        const launcher = MethodChannel('plugins.flutter.io/url_launcher');
        final browser = Completer<void>();
        var launches = 0;
        messenger.setMockMethodCallHandler(launcher, (call) async {
          launches++;
          expect(
            (call.arguments as Map)['url'],
            'https://github.com/login/device',
          );
          await browser.future;
          return false;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

        await exerciseGithubAuthorizationPrompt(
          tester,
          gatedLaunch: (release: browser.complete, launches: () => launches),
          rejectFirstLinkCopy: true,
          gatedCopy: (release: release.complete, writes: () => writes),
        );
      },
    );
  }
}
