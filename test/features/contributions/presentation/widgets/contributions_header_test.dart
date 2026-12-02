import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/domain.dart';

import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_header.dart';

void main() {
  group('ContributionsHeader', () {
    testWidgets('renders title text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsHeader())),
      );

      expect(find.text('Contribution Analytics'), findsOneWidget);
    });

    testWidgets('renders description', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsHeader())),
      );

      expect(
        find.text('Track your open-source contribution patterns and trends'),
        findsOneWidget,
      );
    });

    testWidgets('renders ANALYTICS badge', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsHeader())),
      );

      expect(find.text('ANALYTICS'), findsOneWidget);
    });

    testWidgets('renders SAMPLE DATA label', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsHeader())),
      );

      expect(find.text('SAMPLE DATA'), findsOneWidget);
    });

    testWidgets('does not offer fake filters in preview', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ContributionsHeader(onPeriodChanged: (_) {})),
        ),
      );
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('connected filter selection calls back and is reflected', (
      tester,
    ) async {
      var selected = ContributionPeriod.lastYear;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ContributionsHeader(
                isSample: false,
                period: selected,
                onPeriodChanged: (period) => setState(() => selected = period),
              ),
            ),
          ),
        ),
      );
      final year = find.widgetWithText(ChoiceChip, 'Last 12 Months');
      final month = find.widgetWithText(ChoiceChip, 'This Month');
      expect(tester.widget<ChoiceChip>(year).selected, isTrue);
      await tester.tap(month);
      await tester.pumpAndSettle();
      expect(selected, ContributionPeriod.thisMonth);
      expect(tester.widget<ChoiceChip>(month).selected, isTrue);
      expect(tester.widget<ChoiceChip>(year).selected, isFalse);
    });
  });
}
