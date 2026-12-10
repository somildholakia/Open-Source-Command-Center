import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../domain/entities/contribution_summary.dart';
import '../../../../domain/intelligence/contribution_trend.dart';

/// Shows which stored calendar observations support the comparison, even when
/// missing days make a numerical comparison impossible.
class ContributionTrendCard extends StatelessWidget {
  const ContributionTrendCard({
    super.key,
    required this.summary,
    this.isSaved = false,
  });

  final ContributionSummary summary;
  final bool isSaved;

  @override
  Widget build(BuildContext context) {
    final breakdown = ContributionTrendBreakdown.from(summary);
    final trend = breakdown.comparison;
    final lastComplete = breakdown.recent.end;
    final cutoff = DateTime(
      lastComplete.year,
      lastComplete.month,
      lastComplete.day + 1,
    );
    final cutoffLabel = MaterialLocalizations.of(context)
        .formatMediumDate(cutoff);
    final theme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: AppSpacing.cardPaddingInsets,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Weekly contribution trend',
                style: theme.titleMedium,
              ),
            ),
            Text(
              isSaved
                  ? 'Saved contribution calendar'
                  : 'Loaded contribution calendar',
              style: theme.bodySmall,
            ),
            AppSpacing.vSpaceSm,
            if (trend == null) ...[
              Text(
                '${breakdown.recordedDays} of 14 complete calendar days are recorded.',
              ),
              const Text(
                'Comparison unavailable. Missing days are not counted as zero.',
              ),
            ] else
              Text(
                '${_countLabel(trend.recent)} · ${_change(trend.delta)}',
                style: theme.titleSmall,
              ),
            AppSpacing.vSpaceSm,
            Text('Only complete days before $cutoffLabel are compared.'),
            AppSpacing.vSpaceSm,
            ResponsiveRowColumn(
              rowCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _WeekSummary(
                  label: 'Recent seven days',
                  week: breakdown.recent,
                ),
                _WeekSummary(
                  label: 'Previous seven days',
                  week: breakdown.previous,
                ),
              ],
            ),
            AppSpacing.vSpaceXs,
            ExpansionTile(
              title: const Text('View comparison days'),
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              children: [
                ResponsiveRowColumn(
                  key: const ValueKey('contribution-trend-breakdown'),
                  rowCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _WeekDays(label: 'Recent days', week: breakdown.recent),
                    _WeekDays(label: 'Previous days', week: breakdown.previous),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _change(int delta) => switch (delta) {
    0 => 'no change',
    > 0 => '$delta more',
    _ => '${-delta} fewer',
  };
}

String _countLabel(int count) =>
    '$count ${count == 1 ? 'contribution' : 'contributions'}';

class _WeekSummary extends StatelessWidget {
  const _WeekSummary({required this.label, required this.week});
  final String label;
  final ContributionTrendWindow week;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context).formatCompactDate;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.titleSmall),
        Text('${date(week.start)} to ${date(week.end)}'),
        Text('${week.recordedDays} of 7 days recorded', style: theme.bodySmall),
        if (week.total case final count?)
          Text(_countLabel(count), style: theme.bodySmall),
      ],
    );
  }
}

class _WeekDays extends StatelessWidget {
  const _WeekDays({required this.label, required this.week});
  final String label;
  final ContributionTrendWindow week;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context).formatFullDate;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(label, style: theme.titleSmall)),
        for (final day in week.days) ...[
          const Divider(),
          ResponsiveSummaryLine(
            key: ValueKey('trend-day-${contributionDateKey(day.date)}'),
            children: [
              Text(date(day.date)),
              Text(
                day.count == null ? 'Not reported' : _countLabel(day.count!),
                style: theme.bodySmall,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
