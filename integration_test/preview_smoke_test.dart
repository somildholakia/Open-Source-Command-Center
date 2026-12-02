import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/main.dart' as entry;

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
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('LOCAL PREVIEW'), findsOneWidget);

    for (final tab in ['Activity', 'Contributions', 'Progress', 'Profile']) {
      final target = find.descendant(
        of: find.byType(MainShell),
        matching: find.text(tab),
      );
      await tester.tap(target.last);
      await tester.pumpAndSettle();
      if (tab != 'Progress') {
        expect(
          find.text('GitHub is disabled in local preview.'),
          findsOneWidget,
        );
      }
      expect(find.widgetWithText(FilledButton, 'Connect GitHub'), findsNothing);
    }

    final signOut = find.text('Sign Out');
    await tester.ensureVisible(signOut);
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(preview, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'stored account recovers offline and disconnect isolates the next account',
    (tester) async {
      await exerciseOfflineAccount(tester);
    },
  );
}
