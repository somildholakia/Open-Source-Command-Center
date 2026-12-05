import '../../../domain/entities/developer_activity.dart';

/// A view of the already loaded feed, independent of the provider's window.
enum ActivityDateFilter {
  all,
  today,
  lastSevenDays,
  unreported;

  bool get followsLocalDay => this == today || this == lastSevenDays;

  bool matches(DeveloperActivity activity, {required DateTime now}) {
    if (this == all) return true;
    if (this == unreported) return !activity.timestampReported;
    if (!activity.timestampReported || activity.timestamp.isAfter(now)) {
      return false;
    }

    final local = now.toLocal();
    // Use civil dates, not a fixed number of hours. A local day can be
    // shorter or longer than 24 hours when daylight saving changes.
    final first = DateTime(
      local.year,
      local.month,
      local.day - (this == today ? 0 : 6),
    );
    return !activity.timestamp.isBefore(first);
  }
}
