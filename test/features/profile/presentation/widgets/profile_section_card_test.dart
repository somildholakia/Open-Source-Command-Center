import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/core/theme/app_theme.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_section_card.dart';

void main() {
  group('ProfileSectionCard', () {
    testWidgets('renders icon, title, subtitle, and actionable chevron', (
      WidgetTester tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: ProfileSectionCard(
            onTap: () => taps++,
            icon: Icons.link_rounded,
            title: 'Connected Accounts',
            subtitle: 'No accounts connected',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Connected Accounts'), findsOneWidget);
      expect(find.text('No accounts connected'), findsOneWidget);
      expect(find.byIcon(Icons.link_rounded), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      await tester.tap(find.text('Connected Accounts'));
      expect(taps, 1);
    });

    testWidgets('informational card has no phantom tap or chevron', (
      WidgetTester tester,
    ) async {
      // A card with no action should not look or announce that it opens more.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const ProfileSectionCard(
            icon: Icons.settings_rounded,
            title: 'Settings',
            subtitle: 'Preferences and configuration',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      expect(tester.widget<InkWell>(find.byType(InkWell)).onTap, isNull);

      await tester.tap(find.text('Settings'));
      await tester.pump();

      // Still on the same page — no navigation occurred.
      expect(find.text('Settings'), findsOneWidget);
    });
  });
}
