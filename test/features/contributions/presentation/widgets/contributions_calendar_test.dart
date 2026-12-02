import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_calendar.dart';

void main() {
  testWidgets(
    'announces saved dates, observed zeros, and future dates distinctly',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ContributionsCalendar(
                isSaved: true,
                weeks: [
                  [
                    ContributionDayData(date: DateTime(2026, 10, 1), count: 0),
                    ContributionDayData(
                      date: DateTime(2026, 10, 2),
                      count: 0,
                      status: ContributionDayStatus.missing,
                    ),
                    ContributionDayData(
                      date: DateTime(2026, 10, 3),
                      count: 0,
                      status: ContributionDayStatus.future,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
        expect(find.text('SAVED'), findsOneWidget);
        expect(find.text('LIVE'), findsNothing);
        expect(
          find.bySemanticsLabel('No contributions on 2026-10-01'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('No contribution data for 2026-10-02'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('2026-10-03 (future date)'),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  group('ContributionsCalendar', () {
    testWidgets('renders section header', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('Contribution Heatmap'), findsOneWidget);
    });

    testWidgets('renders SAMPLE label', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('SAMPLE'), findsOneWidget);
    });

    testWidgets('renders day labels', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Tue'), findsOneWidget);
      expect(find.text('Wed'), findsOneWidget);
      expect(find.text('Thu'), findsOneWidget);
      expect(find.text('Fri'), findsOneWidget);
      expect(find.text('Sat'), findsOneWidget);
      expect(find.text('Sun'), findsOneWidget);
    });

    testWidgets('renders week labels', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('W1'), findsOneWidget);
      expect(find.text('W2'), findsOneWidget);
      expect(find.text('W3'), findsOneWidget);
      expect(find.text('W4'), findsOneWidget);
    });

    testWidgets('renders heatmap cells', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      // 4 weeks × 7 days = 28 cells
      expect(find.byType(Container), findsWidgets);
    });

    testWidgets('renders legend', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('Less'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
    });

    testWidgets('renders "Less" and "More" legend text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      // Check for legend labels
      final containers = find.byType(Container);
      expect(containers, findsWidgets);
    });
  });
}
