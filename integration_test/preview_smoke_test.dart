import 'dart:ui' show SemanticsAction, SemanticsRole, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/core/theme/theme_preference.dart';
import 'package:opensource_command_center/main.dart' as entry;

import '../test/support/activity_contrast_test_helpers.dart';
import '../test/support/activity_feed_test_helpers.dart';
import '../test/support/app_lifecycle_cycle.dart';
import '../test/support/offline_account_scenario.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('fresh Android startup and isolated local preview', (
    tester,
  ) async {
    await entry.main();
    await tester.pumpAndSettle();

    final preview = find.text('Preview app (local demo)');
    expect(preview, findsOneWidget);
    if (const bool.fromEnvironment('OSCC_EXPECT_REDUCED_MOTION')) {
      // Read the actual Android preference as seen by the installed app.
      // The emulator is configured by ADB; the Dart flag only requires it.
      expect(MediaQuery.disableAnimationsOf(tester.element(preview)), isTrue);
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
      await simulateForegroundReturn(tester);
      expect(find.text('LOCAL PREVIEW'), findsOneWidget);
      expect(find.byTooltip('Refresh GitHub data'), findsNothing);
      for (final path in ['activity', 'contributions', 'progress', 'profile']) {
        await tester.tap(tab('/$path'));
        await tester.pumpAndSettle();
        final label = '${path[0].toUpperCase()}${path.substring(1)}';
        assertSelected('/$path', label);
        expect(find.byTooltip('Refresh GitHub data'), findsNothing);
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
        if (path == 'activity') {
          final end = find.text('End of sample feed', skipOffstage: false);
          expect(end, findsNothing);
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
        await tester.tap(copy);
        await tester.pumpAndSettle();
        final pasted = await Clipboard.getData(Clipboard.kTextPlain);
        expect(
          pasted?.text,
          'Open Source Developer Command Center | version $expectedVersion | Git $expectedRevision',
        );
        expect(find.text('Build fingerprint copied.'), findsOneWidget);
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
    'stored account recovers offline and disconnect isolates the next account',
    (tester) async {
      await exerciseOfflineAccount(tester);
    },
  );
}
