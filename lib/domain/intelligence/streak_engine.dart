import 'package:equatable/equatable.dart';

import '../entities/contribution_summary.dart';
import '../entities/developer_activity.dart';

/// Streak statistics for a developer's activity days.
class StreakStats extends Equatable {
  /// Consecutive activity days ending today (or yesterday, if today has no
  /// activity yet — the streak is still considered alive until the day ends).
  final int currentStreak;

  /// Longest consecutive run of activity days in the analyzed window.
  final int longestStreak;

  /// Whether the developer has activity on today's date.
  final bool activeToday;

  /// Most recent activity day (local midnight), or null when there is none.
  final DateTime? lastActivityDate;

  /// Number of distinct activity days in the analyzed window.
  final int activeDays;

  const StreakStats({
    this.currentStreak = 0,
    this.longestStreak = 0,
    this.activeToday = false,
    this.lastActivityDate,
    this.activeDays = 0,
  });

  /// Stable, timezone-independent representation of [lastActivityDate].
  String? get lastActivityDayKey =>
      lastActivityDate == null ? null : StreakEngine.dateKey(lastActivityDate!);

  @override
  List<Object?> get props => [
    currentStreak,
    longestStreak,
    activeToday,
    lastActivityDayKey,
    activeDays,
  ];
}

/// Computes streaks from normalized provider data.
///
/// An **activity day** is a calendar day (in the device's local timezone) with
/// at least one meaningful contribution or normalized activity event. App opens
/// never count.
///
/// Timezone rule: contribution calendar dates are already calendar dates in the
/// user's GitHub timezone and are used verbatim; activity event timestamps are
/// UTC and converted to the device's local date.
///
/// This class also owns the intelligence layer's shared calendar helpers
/// ([dateKey], [dateFromKey], [startOfDay], [mondayOf]) so every engine buckets
/// days exactly the same way.
class StreakEngine {
  StreakEngine._();

  /// `yyyy-MM-dd` key for a [DateTime] in its own (local) zone.
  static String dateKey(DateTime date) {
    final local = date.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  /// Parses a `yyyy-MM-dd` key into local midnight, or null when malformed.
  static DateTime? dateFromKey(String key) {
    if (!isValidContributionDate(key)) return null;
    final parts = key.split('-');
    if (parts.length != 3 ||
        parts[0].length != 4 ||
        parts[1].length != 2 ||
        parts[2].length != 2) {
      return null;
    }
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;

    final date = DateTime(year, month, day);
    // DateTime normalizes out-of-range components (e.g. February 30) rather
    // than rejecting them, so verify the round-trip before accepting a key.
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  /// Local midnight of the day [value] falls on.
  static DateTime startOfDay(DateTime value) {
    final local = value.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  /// Local midnight of the Monday that starts [date]'s week.
  static DateTime mondayOf(DateTime date) {
    final local = startOfDay(date);
    return DateTime(local.year, local.month, local.day - (local.weekday - 1));
  }

  /// Local midnight of the day after [date], computed without `Duration`
  /// arithmetic so DST transitions cannot shift the day.
  static DateTime nextDay(DateTime date) {
    final local = startOfDay(date);
    return DateTime(local.year, local.month, local.day + 1);
  }

  /// Union of active date keys from the contribution calendar and the
  /// normalized activity feed.
  ///
  /// The calendar (when available) is the more complete source: it includes
  /// contributions GitHub counts beyond the limited events window.
  static Set<String> activeDateKeys({
    List<DeveloperActivity> activities = const [],
    ContributionSummary? contributions,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final keys = <String>{
      for (final entry in _observedCalendarEntries(contributions, clock))
        if (entry.value > 0) entry.key,
    };
    for (final activity in activities) {
      // Ordering-only fallback dates, future events, and stars cannot earn
      // a dated streak. They can still be visible in the Activity feed.
      if (!activity.timestampReported ||
          activity.timestamp.isAfter(clock) ||
          activity.type == DeveloperActivityType.starred) {
        continue;
      }
      keys.add(dateKey(activity.timestamp));
    }
    return keys;
  }

  /// Whether this calendar carries any genuine observation available at [now],
  /// including a reported zero. Used to distinguish missing data from no run.
  static bool hasCalendarObservations(
    ContributionSummary? contributions, {
    required DateTime now,
  }) => _observedCalendarEntries(contributions, now).isNotEmpty;

  static Iterable<MapEntry<String, int>> _observedCalendarEntries(
    ContributionSummary? contributions,
    DateTime now,
  ) sync* {
    if (contributions == null) return;
    final fetchedAt = contributions.fetchedAt;
    if (fetchedAt != null && fetchedAt.isAfter(now)) return;
    final recordedThrough = dateKey(fetchedAt ?? now);
    for (final entry in contributions.dailyCounts.entries) {
      if (entry.value >= 0 &&
          entry.key.compareTo(recordedThrough) <= 0 &&
          dateFromKey(entry.key) != null) {
        yield entry;
      }
    }
  }

  /// Computes [StreakStats] from already-normalized data.
  ///
  /// [now] is injectable so tests are deterministic.
  static StreakStats compute({
    List<DeveloperActivity> activities = const [],
    ContributionSummary? contributions,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    return fromActiveDateKeys(
      activeDateKeys(
        activities: activities,
        contributions: contributions,
        now: clock,
      ),
      now: clock,
    );
  }

  /// Computes [StreakStats] from a set of active `yyyy-MM-dd` keys.
  static StreakStats fromActiveDateKeys(
    Set<String> activeDateKeys, {
    DateTime? now,
  }) {
    final today = startOfDay(now ?? DateTime.now());
    final todayKey = dateKey(today);
    final validKeys = activeDateKeys
        .where(
          (key) => key.compareTo(todayKey) <= 0 && dateFromKey(key) != null,
        )
        .toSet();
    if (validKeys.isEmpty) return const StreakStats();
    final sorted = validKeys.toList()..sort();

    // --- Longest streak: longest run of consecutive calendar days. ---
    var longest = 1;
    var run = 1;
    for (var i = 1; i < sorted.length; i++) {
      final previous = dateFromKey(sorted[i - 1]);
      final current = dateFromKey(sorted[i]);
      if (previous != null &&
          current != null &&
          _isNextDay(previous, current)) {
        run++;
      } else {
        run = 1;
      }
      if (run > longest) longest = run;
    }

    // --- Current streak: consecutive days ending today or yesterday. ---
    final activeToday = validKeys.contains(todayKey);
    final yesterday = _previousDay(today);
    final activeYesterday = validKeys.contains(dateKey(yesterday));

    var current = 0;
    if (activeToday || activeYesterday) {
      // Walk backwards from today (or yesterday when today is still empty).
      var cursor = activeToday ? today : yesterday;
      while (validKeys.contains(dateKey(cursor))) {
        current++;
        cursor = _previousDay(cursor);
      }
    }

    final lastDate = dateFromKey(sorted.last);

    return StreakStats(
      currentStreak: current,
      longestStreak: longest,
      activeToday: activeToday,
      lastActivityDate: lastDate,
      activeDays: validKeys.length,
    );
  }

  /// Whether [current] is exactly the calendar day after [previous].
  static bool _isNextDay(DateTime previous, DateTime current) {
    final expected = nextDay(previous);
    return current.year == expected.year &&
        current.month == expected.month &&
        current.day == expected.day;
  }

  /// Local midnight of the day before [date], safe across DST transitions.
  static DateTime _previousDay(DateTime date) {
    final local = startOfDay(date);
    return DateTime(local.year, local.month, local.day - 1);
  }
}
