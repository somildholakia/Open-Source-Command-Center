import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/core/config/app_build_identity.dart';
import 'package:opensource_command_center/features/settings/presentation/widgets/build_identity_section.dart';

void main() {
  const revision = '0efbc4d297267d87a606e777773d8829ad5aac12';
  const identity = AppBuildIdentity(
    sourceRevision: revision,
    version: '1.6.2+9',
  );
  const screen = MaterialApp(
    home: Scaffold(
      // The production Settings route places About in a scrollable column.
      body: SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: BuildIdentitySection(identity: identity),
      ),
    ),
  );

  final copy = find.widgetWithText(OutlinedButton, 'Copy build fingerprint');

  testWidgets('copies the full fingerprint at 320 dp and 200% text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    String? contents;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        contents = (call.arguments as Map<Object?, Object?>)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(screen);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      revision,
    );
    expect(tester.getSize(copy).height, greaterThanOrEqualTo(48));
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(contents, identity.fingerprint);
    final copyFeedback = find.text('Build fingerprint copied.');
    expect(copyFeedback, findsOneWidget);
    await tester.ensureVisible(copyFeedback);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('copy feedback leaves bottom navigation reachable', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    var navigated = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: TextButton(
            onPressed: () => navigated = true,
            child: const Text('Leave settings'),
          ),
          body: const Scaffold(body: BuildIdentitySection(identity: identity)),
        ),
      ),
    );
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(find.text('Build fingerprint copied.'), findsOneWidget);
    await tester.tap(find.text('Leave settings'));
    expect(navigated, isTrue);
  });

  testWidgets('one copy waits for clipboard acknowledgement before success', (
    tester,
  ) async {
    final pending = Completer<void>();
    final semantics = tester.ensureSemantics();
    final writes = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map<Object?, Object?>)['text'] as String);
        await pending.future;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    try {
      await tester.pumpWidget(screen);
      final queuedPress = tester.widget<OutlinedButton>(copy).onPressed!;
      final focus = Focus.of(
        tester.element(find.text('Copy build fingerprint')),
      );
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      queuedPress();
      await tester.pump();
      expect(writes, [identity.fingerprint]);
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(writes, [identity.fingerprint]);
      expect(
        tester
            .getSemantics(find.text('Copying build fingerprint…'))
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      expect(find.text('Build fingerprint copied.'), findsNothing);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('Build fingerprint copied.'), findsOneWidget);
      expect(find.text('Copying build fingerprint…'), findsNothing);
      expect(tester.widget<OutlinedButton>(copy).onPressed, isNotNull);
      expect(focus.hasPrimaryFocus, isTrue);
    } finally {
      if (!pending.isCompleted) pending.complete();
      semantics.dispose();
    }
  });

  testWidgets('clipboard failure does not report a successful copy', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        throw PlatformException(code: 'restricted');
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(screen);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(find.text('Build fingerprint copied.'), findsNothing);
    expect(find.textContaining('Could not copy'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
  });
}
