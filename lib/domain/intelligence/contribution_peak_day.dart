import '../entities/contribution_summary.dart';
import '../entities/contribution_period.dart';

/// The strongest observed date in one selected contribution window.
/// Missing dates do not count as zero and cannot participate in a tie.
class ContributionPeakDay {
  const ContributionPeakDay._({
    required this.date,
    required this.count,
    required this.tiedDays,
    required this.reportedDays,
    required this.selectedDays,
  });

  factory ContributionPeakDay.inWindow(
    ContributionSummary summary,
    ContributionWindow window,
  ) {
    DateTime? latestPeak;
    var highest = 0;
    var tied = 0;
    var reported = 0;
    var selected = 0;
    for (
      var day = window.start;
      !day.isAfter(window.end);
      day = ContributionWindow.shiftDay(day, 1)
    ) {
      selected++;
      final count = summary.dailyCounts[contributionDateKey(day)];
      if (count == null || count < 0) continue;
      reported++;
      if (count == 0 || count < highest) continue;
      tied = count > highest ? 1 : tied + 1;
      highest = count;
      latestPeak = day;
    }
    return ContributionPeakDay._(
      date: latestPeak,
      count: latestPeak == null ? null : highest,
      tiedDays: tied,
      reportedDays: reported,
      selectedDays: selected,
    );
  }

  /// Latest date tied for the greatest strictly positive reported count.
  final DateTime? date;
  final int? count;
  final int tiedDays;
  final int reportedDays;
  final int selectedDays;
}
