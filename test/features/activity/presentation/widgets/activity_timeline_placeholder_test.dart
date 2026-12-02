import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_item.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_timeline_placeholder.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_type_badge.dart';

import '../../../../support/activity_feed_test_helpers.dart';

const sampleScreen = MaterialApp(
  home: Scaffold(
    body: CustomScrollView(
      key: ValueKey('activity-feed-viewport'),
      slivers: [ActivityTimelinePlaceholder()],
    ),
  ),
);

void main() {
  group('ActivityTimelinePlaceholder', () {
    final sample = ActivityTimelinePlaceholder.sampleActivities;

    testWidgets('lazily mounts the ten sample cards at 320dp and 200% text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(sampleScreen);

      expect(sample, hasLength(10));
      final first = find.byType(ActivityItem).first;
      expect(
        find.byType(ActivityItem, skipOffstage: false).evaluate().length,
        inInclusiveRange(1, 9),
      );
      expect(tester.widget<ActivityItem>(first).isFirst, isTrue);
      expect(find.text(sample.last.title, skipOffstage: false), findsNothing);
      await revealActivityText(tester, sample.last.title);
      expect(find.text(sample.last.title).hitTestable(), findsOneWidget);
      final last = find.ancestor(
        of: find.text(sample.last.title),
        matching: find.byType(ActivityItem),
      );
      expect(tester.widget<ActivityItem>(last).isLast, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the sample-specific footer only at the end', (
      tester,
    ) async {
      await tester.pumpWidget(sampleScreen);
      final footer = find.text('End of sample feed', skipOffstage: false);
      expect(footer, findsNothing);
      await revealActivityText(tester, 'End of sample feed');
      expect(footer.hitTestable(), findsOneWidget);
      expect(find.text('End of loaded activities'), findsNothing);
    });

    testWidgets('keeps the original activity types and renders a later type', (
      tester,
    ) async {
      await tester.pumpWidget(sampleScreen);
      expect(sample.map((item) => item.type.label), [
        'PR Merged',
        'Review Request',
        'Commit',
        'PR Reviewed',
        'Issue Comment',
        'PR Opened',
        'Issue Opened',
        'Mention',
        'Issue Closed',
        'PR Closed',
      ]);
      await revealActivityText(tester, 'Mention');
      expect(find.text('Mention').hitTestable(), findsOneWidget);
    });

    testWidgets('renders activity titles', (tester) async {
      await tester.pumpWidget(sampleScreen);
      for (final text in [
        'Add responsive dashboard layout',
        'feat: add activity timeline component',
      ]) {
        await revealActivityText(tester, text);
        expect(find.text(text).hitTestable(), findsOneWidget);
      }
    });

    testWidgets('renders repository names', (tester) async {
      await tester.pumpWidget(sampleScreen);
      for (final text in [
        'flutter/flutter',
        'firebase/flutterfire',
        'developer/command-center',
      ]) {
        await revealActivityText(tester, text);
        expect(find.text(text).hitTestable(), findsOneWidget);
      }
    });

    testWidgets('renders "2 hours ago" timestamp', (tester) async {
      await tester.pumpWidget(sampleScreen);
      expect(find.text('2 hours ago').hitTestable(), findsOneWidget);
    });

    testWidgets('renders "Yesterday" timestamps when scrolled into view', (
      tester,
    ) async {
      await tester.pumpWidget(sampleScreen);
      expect(
        sample.where((item) => item.timestamp == 'Yesterday'),
        hasLength(2),
      );
      await revealActivityText(
        tester,
        sample.firstWhere((item) => item.timestamp == 'Yesterday').title,
      );
      expect(find.text('Yesterday').hitTestable(), findsWidgets);
    });

    testWidgets('renders older timestamps when scrolled into view', (
      tester,
    ) async {
      await tester.pumpWidget(sampleScreen);
      expect(
        sample.where((item) => item.timestamp == '2 days ago'),
        hasLength(2),
      );
      await revealActivityText(
        tester,
        sample.firstWhere((item) => item.timestamp == '2 days ago').title,
      );
      expect(find.text('2 days ago').hitTestable(), findsWidgets);
    });
  });
}
