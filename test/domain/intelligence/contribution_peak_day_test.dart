import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/domain/intelligence/contribution_peak_day.dart';

void main() {
  final fetched = DateTime(2026, 3, 18, 12);
  final clock = DateTime(2026, 4, 1);
  ContributionPeakDay peak(Map<String, int> counts, ContributionPeriod period) {
    final summary = ContributionSummary(
      dailyCounts: counts,
      fetchedAt: fetched,
    );
    return ContributionPeakDay.inWindow(
      summary,
      ContributionWindow.forSummary(summary, period, now: clock),
    );
  }

  test(
    'uses selected civil dates, clips the snapshot, and picks latest tie',
    () {
      const dates = {
        '2026-01-28': 20,
        '2026-02-04': 20,
        '2026-03-03': 11,
        '2026-03-17': 0,
        '2026-03-18': 4,
        '2026-03-19': 100,
        '2026-02-30': 500,
        '2026-03-01': -3,
        '2020-01-01': 500,
      };
      final year = peak(dates, ContributionPeriod.lastYear);
      final month = peak(dates, ContributionPeriod.thisMonth);
      final week = peak(dates, ContributionPeriod.thisWeek);
      expect(year.date, DateTime(2026, 2, 4));
      expect(year.count, 20);
      expect(year.tiedDays, 2);
      expect(year.reportedDays, 5);
      expect(year.selectedDays, 366);
      expect(month.date, DateTime(2026, 3, 3));
      expect(month.count, 11);
      expect(month.reportedDays, 3);
      expect(month.selectedDays, 18);
      expect(week.date, DateTime(2026, 3, 18));
      expect(week.count, 4);
      expect(week.reportedDays, 2);
      expect(week.selectedDays, 3);
    },
  );

  test('zero-only and unreported have no fake date, count or tie', () {
    final zeros = peak({
      '2026-03-18': 0,
      '2026-03-17': -2,
    }, ContributionPeriod.thisWeek);
    final missing = peak({'2026-03-18': -2}, ContributionPeriod.thisWeek);
    expect(zeros.date, isNull);
    expect(zeros.count, isNull);
    expect(zeros.tiedDays, 0);
    expect(zeros.reportedDays, 1);
    expect(missing.date, isNull);
    expect(missing.count, isNull);
    expect(missing.tiedDays, 0);
    expect(missing.reportedDays, 0);
  });
}
