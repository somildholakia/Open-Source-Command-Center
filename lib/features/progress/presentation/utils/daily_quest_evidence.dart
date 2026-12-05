import '../../../../domain/domain.dart';

/// A saved calendar can contain later dates without observing today.
bool dailyQuestCalendarReportsToday(
  ContributionSummary? calendar,
  DateTime? now,
) {
  if (calendar == null || now == null) return false;
  final fetched = calendar.fetchedAt;
  final today = contributionDateKey(now.toLocal());
  return fetched != null &&
      !fetched.isAfter(now) &&
      contributionDateKey(fetched.toLocal()) == today &&
      (calendar.dailyCounts[today] ?? -1) >= 0;
}
