import 'dart:math' as math;

import 'contribution_summary.dart';

enum ContributionPeriod { lastYear, thisWeek, thisMonth }

/// An inclusive civil-date range for the currently available GitHub calendar.
class ContributionWindow {
  const ContributionWindow._(this.start, this.end);

  final DateTime start;
  final DateTime end;

  factory ContributionWindow.forSummary(
    ContributionSummary summary,
    ContributionPeriod period, {
    DateTime? now,
  }) {
    final clock = (now ?? DateTime.now()).toLocal();
    final synced = summary.fetchedAt?.toLocal();
    final available = synced != null && synced.isBefore(clock) ? synced : clock;
    final end = DateTime(available.year, available.month, available.day);
    final start = switch (period) {
      ContributionPeriod.lastYear => DateTime(
        end.year - 1,
        end.month,
        math.min(end.day, DateTime(end.year - 1, end.month + 1, 0).day),
      ),
      ContributionPeriod.thisWeek => mondayOf(end),
      ContributionPeriod.thisMonth => DateTime(end.year, end.month),
    };
    return ContributionWindow._(start, end);
  }

  /// Observations outside the selected range, malformed dates and missing
  /// values never contribute to totals. A recorded zero is preserved.
  ContributionSummary filter(ContributionSummary summary) {
    final from = contributionDateKey(start);
    final until = contributionDateKey(end);
    return ContributionSummary(
      dailyCounts: {
        for (final entry in summary.dailyCounts.entries)
          if (isValidContributionDate(entry.key) &&
              entry.key.compareTo(from) >= 0 &&
              entry.key.compareTo(until) <= 0 &&
              entry.value >= 0)
            entry.key: entry.value,
      },
      fetchedAt: summary.fetchedAt,
    );
  }

  List<DateTime> weekStarts() {
    final starts = <DateTime>[];
    final first = mondayOf(start);
    // Move by calendar days rather than 24-hour instants across DST.
    for (var day = first; !day.isAfter(end); day = shiftDay(day, 7)) {
      starts.add(day);
    }
    return starts;
  }

  static DateTime shiftDay(DateTime date, int offset) =>
      DateTime(date.year, date.month, date.day + offset);

  static DateTime mondayOf(DateTime date) =>
      shiftDay(date, DateTime.monday - date.weekday);
}
