import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_timeline.dart';

/// Useful for filter assertions: an off-screen card may not be mounted, which
/// is distinct from it not belonging to the current filtered data.
Iterable<String> loadedActivityTitles() => find
    .descendant(
      of: find.byKey(const ValueKey('activity-feed-viewport')),
      matching: find.byType(ActivityTimeline, skipOffstage: false),
      skipOffstage: false,
    )
    .evaluate()
    .expand((element) {
      final timeline = element.widget as ActivityTimeline;
      return timeline.isSample
          ? const <String>[]
          : timeline.items.map((item) => item.title);
    });

Finder activityFeedScrollable() => find
    .descendant(
      of: find.byKey(const ValueKey('activity-feed-viewport')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> returnToActivityControls(WidgetTester tester) async {
  final position = tester
      .state<ScrollableState>(activityFeedScrollable())
      .position;
  position.jumpTo(position.minScrollExtent);
  await tester.pumpAndSettle();
}

/// Scrolls through the actual feed instead of assuming cards are built.
Future<void> revealActivityText(WidgetTester tester, String text) async {
  final target = find.text(text);
  if (target.evaluate().isEmpty) {
    final viewport = activityFeedScrollable();
    final position = tester.state<ScrollableState>(viewport).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pump();
    await tester.scrollUntilVisible(target, 300, scrollable: viewport);
  } else {
    await tester.ensureVisible(target.first);
  }
  await tester.pumpAndSettle();
}
