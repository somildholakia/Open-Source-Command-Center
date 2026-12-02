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

  static ContributionTrend? from(ContributionSummary summary, {DateTime? now}) {
    final clock = (now ?? DateTime.now()).toLocal();
    final snapshot = summary.fetchedAt?.toLocal();
    final asOf = snapshot != null && snapshot.isBefore(clock)
        ? snapshot
        : clock;
    // Construct civil dates instead of subtracting 24-hour durations across DST.
    DateTime dayAt(int offset) =>
        DateTime(asOf.year, asOf.month, asOf.day + offset);
    var recent = 0;
    var previous = 0;
    for (var offset = -14; offset < 0; offset++) {
      final day = dayAt(offset);
      final key =
          '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
      final count = summary.dailyCounts[key];
      if (count == null || count < 0) return null;
      if (offset < -7) {
        previous += count;
      } else {
        recent += count;
      }
    }
    return ContributionTrend._(
      dayAt(-14),
      dayAt(-7),
      dayAt(-1),
      previous,
      recent,
    );
  }
}
