import 'dart:ui' show SemanticsAction, SemanticsRole, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/core/theme/theme_preference.dart';
import 'package:opensource_command_center/features/activity/presentation/pages/activity_page.dart';
import 'package:opensource_command_center/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:opensource_command_center/features/settings/presentation/pages/settings_page.dart';
import 'package:opensource_command_center/main.dart' as entry;

import '../test/support/achievement_notice_scenario.dart';
import '../test/support/profile_contribution_summary_scenario.dart';
import '../test/support/profile_github_sources_scenario.dart';
import '../test/support/profile_repositories_scenario.dart';
import '../test/support/contribution_comparison_scenario.dart';
import '../test/support/contribution_day_inspector_scenario.dart';
import '../test/support/contribution_peak_day_scenario.dart';
import '../test/support/daily_counts_account_scope_scenario.dart';
import '../test/support/disconnect_confirmation_scope_scenario.dart';
import '../test/support/activity_type_preference_scenario.dart';
import '../test/support/activity_details_scope_scenario.dart';
import '../test/support/activity_contrast_test_helpers.dart';
import '../test/support/activity_feed_test_helpers.dart';
import '../test/support/app_lifecycle_cycle.dart';
import '../test/support/clipboard_test_helpers.dart';
import '../test/support/github_authorization_scenario.dart';
import '../test/support/home_daily_quest_scenario.dart';
import '../test/support/home_streak_scenario.dart';
import '../test/support/home_today_scenario.dart';
import '../test/support/offline_account_scenario.dart';
import '../test/support/password_reset_scenario.dart';
import '../test/support/progress_consistency_scenario.dart';
import '../test/support/progress_milestones_scenario.dart';
import '../test/support/progress_share_scenario.dart';
import '../test/support/progression_reset_scope_scenario.dart';
import '../test/support/sign_out_scenario.dart';
import '../test/support/system_theme_scenario.dart';
import '../test/support/weekly_quest_evidence_scenario.dart';
import '../test/support/weekly_quest_rollover_scenario.dart';
import '../test/support/workload_coverage_scenario.dart';

const _expectedWidth = int.fromEnvironment('OSCC_EXPECT_VIEWPORT_WIDTH');
const _expectedFontPercent = int.fromEnvironment('OSCC_EXPECT_FONT_PERCENT');
const _verifyNativeRotation = bool.fromEnvironment(
  'OSCC_VERIFY_NATIVE_ROTATION',
);
const _verifyActivityKeyboard = bool.fromEnvironment(
  'OSCC_VERIFY_ACTIVITY_KEYBOARD',
);

// The CI stream driver sees these fixed markers and changes the disposable
// emulator through ADB. Flutter never overrides its test viewport here.
Future<void> _waitForNativeRotation(
  WidgetTester tester, {
  required String request,
  required Orientation orientation,
  required num width,
}) async {
  final shell = find.byType(MainShell);
  debugPrint('OSCC rotation request: $request');
  for (var i = 0; i < 120; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (shell.evaluate().isEmpty) continue;
    final screen = MediaQuery.of(tester.element(shell));
    if (screen.orientation == orientation &&
        (screen.size.width - width).abs() <= 2) {
      await tester.pumpAndSettle();
      final settled = MediaQuery.of(tester.element(shell));
      expect(settled.orientation, orientation);
      expect(settled.size.width, closeTo(width, 2));
      debugPrint(
        'OSCC confirmed native $request: '
        '${settled.size.width.toStringAsFixed(2)} × '
        '${settled.size.height.toStringAsFixed(2)} dp.',
      );
      return;
    }
  }
  fail('Android did not reach $request at ${width}dp.');
}

