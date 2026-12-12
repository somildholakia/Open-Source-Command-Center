import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opensource_command_center/core/theme/app_theme.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_overview.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_stat_card.dart';

import '../../../../support/text_contrast_test_helpers.dart';

void main() {
  group('ContributionsOverview', () {
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      testWidgets('readable painted statistics in ${theme.brightness}', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: SingleChildScrollView(child: ContributionsOverview()),
            ),
          ),
        );
        final cards = find.byType(ContributionStatCard);
        expect(cards, findsNWidgets(4));
        for (var index = 0; index < 4; index++) {
          final card = cards.at(index);
          final data = tester.widget<ContributionStatCard>(card);
          for (final text in [data.value, data.subtext]) {
            final target = find.descendant(of: card, matching: find.text(text));
            await tester.ensureVisible(target);
            await tester.pumpAndSettle();
            expectReadableText(tester, target);
          }
        }
      });
    }

    testWidgets('compact statistics resize for large text without clipping', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: ContributionsOverview()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Issues Resolved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders overview header', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsOverview())),
      );

      expect(find.text('Overview'), findsOneWidget);
    });

    testWidgets('renders SAMPLE DATA label', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsOverview())),
      );

      expect(find.text('SAMPLE DATA'), findsOneWidget);
    });

    testWidgets('renders stat cards', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsOverview())),
      );

      expect(find.text('Pull Requests'), findsOneWidget);
      expect(find.text('Issues Resolved'), findsOneWidget);
      expect(find.text('Commits'), findsOneWidget);
      expect(find.text('Reviews'), findsOneWidget);
    });

    testWidgets('renders stat values', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsOverview())),
      );

      expect(find.text('12'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('47'), findsOneWidget);
      expect(find.text('19'), findsOneWidget);
    });

    testWidgets('renders heatmap', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsOverview())),
      );

      expect(find.text('Contribution Heatmap'), findsOneWidget);
    });

    testWidgets('renders subtext indicators', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsOverview())),
      );

      // Subtext values like "+3", "+1", "+12", "+5"
      expect(find.text('+3'), findsOneWidget);
      expect(find.text('+12'), findsOneWidget);
    });
  });
}
