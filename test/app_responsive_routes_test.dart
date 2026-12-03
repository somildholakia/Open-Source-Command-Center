import 'dart:ui' show SemanticsAction, SemanticsRole, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/activity_contrast_test_helpers.dart';
import 'support/activity_feed_test_helpers.dart';
import 'support/fake_developer_provider.dart';

class _FixtureAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'responsive-test',
    email: 'fixture@example.invalid',
    displayName: 'Layout Fixture',
  );
}

Finder _tab(String path) => find.byKey(ValueKey('navigation-$path'));

Future<void> _show(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
}

Future<void> _open(WidgetTester tester, String path) async {
  final target = _tab(path);
  await _show(tester, target);
  final size = tester.getSize(target);
  expect(size.width, greaterThanOrEqualTo(48));
  expect(size.height, greaterThanOrEqualTo(48));
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void _expectSelected(WidgetTester tester, String path, {String? route}) {
  final tab = tester.widget<Semantics>(_tab(path)).properties;
  expect(tab.role, SemanticsRole.tab);
  expect(tab.selected, isTrue);
  final shell = tester.element(find.byType(MainShell));
  expect(GoRouterState.of(shell).uri.path, route ?? path);
}

Future<FakeDeveloperProvider> _launchOfflineApp(
  WidgetTester tester,
  ThemeMode theme,
  Size size, {
  required double textScale,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  SharedPreferences.setMockInitialValues({'theme_mode': theme.name});
  final prefs = await SharedPreferences.getInstance();
  const account = ConnectedAccount(
    providerId: 'github',
    username: 'layout-fixture',
    avatarUrl: '',
    profileUrl: '',
  );
  await SharedPrefsConnectionStore(prefs).save(
    ProviderConnectionRecord.connected(providerId: 'github', account: account),
  );

  final cache = LocalSnapshotStore(prefs);
  final now = DateTime.now();
  final summary = ContributionSummary(
    dailyCounts: {
      contributionDateKey(now): 3,
      contributionDateKey(ContributionWindow.shiftDay(now, -1)): 1,
    },
    fetchedAt: now,
  );
  final activities = [
    sampleActivity(
      id: 'responsive-fixture-event',
      title: 'Saved responsive layout change',
      timestamp: now,
      repository: 'layout-fixture/command-center',
      commitCount: 1234,
    ),
  ];
  await cache.write(
    accountId: 'github:layout-fixture',
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(summary),
    schemaVersion: 1,
  );
  await cache.write(
    accountId: 'github:layout-fixture',
    namespace: 'activity',
    payload: {'items': ProviderSnapshotCodec.encodeActivities(activities)},
    schemaVersion: 1,
  );

  final provider = FakeDeveloperProvider(
    connected: true,
    dataFailure: const NetworkUnavailable(),
  );
  await tester.pumpWidget(
    App(authService: _FixtureAuth(), developerProvider: provider),
  );
  await tester.pumpAndSettle();
  expect(find.byType(MainShell), findsOneWidget);
  expect(provider.fetchActivityCalls, greaterThan(0));
  return provider;
}

void main() {
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('saved routes reflow on phone and tablet in ${theme.name}', (
      tester,
    ) async {
      final provider = await _launchOfflineApp(
        tester,
        theme,
        const Size(390, 844),
        textScale: 1.3,
      );
      final activityRequests = provider.fetchActivityCalls;
      for (final size in [
        const Size(390, 844),
        const Size(844, 390),
        const Size(800, 1100),
      ]) {
        // Exercise rotating/resizing the same actual routed app.
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();

        await _open(tester, '/');
        _expectSelected(tester, '/');
        final shell = tester.element(find.byType(MainShell));
        expect(MediaQuery.sizeOf(shell), size);
        expect(
          Theme.of(shell).brightness,
          theme == ThemeMode.light ? Brightness.light : Brightness.dark,
        );
        final home = tester.getRect(_tab('/'));
        if (size.width < 600) {
          expect(home.top, greaterThan(size.height / 2));
        } else {
          expect(home.left, 0);
          expect(home.width, lessThanOrEqualTo(112));
        }
        await _show(tester, find.text('Pull Requests'));
        expect(tester.takeException(), isNull, reason: 'Home at $size');

        await _open(tester, '/activity');
        _expectSelected(tester, '/activity');
        for (final label in [
          'Saved feed',
          'MILESTONES',
          '2D STREAK • ACTIVE TODAY',
        ]) {
          await revealActivityText(tester, label);
          expectReadableActivityText(tester, label);
        }
        await revealActivityText(tester, 'Longest streak');
        expect(find.text('Longest streak').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Activity at $size');

        await _open(tester, '/contributions');
        _expectSelected(tester, '/contributions');
        await _show(tester, find.text('Contribution Analytics'));
        expect(find.text('SAVED'), findsWidgets);
        expect(
          tester.takeException(),
          isNull,
          reason: 'Contributions at $size',
        );

        await _open(tester, '/progress');
        _expectSelected(tester, '/progress');
        await _show(tester, find.text('Your Progress'));
        expect(tester.takeException(), isNull, reason: 'Progress at $size');

        await _open(tester, '/profile');
        _expectSelected(tester, '/profile');
        final settings = find.text('Settings');
        await _show(tester, settings);
        await tester.tap(settings);
        await tester.pumpAndSettle();
        _expectSelected(tester, '/profile', route: '/settings');
        await _show(tester, find.text('Appearance'));
        expect(tester.takeException(), isNull, reason: 'Settings at $size');
      }
      expect(provider.fetchActivityCalls, activityRequests);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'the real tablet rail stays in the semantics tree across routes',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await _launchOfflineApp(
          tester,
          ThemeMode.dark,
          const Size(800, 1100),
          textScale: 1.3,
        );
        const labels = {
          '/': 'Home',
          '/activity': 'Activity',
          '/contributions': 'Contributions',
          '/progress': 'Progress',
          '/profile': 'Profile',
        };
        void expectRail(String selected) {
          for (final tab in labels.entries) {
            final data = tester.getSemantics(_tab(tab.key)).getSemanticsData();
            expect(data.label, tab.value);
            expect(data.role, SemanticsRole.tab);
            expect(data.hasAction(SemanticsAction.tap), isTrue);
            expect(
              data.flagsCollection.isSelected,
              tab.key == selected ? Tristate.isTrue : Tristate.isFalse,
            );
          }
        }

        expectRail('/');
        for (final path in labels.keys.skip(1)) {
          await _open(tester, path);
          expectRail(path);
        }
        final settings = find.text('Settings');
        await _show(tester, settings);
        await tester.tap(settings);
        await tester.pumpAndSettle();
        expectRail('/profile');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('rotating offline Activity preserves its search and tab', (
    tester,
  ) async {
    const portrait = Size(390, 844);
    const landscape = Size(844, 390);
    final provider = await _launchOfflineApp(
      tester,
      ThemeMode.dark,
      portrait,
      textScale: 1.3,
    );
    final requests = provider.fetchActivityCalls;
    await _open(tester, '/activity');
    final search = find.byType(TextField);
    await _show(tester, search);
    await tester.enterText(search, 'saved responsive');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    for (final size in [landscape, portrait]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      _expectSelected(tester, '/activity');
      expect(
        tester.widget<TextField>(search).controller!.text,
        'saved responsive',
      );
      expect(find.text('1 of 1 loaded activity'), findsOneWidget);
      await revealActivityText(tester, 'Saved responsive layout change');
      final home = tester.getCenter(_tab('/'));
      final activity = tester.getCenter(_tab('/activity'));
      if (size == landscape) {
        expect(home.dx, closeTo(activity.dx, 1));
        expect(home.dy, lessThan(activity.dy));
      } else {
        expect(home.dy, closeTo(activity.dy, 1));
        expect(home.dx, lessThan(activity.dx));
      }
      expect(tester.takeException(), isNull);
    }
    expect(provider.fetchActivityCalls, requests);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [const Size(320, 568), const Size(640, 304)]) {
    testWidgets('startup and metrics reflow at 200 percent text on $size', (
      tester,
    ) async {
      await _launchOfflineApp(tester, ThemeMode.dark, size, textScale: 2);
      await _open(tester, '/');
      final label = find.text('Pull Requests');
      await _show(tester, label);
      expect(
        tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
        isFalse,
      );
      final commits = find.text('1234');
      await _show(tester, commits);
      expect(
        tester.renderObject<RenderParagraph>(commits).didExceedMaxLines,
        isFalse,
      );
      expect(tester.takeException(), isNull, reason: 'Home at $size');

      await _open(tester, '/activity');
      await revealActivityText(tester, 'Longest streak');
      final milestone = find.text('Longest streak');
      expect(milestone.hitTestable(), findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(milestone).didExceedMaxLines,
        isFalse,
      );
      expect(tester.takeException(), isNull, reason: 'Activity at $size');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
