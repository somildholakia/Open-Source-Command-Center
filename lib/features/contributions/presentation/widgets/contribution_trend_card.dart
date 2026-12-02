import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/contribution_summary.dart';
import '../../../../domain/intelligence/contribution_trend.dart';

/// Summarizes the two most recent complete seven-day windows in a snapshot.
class ContributionTrendCard extends StatelessWidget {
  const ContributionTrendCard({super.key, required this.summary});

  final ContributionSummary summary;

  @override
  Widget build(BuildContext context) {
    final trend = ContributionTrend.from(summary);
    final date = MaterialLocalizations.of(context).formatCompactDate;
    final theme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: AppSpacing.cardPaddingInsets,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Weekly contribution trend', style: theme.titleMedium),
            AppSpacing.vSpaceXs,
            if (trend == null)
              const Text(
                'A comparison needs 14 complete calendar days. Missing dates are not counted as zero.',
              )
            else ...[
              Text(
                '${trend.recent} ${trend.recent == 1 ? 'contribution' : 'contributions'} · ${_change(trend.delta)}',
                style: theme.titleSmall,
              ),
              AppSpacing.vSpaceXs,
              Text(
                '${date(trend.middle)} – ${date(trend.end)} compared with ${date(trend.start)} – ${date(DateTime(trend.middle.year, trend.middle.month, trend.middle.day - 1))} (${trend.previous}).',
              ),
            ],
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
