import 'package:equatable/equatable.dart';

/// Normalized contribution data for the heatmap and summary cards.
///
/// Backed by GitHub's GraphQL contribution calendar (which includes private
/// contributions visible to the authenticated user). Providers without an
/// equivalent capability may return an empty summary rather than inventing
/// data.
class ContributionSummary extends Equatable {
  /// Contribution counts keyed by ISO-8601 date (`yyyy-MM-dd`).
  final Map<String, int> dailyCounts;

  /// When this summary was fetched. Null when not tracked.
  final DateTime? fetchedAt;

  const ContributionSummary({required this.dailyCounts, this.fetchedAt});

  /// Total contributions across all days in the summary.
  int get total {
    var sum = 0;
    for (final entry in dailyCounts.entries) {
      if (!isValidContributionDate(entry.key) || entry.value <= 0) continue;
      sum += entry.value;
    }
    return sum;
  }

  /// Count on [date] (any time of day), or 0 when no data for that date.
  int countForDate(DateTime date) {
    final count = dailyCounts[contributionDateKey(date)];
    return count != null && count > 0 ? count : 0;
  }

  @override
  List<Object?> get props => [dailyCounts, fetchedAt];
}

String contributionDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

bool isValidContributionDate(String key) {
  if (!_calendarKey.hasMatch(key)) return false;
  final year = int.parse(key.substring(0, 4));
  final month = int.parse(key.substring(5, 7));
  final day = int.parse(key.substring(8));
  final date = DateTime.utc(year, month, day);
  return date.year == year && date.month == month && date.day == day;
}

final _calendarKey = RegExp(r'^\d{4}-\d{2}-\d{2}$');