void _expectNativeViewport(WidgetTester tester, Finder target) {
  final context = tester.element(target);
  final size = MediaQuery.sizeOf(context);
  final fontScale = tester.platformDispatcher.textScaleFactor;
  final scaledBody = MediaQuery.textScalerOf(context).scale(14);
  if (_expectedWidth > 0) {
    expect(
      size.width,
      closeTo(_expectedWidth, 1),
      reason: 'Android width in dp',
    );
  }
  if (_expectedFontPercent > 0) {
    expect(fontScale, closeTo(_expectedFontPercent / 100, 0.02));
    // Android's font scaling can be nonlinear; check the preference reaches
    // this widget without assuming a linear factor for every point size.
    if (_expectedFontPercent > 100) {
      expect(scaledBody, greaterThan(14));
    }
  }
  debugPrint(
    'OSCC Android viewport: ${size.width} × ${size.height} dp; '
    'OS text scale ${fontScale.toStringAsFixed(2)}, '
    '14sp measures ${scaledBody.toStringAsFixed(2)}.',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('fresh Android startup and isolated local preview', (
    tester,
  ) async {
    await entry.main();
    await tester.pumpAndSettle();

    final preview = find.text('Preview app (local demo)');
    expect(preview, findsOneWidget);
    _expectNativeViewport(tester, preview);
    const expectedMotion = String.fromEnvironment('OSCC_EXPECT_REDUCED_MOTION');
    if (expectedMotion.isNotEmpty) {
      // Read the actual Android preference as seen by the installed app.
      // The emulator is configured by ADB; the Dart flag only requires it.
      final reduced = MediaQuery.disableAnimationsOf(tester.element(preview));
      expect(reduced, expectedMotion == 'true');
      debugPrint('OSCC Android reduced motion: $reduced.');
    }
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('LOCAL PREVIEW'), findsOneWidget);
    for (final font in ['Inter-400', 'JetBrainsMono-500', 'SpaceGrotesk-700']) {
      final bytes = await rootBundle.load('assets/fonts/$font.ttf');
      expect(bytes.lengthInBytes, greaterThan(20000));
    }

    final semantics = tester.ensureSemantics();
    try {
      Finder tab(String path) => find.byKey(ValueKey('navigation-$path'));
      void assertSelected(String path, String label) {
        final node = tester.getSemantics(tab(path)).getSemanticsData();
        expect(node.role, SemanticsRole.tab);
        expect(node.label, label);
        expect(node.flagsCollection.isSelected, Tristate.isTrue);
        expect(node.hasAction(SemanticsAction.tap), isTrue);
        expect(tester.getSize(tab(path)).height, greaterThanOrEqualTo(48));
      }

      assertSelected('/', 'Home');
      if (_expectedWidth > 0) {
        final home = tester.getRect(tab('/'));
        final activity = tester.getRect(tab('/activity'));
        final content = tester.getRect(find.byType(DashboardPage));
        for (final path in [
          '/',
          '/activity',
          '/contributions',
          '/progress',
          '/profile',
        ]) {
          expect(tab(path).hitTestable(), findsOneWidget);
          expect(tester.getSize(tab(path)).width, greaterThanOrEqualTo(48));
          expect(tester.getSize(tab(path)).height, greaterThanOrEqualTo(48));
        }
        if (_expectedWidth >= 600) {
          expect(home.left, closeTo(activity.left, 1));
          expect(activity.top, greaterThan(home.top));
          expect(home.right, lessThanOrEqualTo(content.left));
          debugPrint('OSCC Android navigation: reachable side rail.');
        } else {
          expect(home.top, greaterThanOrEqualTo(content.bottom));
          expect(activity.left, greaterThan(home.left));
          debugPrint('OSCC Android navigation: reachable bottom tabs.');
        }
      }
      await simulateForegroundReturn(tester);
      expect(find.text('LOCAL PREVIEW'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('home-today-contributions')),
        findsNothing,
      );
      expect(find.byTooltip('Refresh GitHub data'), findsNothing);
      for (final path in ['activity', 'contributions', 'progress', 'profile']) {
        await tester.tap(tab('/$path'));
        await tester.pumpAndSettle();
        final label = '${path[0].toUpperCase()}${path.substring(1)}';
        assertSelected('/$path', label);
        expect(find.byTooltip('Refresh GitHub data'), findsNothing);
        expect(find.text('Share GitHub profile'), findsNothing);
        if (path == 'profile') {
          expect(find.text('No connected GitHub account'), findsOneWidget);
          expect(find.text('0 unlocked'), findsNothing);
        }
        if (path != 'progress') {
          expect(
            find.text('GitHub is disabled in local preview.'),
            findsOneWidget,
          );
        }
        expect(
          find.widgetWithText(FilledButton, 'Connect GitHub'),
          findsNothing,
        );
        if (path == 'contributions') {
          expect(find.text('View daily counts'), findsNothing);
        }
        if (path == 'activity') {
          final end = find.text('End of sample feed', skipOffstage: false);
          if (MediaQuery.sizeOf(tester.element(tab('/'))).width < 600) {
            expect(end, findsNothing);
          }
          for (final item in [
            'Sample feed',
            'PR Opened',
            'End of sample feed',
          ]) {
            await revealActivityText(tester, item);
            expectReadableActivityText(tester, item);
          }
        }
      }

      final settings = find.text('Settings');
      await tester.ensureVisible(settings);
      await tester.tap(settings);
      await tester.pumpAndSettle();
      assertSelected('/profile', 'Profile');
      expect(
        tester
            .getSemantics(tab('/'))
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isFalse,
      );

      final appearance = find.byType(PopupMenuButton<ThemeMode>);
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.ensureVisible(appearance);
        await tester.tap(appearance);
        await tester.pumpAndSettle();
        final label = mode == ThemeMode.light ? 'Light' : 'Dark';
        await tester.tap(find.widgetWithText(PopupMenuItem<ThemeMode>, label));
        await tester.pumpAndSettle();
        final brightness = Theme.of(tester.element(find.byType(MainShell)))
            .brightness;
        expect(
          brightness,
          mode == ThemeMode.light ? Brightness.light : Brightness.dark,
        );
        expect(await ThemePreference.getThemeMode(), mode);
        assertSelected('/profile', 'Profile');
      }

      const expectedRevision = String.fromEnvironment(
        'OSCC_EXPECTED_REVIEW_REVISION',
      );
      const expectedVersion = String.fromEnvironment(
        'OSCC_EXPECTED_REVIEW_VERSION',
      );
      final copy = find.widgetWithText(
        OutlinedButton,
        'Copy build fingerprint',
      );
      if (expectedRevision.isEmpty) {
        expect(
          find.textContaining('This build has no source stamp'),
          findsOneWidget,
        );
        expect(copy, findsNothing);
      } else {
        expect(expectedRevision, matches(RegExp(r'^[0-9a-f]{40}$')));
        expect(find.text('Version · $expectedVersion'), findsOneWidget);
        final showcase = tester.widget<SelectableText>(
          find.byType(SelectableText),
        );
        expect(showcase.data, expectedRevision);
        await tester.ensureVisible(copy);
        await tester.pumpAndSettle();
        expect(copy.hitTestable(), findsOneWidget);
        final focus = Focus.of(
          tester.element(find.text('Copy build fingerprint')),
        );
        focus.requestFocus();
        await tester.pump();
        expect(focus.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(focus.hasPrimaryFocus, isTrue);
        expect(find.text('Build fingerprint copied.'), findsOneWidget);
        await expectClipboardText(
          tester,
          'Open Source Developer Command Center | version $expectedVersion | Git $expectedRevision',
        );
      }

      if (_verifyNativeRotation) {
        const railPaths = <String, String>{
          '/': 'Home',
          '/activity': 'Activity',
          '/contributions': 'Contributions',
          '/progress': 'Progress',
          '/profile': 'Profile',
        };
        void checkTabs(String selected, {required bool rail}) {
          final home = tester.getRect(tab('/'));
          final activity = tester.getRect(tab('/activity'));
          if (rail) {
            expect(activity.left, closeTo(home.left, 1));
            expect(activity.top, greaterThan(home.top));
          } else {
            expect(activity.top, closeTo(home.top, 1));
            expect(activity.left, greaterThan(home.left));
          }
          for (final MapEntry(key: path, value: label) in railPaths.entries) {
            final target = tab(path);
            final data = tester.getSemantics(target).getSemanticsData();
            expect(data.role, SemanticsRole.tab);
            expect(data.label, label);
            expect(data.hasAction(SemanticsAction.tap), isTrue);
            expect(
              data.flagsCollection.isSelected,
              selected == path ? Tristate.isTrue : Tristate.isFalse,
            );
            expect(target.hitTestable(), findsOneWidget);
            expect(
              tester.getSize(target).shortestSide,
              greaterThanOrEqualTo(48),
            );
          }
        }

        await _waitForNativeRotation(
          tester,
          request: 'standard-portrait',
          orientation: Orientation.portrait,
          width: 880 / 2.25,
        );
        expect(find.byType(SettingsPage), findsOneWidget);
        checkTabs('/profile', rail: false);
        await _waitForNativeRotation(
          tester,
          request: 'standard-landscape',
          orientation: Orientation.landscape,
          width: 1920 / 2.25,
        );
        expect(find.byType(SettingsPage), findsOneWidget);
        expect(await ThemePreference.getThemeMode(), ThemeMode.dark);
        checkTabs('/profile', rail: true);

        await tester.tap(tab('/activity'));
        await tester.pumpAndSettle();
        checkTabs('/activity', rail: true);
        await revealActivityText(tester, 'End of sample feed');
        await _waitForNativeRotation(
          tester,
          request: 'return-portrait',
          orientation: Orientation.portrait,
          width: 880 / 2.25,
        );
        expect(find.byType(ActivityPage), findsOneWidget);
        checkTabs('/activity', rail: false);
        // The landscape journey ended at the lazy feed footer; its heading
        // need not still be mounted when the handset returns to portrait.
        await revealActivityText(tester, 'Sample feed');
        expect(find.text('Sample feed').hitTestable(), findsOneWidget);
        await _waitForNativeRotation(
          tester,
          request: 'restore-compact',
          orientation: Orientation.portrait,
          width: _expectedWidth,
        );
        checkTabs('/activity', rail: false);
      }

      await tester.tap(tab('/profile'));
      await tester.pumpAndSettle();
      final signOut = find.text('Sign Out');
      await tester.ensureVisible(signOut);
      await tester.tap(signOut);
      await tester.pumpAndSettle();
      expect(preview, findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
  testWidgets(
    'System follows Android day/night mode and restores from preferences',
    (tester) async {
      await exerciseSystemTheme(
        tester,
        launch: entry.main,
        setPlatformTheme: (step) async {
          debugPrint('OSCC theme request: ${step.marker}');
          for (var i = 0; i < 120; i++) {
            await tester.pump(const Duration(milliseconds: 100));
            if (tester.platformDispatcher.platformBrightness ==
                step.brightness) {
              await tester.pumpAndSettle();
              debugPrint(
                'OSCC confirmed native theme ${step.marker}: '
                '${step.brightness.name}.',
              );
              return;
            }
          }
          fail(
            'Android did not report ${step.brightness.name} for ${step.marker}.',
          );
        },
      );
    },
    skip: !const bool.fromEnvironment('OSCC_VERIFY_SYSTEM_THEME'),
  );

  testWidgets(
    'password reset waits for the fake provider and keeps a newer sign-in',
    (tester) async {
      await exercisePasswordReset(tester);
    },
  );

  testWidgets(
    'Profile device-code controls are reachable and copy the synthetic code',
    (tester) async {
      await exerciseGithubAuthorizationPrompt(tester);
    },
  );

  testWidgets(
    'stored account recovers offline and disconnect isolates the next account',
    (tester) async {
      await exerciseOfflineAccount(tester);
    },
  );

  testWidgets(
    'sign-out waits, retries and returns to Login after tab changes',
    (tester) async {
      await exerciseSignOut(tester);
    },
  );

  testWidgets(
    'Progress rolls saved quests into Monday and copies current values to Android',
    (tester) async {
      await exerciseProgressShare(tester);
    },
  );
  testWidgets(
    'Home separates today’s saved calendar from dated public activity',
    (tester) async {
      await exerciseHomeToday(tester);
    },
  );
  testWidgets(
    'Home daily quests explain missing activity and change at local midnight',
    (tester) async {
      await exerciseHomeDailyQuest(tester);
    },
  );
  testWidgets(
    'Activity filters loaded dates offline and remembers only the main event type',
    (tester) async {
      await exerciseActivityTypePreference(
        tester,
        nativeActivityKeyboard: _verifyActivityKeyboard,
        nativeClipboard: true,
      );
    },
  );
  testWidgets(
    'Contributions compares two seven-day windows and explains missing saved observations',
    (tester) async {
      await exerciseContributionComparison(tester);
    },
  );
  testWidgets(
    'Profile summarizes only its own calendar and opens Contributions offline',
    (tester) async {
      await exerciseProfileContributionSummary(tester);
    },
  );
  testWidgets(
    'Home streak counts only recorded dates and rolls over from saved data',
    (tester) async {
      await exerciseHomeStreak(tester);
    },
  );
  testWidgets(
    'Progress shows weekly consistency only for a complete observed calendar',
    (tester) async {
      await exerciseProgressConsistency(tester);
    },
  );
  testWidgets(
    'Progress shows the saved and refreshed XP milestone path offline',
    (tester) async {
      await exerciseProgressMilestones(tester);
    },
  );
  testWidgets(
    'Home opens scoped Activity from zero and unreported workload rows offline',
    (tester) async {
      await exerciseWorkloadCoverage(tester);
    },
  );
  testWidgets(
    'Profile explains independent GitHub sources during offline partial sync',
    (tester) async {
      await exerciseProfileGithubSources(tester);
    },
  );
  testWidgets(
    'Contributions jumps to the strongest reported day in the selected period offline',
    (tester) async {
      await exerciseContributionPeakDay(tester);
    },
  );
  testWidgets(
    'Progress honors legacy weekly completions once and earns again on local Monday',
    (tester) async {
      await exerciseWeeklyQuestRollover(tester);
    },
  );
  testWidgets(
    'Progress explains saved, missing and newly loaded weekly evidence offline',
    (tester) async {
      await exerciseWeeklyQuestEvidence(tester);
    },
  );
  testWidgets(
    'Profile opens, filters and returns to its own loaded GitHub repositories offline',
    (tester) async {
      await exerciseProfileRepositories(tester);
    },
  );
  testWidgets(
    'Settings opts into saved foreground achievement notices without replay',
    (tester) async {
      await exerciseAchievementNotices(tester);
    },
  );
  testWidgets(
    'Contributions inspects any selected-period date and focuses its offline heatmap cell',
    (tester) async {
      await exerciseContributionDayInspector(tester);
    },
  );
  testWidgets(
    'Contributions daily counts redacts a detached account without leaving the route',
    (tester) async {
      await exerciseDailyCountsAccountScope(tester);
    },
  );
  testWidgets(
    'Profile rejects an outdated disconnect and preserves the replacement account',
    (tester) async {
      await exerciseDisconnectConfirmationScope(tester);
    },
  );
  testWidgets(
    'Settings cannot erase progression from an obsolete reset confirmation',
    (tester) async {
      await exerciseProgressionResetScope(tester);
    },
  );
  testWidgets(
    'Activity details stays redacted after the same accounts reconnect',
    (tester) async {
      await exerciseActivityDetailsScope(tester);
    },
  );
}
