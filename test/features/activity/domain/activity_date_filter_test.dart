import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/entities/developer_activity.dart';
import 'package:opensource_command_center/features/activity/domain/activity_date_filter.dart';

DeveloperActivity event(DateTime timestamp, {bool reported = true}) =>
    DeveloperActivity(
      id: 'date-fixture',
      type: DeveloperActivityType.pullRequestReviewed,
      repository: 'fixture/example',
      title: 'Date fixture',
      timestamp: timestamp,
      timestampReported: reported,
    );

void main() {
  final now = DateTime(2026, 3, 10, 12);
  bool matches(ActivityDateFilter filter, DateTime value) =>
      filter.matches(event(value), now: now.toUtc());

  test('Today spans local midnight to now inclusive, even with UTC inputs', () {
    final midnight = DateTime(2026, 3, 10);
    expect(matches(ActivityDateFilter.today, midnight.toUtc()), isTrue);
    expect(matches(ActivityDateFilter.today, now), isTrue);
    expect(
      matches(
        ActivityDateFilter.today,
        midnight.subtract(const Duration(microseconds: 1)),
      ),
      isFalse,
    );
    expect(
      matches(ActivityDateFilter.today, now.add(const Duration(seconds: 1))),
      isFalse,
    );
  });

  test('a week uses seven civil dates across the DST transition', () {
    final first = DateTime(2026, 3, 4);
    expect(matches(ActivityDateFilter.lastSevenDays, first.toUtc()), isTrue);
    expect(
      matches(
        ActivityDateFilter.lastSevenDays,
        first.subtract(const Duration(microseconds: 1)).toUtc(),
      ),
      isFalse,
    );
    expect(matches(ActivityDateFilter.lastSevenDays, now), isTrue);
    expect(
      matches(ActivityDateFilter.lastSevenDays, DateTime(2026, 3, 11)),
      isFalse,
    );
  });

  test('missing reported dates are never replaced with fallback instants', () {
    final undated = event(now, reported: false);
    expect(ActivityDateFilter.today.matches(undated, now: now), isFalse);
    expect(
      ActivityDateFilter.lastSevenDays.matches(undated, now: now),
      isFalse,
    );
    expect(ActivityDateFilter.unreported.matches(undated, now: now), isTrue);
    expect(matches(ActivityDateFilter.unreported, now), isFalse);
    expect(ActivityDateFilter.all.matches(undated, now: now), isTrue);
    expect(matches(ActivityDateFilter.all, DateTime(2026, 3, 11)), isTrue);
  });

  test(
    'a local calendar rollover changes date membership without another row',
    () {
      final late = event(DateTime(2026, 3, 10, 23, 59));
      expect(
        ActivityDateFilter.today.matches(
          late,
          now: DateTime(2026, 3, 10, 23, 59),
        ),
        isTrue,
      );
      expect(
        ActivityDateFilter.today.matches(late, now: DateTime(2026, 3, 11)),
        isFalse,
      );
      expect(
        ActivityDateFilter.lastSevenDays.matches(
          late,
          now: DateTime(2026, 3, 11),
        ),
        isTrue,
      );
    },
  );
}
