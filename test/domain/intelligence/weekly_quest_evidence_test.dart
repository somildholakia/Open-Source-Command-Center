import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/domain.dart';

void main() {
  final now = DateTime(2026, 7, 8, 12);
  DeveloperActivity event(
    String id,
    DeveloperActivityType type,
    DateTime time, {
    bool reported = true,
  }) => DeveloperActivity(
    id: id,
    type: type,
    repository: 'fixture/project',
    title: id,
    timestamp: time,
    timestampReported: reported,
  );
  final events = [
    event(
      'opened',
      DeveloperActivityType.pullRequestOpened,
      DateTime(2026, 7, 6, 13),
    ),
    event('star', DeveloperActivityType.starred, DateTime(2026, 7, 7, 11)),
    event(
      'future',
      DeveloperActivityType.issueClosed,
      DateTime(2026, 7, 8, 15),
    ),
    event(
      'unknown',
      DeveloperActivityType.issueClosed,
      DateTime(2026, 7, 6),
      reported: false,
    ),
    event('prior', DeveloperActivityType.issueClosed, DateTime(2026, 7, 5)),
  ];
  QuestProgress quest(DeveloperIntelligence result, String id) =>
      result.quests.singleWhere((quest) => quest.id == id);

  test(
    'week evidence matches the same local query and includes explicit zero',
    () {
      final result = DeveloperIntelligenceEngine.compute(
        activities: events,
        now: now,
        contributions: ContributionSummary(
          dailyCounts: const {
            '2026-07-05': 9, // Earlier week.
            '2026-07-06': 0, // Reported zero.
            '2026-07-07': 2,
            '2026-07-08': 3, // After the snapshot day.
            '2026-07-09': 8, // Future date.
            '2026-07-32': 9, // Invalid.
          },
          fetchedAt: DateTime(2026, 7, 7, 16),
        ),
      );
      final evidence = result.weeklyQuestEvidence;
      expect(evidence.start, DateTime(2026, 7, 6));
      expect(evidence.end, DateTime(2026, 7, 12));
      expect(evidence.through, DateTime(2026, 7, 8));
      expect(evidence.elapsedDays, 3);
      expect(evidence.reportedCalendarDays, 2);
      expect(evidence.usesCalendarForContributions, isTrue);
      expect(evidence.datedActivityEvents, 2);
      expect(quest(result, 'weekly_contributions').progress, 2);
      expect(quest(result, 'weekly_consistency').progress, 2);
      expect(quest(result, 'weekly_pull_requests').progress, 1);
      expect(quest(result, 'weekly_issues').progress, 0);
    },
  );

  test('a future nonempty calendar is not an observed zero or a fallback', () {
    final result = DeveloperIntelligenceEngine.compute(
      activities: events,
      now: now,
      contributions: ContributionSummary(
        dailyCounts: const {'2026-07-06': 4},
        fetchedAt: DateTime(2026, 7, 8, 13),
      ),
    );
    final evidence = result.weeklyQuestEvidence;
    expect(evidence.usesCalendarForContributions, isTrue);
    expect(evidence.reportedCalendarDays, 0);
    expect(quest(result, 'weekly_contributions').progress, 0);
    expect(quest(result, 'weekly_pull_requests').progress, 1);
  });

  test('absent and empty calendars use the same dated non-star fallback', () {
    for (final calendar in [
      null,
      ContributionSummary(dailyCounts: const {}, fetchedAt: now),
    ]) {
      final result = DeveloperIntelligenceEngine.compute(
        activities: events,
        now: now,
        contributions: calendar,
        progression: const ProgressionRecord(
          completedQuestKeys: {'weekly_issues@weekly:2026-07-06'},
        ),
      );
      final evidence = result.weeklyQuestEvidence;
      expect(evidence.usesCalendarForContributions, isFalse);
      expect(evidence.reportedCalendarDays, 0);
      expect(quest(result, 'weekly_contributions').progress, 1);
      expect(quest(result, 'weekly_consistency').progress, 1);
      expect(quest(result, 'weekly_issues').isCompleted, isTrue);
      expect(result.newlyCompletedQuestKeys, isEmpty);
    }
  });
}
