import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opensource_command_center/features/activity/presentation/widgets/activity_header.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_type_badge.dart';

void main() {
  group('ActivityHeader', () {
    testWidgets('renders title text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ActivityHeader())),
      );

      expect(find.text('Activity Timeline'), findsOneWidget);
    });

    testWidgets('renders description text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ActivityHeader())),
      );

      expect(
        find.text('Chronological feed of your open-source contributions'),
        findsOneWidget,
      );
    });

    testWidgets('discloses the sample feed and omits nonfunctional filters', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ActivityHeader())),
      );

      expect(find.text('Sample feed'), findsOneWidget);
      expect(find.text('Synced feed'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('reviewable filters are accessible and selectable', (
      tester,
    ) async {
      ActivityFilter? selection;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityHeader(
              source: ActivityFeedSource.saved,
              onChanged: (filter) => selection = filter,
            ),
          ),
        ),
      );

      expect(find.text('All'), findsOneWidget);
      expect(find.text('PRs'), findsOneWidget);
      expect(find.text('Issues'), findsOneWidget);
      expect(find.text('Commits'), findsOneWidget);
      expect(find.text('Reviews'), findsOneWidget);
      expect(find.text('Saved feed'), findsOneWidget);
      final all = find.widgetWithText(ChoiceChip, 'All');
      expect(tester.widget<ChoiceChip>(all).selected, isTrue);
      expect(tester.getSize(all).height, greaterThanOrEqualTo(48));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Issues'));
      expect(selection, ActivityFilter.issues);
    });
  });
}
