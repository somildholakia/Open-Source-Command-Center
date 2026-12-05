import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/entities/contribution_summary.dart';
import 'package:opensource_command_center/domain/intelligence/contribution_trend.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contribution_trend_card.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_calendar.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_overview.dart';
import 'package:opensource_command_center/services/github/github_mappers.dart';

void main() {
  final fetched = DateTime(2026, 3, 15, 14);
  final data = {
    for (var day = 1; day <= 14; day++)
      '2026-03-${day.toString().padLeft(2, '0')}': day <= 7 ? 2 : 3,
    '2026-03-15': 1000, // Day in progress; excluded.
  };

  test('compares complete periods at snapshot date, not today', () {
    final result = ContributionTrend.from(
      ContributionSummary(dailyCounts: data, fetchedAt: fetched),
      now: DateTime(2026, 11),
    )!;
    expect(result.start, DateTime(2026, 3, 1));
    expect(result.middle, DateTime(2026, 3, 8));
    expect(result.end, DateTime(2026, 3, 14));
    expect([result.previous, result.recent, result.delta], [14, 21, 7]);
  });

  test('missing, zero, and invalid counts are distinct', () {
    ContributionTrend? trend(Map<String, int> counts) => ContributionTrend.from(
      ContributionSummary(dailyCounts: counts, fetchedAt: fetched),
      now: fetched,
    );
    expect(trend({...data}..remove('2026-03-01')), isNull);
    expect(trend({...data, '2026-03-01': -1}), isNull);
    expect(trend({for (final k in data.keys) k: 0})!.delta, 0);
  });

  test('reports exact coverage but no delta for an incomplete window', () {
    final counts = {...data, '2026-03-04': -2, '2026-03-05': 0}
      ..remove('2026-03-02');
    final split = ContributionTrendBreakdown.from(
      ContributionSummary(dailyCounts: counts, fetchedAt: fetched),
      now: DateTime(2026, 12),
    );

    expect(split.previous.start, DateTime(2026, 3));
    expect(split.previous.end, DateTime(2026, 3, 7));
    expect(split.recent.start, DateTime(2026, 3, 8));
    expect(split.recent.end, DateTime(2026, 3, 14));
    expect(split.previous.days.map((row) => row.count), [
      2,
      null,
      2,
      null,
      0,
      2,
      2,
    ]);
    expect(split.recordedDays, 12);
    expect(split.previous.recordedDays, 5);
    expect(split.recent.recordedDays, 7);
    expect(split.previous.total, isNull);
    expect(split.recent.total, 21);
    expect(split.comparison, isNull);
  });

  test(
    'recent consistency uses only seven complete days and explicit zeros',
    () {
      const recent = <String, int>{
        '2026-03-08': 1,
        '2026-03-09': 0,
        '2026-03-10': 23,
        '2026-03-11': 0,
        '2026-03-12': 1,
        '2026-03-13': 0,
        '2026-03-14': 0,
        '2026-03-15': 800,
      };
      ContributionTrendBreakdown split(Map<String, int> counts) =>
          ContributionTrendBreakdown.from(
            ContributionSummary(dailyCounts: counts, fetchedAt: fetched),
            now: fetched,
          );
      expect(
        split(recent).comparison,
        isNull,
        reason: 'The earlier week is missing.',
      );
      expect(split(recent).recent.activeDays, 3);
      expect(split(recent).recent.recordedDays, 7);
      expect(split(recent).recent.consistencyPercent, 43);
      expect(
        split({...recent}..remove('2026-03-09')).recent.consistencyPercent,
        isNull,
      );
      expect(
        split({...recent, '2026-03-09': -1}).recent.consistencyPercent,
        isNull,
      );
      expect(
        split({for (final day in recent.keys) day: 0})
            .recent
            .consistencyPercent,
        0,
      );
      expect(
        split({for (final day in recent.keys) day: 8})
            .recent
            .consistencyPercent,
        100,
      );
    },
  );

  test('does not use future snapshot dates', () {
    final result = ContributionTrend.from(
      ContributionSummary(dailyCounts: data, fetchedAt: DateTime(2030)),
      now: fetched,
    );
    expect(result?.end, DateTime(2026, 3, 14));
  });

  test(
    'rejects normalized invalid dates and wrong count types independently',
    () {
      final summary = GitHubMappers.contributionSummaryFromGraphQL({
        'weeks': [
          {
            'contributionDays': [
              {'date': '2026-02-29', 'contributionCount': 90},
              {'date': '2026-03-02', 'contributionCount': '3'},
              {'date': 4, 'contributionCount': 3},
              {'date': '2026-03-03', 'contributionCount': -1},
              {'date': '2024-02-29', 'contributionCount': 0},
              {'date': '2026-03-04', 'contributionCount': 2},
            ],
          },
        ],
      });
      expect(summary.dailyCounts, {'2024-02-29': 0, '2026-03-04': 2});
    },
  );

  test('annual totals, best day and averages agree on valid dates', () {
    const summary = ContributionSummary(
      dailyCounts: {
        '2026-03-01': 8,
        '2026-03-02': 0,
        '2026-03-03': -4,
        '2026-02-30': 100,
        '2026-+3-02': 80,
      },
    );
    final cards = ContributionsOverview.statsFromSummary(summary);
    expect(cards.map((card) => card.value), ['8', '1', '8', '8.0']);
    expect(summary.countForDate(DateTime(2026, 3, 3)), 0);
  });

  test('heatmap keeps civil midnights across DST and blanks future counts', () {
    final now = DateTime(
      2026,
      3,
      12,
    ); // Spring DST transition on March 8 in US.
    final weeks = ContributionDayData.weeksFromSummary(
      ContributionSummary(dailyCounts: data),
      now: now,
    );
    final days = weeks.expand((week) => week).toList();
    expect(days.first.date, DateTime(2026, 2, 16));
    for (var i = 0; i < days.length; i++) {
      expect(days[i].date, DateTime(2026, 2, 16 + i));
      if (days[i].date.isAfter(now)) expect(days[i].count, 0);
    }
  });

  testWidgets(
    'shows actual change without invented percentages on compact screens',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<void> show(Map<String, int> counts) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContributionTrendCard(
              summary: ContributionSummary(
                dailyCounts: counts,
                fetchedAt: fetched,
              ),
            ),
          ),
        ),
      );
      await show(data);
      expect(find.text('21 contributions · 7 more'), findsOneWidget);
      await show({...data, '2026-03-01': 41});
      expect(find.text('21 contributions · 32 fewer'), findsOneWidget);
      await show({});
      expect(find.textContaining('14 complete calendar days'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
