import '../entities/contribution_summary.dart';

/// Two complete seven-day periods in the provider's daily calendar.
/// Unknown days are not zero, and the partial snapshot day is never counted.
class ContributionTrend {
  const ContributionTrend._(
    this.start,
    this.middle,
    this.end,
    this.previous,
    this.recent,
  );

  final DateTime start;
  final DateTime middle;
  final DateTime end;
  final int previous;
  final int recent;
  int get delta => recent - previous;

  static ContributionTrend? from(
    ContributionSummary summary, {
    DateTime? now,
  }) => ContributionTrendBreakdown.from(summary, now: now).comparison;
}

/// The actual dates and observations behind the complete-week comparison.
/// Incomplete windows retain their coverage but never have a numeric total
/// eligible for comparison.
class ContributionTrendBreakdown {
  const ContributionTrendBreakdown._(this.previous, this.recent);

  factory ContributionTrendBreakdown.from(
    ContributionSummary summary, {
    DateTime? now,
  }) {
    final clock = (now ?? DateTime.now()).toLocal();
    final snapshot = summary.fetchedAt?.toLocal();
    final asOf = snapshot != null && snapshot.isBefore(clock)
        ? snapshot
        : clock;
    // Construct civil dates rather than subtracting 24h across DST changes.
    DateTime dayAt(int offset) =>
        DateTime(asOf.year, asOf.month, asOf.day + offset);

    ({DateTime date, int? count}) observation(DateTime date) =>
        (date: date, count: _observedCount(summary, date));

    ContributionTrendWindow weekAt(int start) => ContributionTrendWindow._([
      for (var offset = start; offset < start + 7; offset++)
        observation(dayAt(offset)),
    ]);

    return ContributionTrendBreakdown._(weekAt(-14), weekAt(-7));
  }

  final ContributionTrendWindow previous;
  final ContributionTrendWindow recent;

  int get recordedDays => previous.recordedDays + recent.recordedDays;

  ContributionTrend? get comparison {
    final earlier = previous.total;
    final later = recent.total;
    if (earlier == null || later == null) return null;
    return ContributionTrend._(
      previous.start,
      recent.start,
      recent.end,
      earlier,
      later,
    );
  }

  static int? _observedCount(ContributionSummary summary, DateTime day) {
    final count = summary.dailyCounts[contributionDateKey(day)];
    return count != null && count >= 0 ? count : null;
  }
}

class ContributionTrendWindow {
  ContributionTrendWindow._(List<({DateTime date, int? count})> days)
    : days = List.unmodifiable(days);

  final List<({DateTime date, int? count})> days;
  DateTime get start => days.first.date;
  DateTime get end => days.last.date;
  int get recordedDays => days.where((day) => day.count != null).length;

  /// Days with at least one explicit contribution; missing is not zero.
  int get activeDays => days.where((day) => (day.count ?? 0) > 0).length;

  /// Recorded frequency, available only when all seven days were observed.
  int? get consistencyPercent => recordedDays == days.length
      ? (100 * activeDays / days.length).round()
      : null;

  int? get total {
    var sum = 0;
    for (final day in days) {
      final count = day.count;
      if (count == null) return null;
      sum += count;
    }
    return sum;
  }
}
