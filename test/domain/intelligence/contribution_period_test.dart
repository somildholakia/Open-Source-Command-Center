import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_calendar.dart';

void main() {
  test(
    'saved dates anchor week and month to the snapshot rather than today',
    () {
      final source = ContributionSummary(
        fetchedAt: DateTime(2026, 3, 10, 14),
        dailyCounts: const {
          '2025-03-09': 200,
          '2025-03-10': 1,
          '2026-03-02': 5,
          '2026-03-08': 8,
          '2026-03-09': 0,
          '2026-03-10': 3,
          '2026-03-11': 100,
          '2026-02-30': 300,
        },
      );
      ContributionWindow window(ContributionPeriod period) =>
          ContributionWindow.forSummary(
            source,
            period,
            now: DateTime(2026, 4, 19),
          );

      final week = window(ContributionPeriod.thisWeek);
      expect(week.start, DateTime(2026, 3, 9));
      expect(week.end, DateTime(2026, 3, 10));
      expect(week.filter(source).dailyCounts, {
        '2026-03-09': 0,
        '2026-03-10': 3,
      });
      expect(week.weekStarts(), [DateTime(2026, 3, 9)]);

      final month = window(ContributionPeriod.thisMonth);
      expect(month.start, DateTime(2026, 3, 1));
      expect(month.filter(source).total, 16);
      expect(month.weekStarts(), [
        DateTime(2026, 2, 23),
        DateTime(2026, 3, 2),
        DateTime(2026, 3, 9),
      ]);

      final year = window(ContributionPeriod.lastYear);
      expect(year.start, DateTime(2025, 3, 10));
      expect(year.filter(source).total, 17);
      expect(year.weekStarts().length, inInclusiveRange(53, 54));
    },
  );

  test('future snapshot timestamps cannot expand the current range', () {
    final source = ContributionSummary(
      dailyCounts: const {'2024-02-29': 0, '2024-03-01': 5},
      fetchedAt: DateTime(2030),
    );
    final year = ContributionWindow.forSummary(
      source,
      ContributionPeriod.lastYear,
      now: DateTime(2024, 2, 29),
    );
    expect(year.end, DateTime(2024, 2, 29));
    expect(year.start, DateTime(2023, 2, 28));
    expect(year.filter(source).dailyCounts, {'2024-02-29': 0});
  });

  test('month boundaries do not assert zero for adjacent calendar days', () {
    final source = ContributionSummary(
      dailyCounts: const {'2026-02-28': 9, '2026-03-01': 0},
      fetchedAt: DateTime(2026, 3, 2),
    );
    final window = ContributionWindow.forSummary(
      source,
      ContributionPeriod.thisMonth,
      now: DateTime(2026, 3, 3),
    );
    final weeks = ContributionDayData.weeksForWindow(
      source,
      window,
      window.weekStarts(),
    );
    expect(weeks.first[5].status, ContributionDayStatus.outsidePeriod);
    expect(weeks.first[5].count, 0);
    expect(weeks.first.last.status, ContributionDayStatus.observed);
    expect(weeks.last.first.status, ContributionDayStatus.missing);
    expect(weeks.last[1].status, ContributionDayStatus.outsidePeriod);
  });
}
