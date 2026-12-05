import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../domain/domain.dart';
import 'contributions_calendar.dart';
import 'contributions_stat_card.dart';

/// Presentation data for one contribution stat card.
class ContributionStatData {
  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;
  final String? subtext;

  const ContributionStatData({
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
    this.subtext,
  });
}

/// Overview section combining contribution stats and heatmap.
///
/// - Sample mode (default): Phase 1 preview numbers, marked SAMPLE DATA.
/// - Live mode ([isSample] false): stats derived from the connected
///   provider's [ContributionSummary] and a real heatmap.
class ContributionsOverview extends StatelessWidget {
  /// Whether the section shows sample preview data.
  final bool isSample;

  /// Whether this chart comes from an earlier sync.
  final bool isSaved;
  final String periodLabel;

  /// Stat cards to render; null uses the sample set.
  final List<ContributionStatData>? stats;

  /// Real heatmap weeks; null renders the sample grid.
  final List<List<ContributionDayData>>? weeks;
  final DateTime? peakDay;
  final Key? peakCellKey;
  final DateTime? inspectedDay;
  final Key? inspectedCellKey;
  final DailyCountsAccountScope? dailyCountsScope;

  const ContributionsOverview({
    super.key,
    this.isSample = true,
    this.isSaved = false,
    this.periodLabel = 'LAST 12 MONTHS',
    this.stats,
    this.weeks,
    this.peakDay,
    this.peakCellKey,
    this.inspectedDay,
    this.inspectedCellKey,
    this.dailyCountsScope,
  });

  /// Derives honest aggregate stats from a provider contribution summary.
  ///
  /// These aggregate cards are independent of the dated weekly comparison.
  static List<ContributionStatData> statsFromSummary(
    ContributionSummary summary,
  ) {
    final counts = summary.dailyCounts.entries
        .where(
          (entry) => isValidContributionDate(entry.key) && entry.value >= 0,
        )
        .map((entry) => entry.value);
    final activeDays = counts.where((count) => count > 0).length;
    final bestDay = counts.isEmpty ? 0 : counts.reduce(math.max);
    final average = activeDays == 0 ? 0.0 : summary.total / activeDays;

    return [
      ContributionStatData(
        label: 'Contributions',
        value: '${summary.total}',
        icon: Icons.grid_view_rounded,
        accentColor: AppColors.primary,
      ),
      ContributionStatData(
        label: 'Active Days',
        value: '$activeDays',
        icon: Icons.calendar_month_rounded,
        accentColor: AppColors.commit,
      ),
      ContributionStatData(
        label: 'Best Day',
        value: '$bestDay',
        icon: Icons.local_fire_department_rounded,
        accentColor: AppColors.streak,
      ),
      ContributionStatData(
        label: 'Avg / Active Day',
        value: average.toStringAsFixed(1),
        icon: Icons.trending_up_rounded,
        accentColor: AppColors.info,
      ),
    ];
  }

  /// Phase 1 sample stat cards.
  static const List<ContributionStatData> sampleStats = [
    ContributionStatData(
      label: 'Pull Requests',
      value: '12',
      icon: Icons.merge_type_rounded,
      accentColor: AppColors.pullRequest,
      subtext: '+3',
    ),
    ContributionStatData(
      label: 'Issues Resolved',
      value: '8',
      icon: Icons.adjust_rounded,
      accentColor: AppColors.issue,
      subtext: '+1',
    ),
    ContributionStatData(
      label: 'Commits',
      value: '47',
      icon: Icons.commit_rounded,
      accentColor: AppColors.commit,
      subtext: '+12',
    ),
    ContributionStatData(
      label: 'Reviews',
      value: '19',
      icon: Icons.rate_review_rounded,
      accentColor: AppColors.review,
      subtext: '+5',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final cards = stats ?? sampleStats;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section header
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            Text('Overview', style: AppTypography.headingSmall),
            _buildBadge(),
          ],
        ),
        AppSpacing.vSpaceMd,

        // Stats cards grid
        LayoutBuilder(
          builder: (context, constraints) {
            final compactText =
                MediaQuery.textScalerOf(context).scale(14) <= 21;
            final columns = switch (constraints.maxWidth) {
              >= 560 when compactText => 4,
              >= 280 when compactText => 2,
              >= 560 => 2,
              _ => 1,
            };
            final width =
                (constraints.maxWidth - AppSpacing.sm * (columns - 1)) /
                columns;
            return Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final card in cards)
                  SizedBox(
                    width: width,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 112),
                      child: ContributionStatCard(
                        label: card.label,
                        value: card.value,
                        icon: card.icon,
                        accentColor: card.accentColor,
                        subtext: card.subtext ?? '',
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        AppSpacing.vSpaceXl,

        // Contribution heatmap/calendar
        ContributionsCalendar(
          weeks: weeks,
          isSaved: isSaved,
          peakDay: peakDay,
          peakCellKey: peakCellKey,
          inspectedDay: inspectedDay,
          inspectedCellKey: inspectedCellKey,
          dailyCountsScope: dailyCountsScope,
        ),
      ],
    );
  }

  /// SAMPLE DATA for previews, LAST 12 MONTHS for real provider data.
  Widget _buildBadge() {
    if (!isSample) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: AppColors.successAccent.withValues(alpha: 0.12),
          borderRadius: AppSpacing.borderRadiusFull,
          border: Border.all(
            color: AppColors.successAccent.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.public_rounded,
              size: 10,
              color: AppColors.successAccent,
            ),
            AppSpacing.hSpaceXxs,
            Text(
              periodLabel,
              style: AppTypography.captionSmall.copyWith(
                color: AppColors.successAccent,
                fontWeight: FontWeight.w700,
                fontSize: 8,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: AppColors.warningBackground,
        borderRadius: AppSpacing.borderRadiusFull,
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.schedule_rounded,
            size: 10,
            color: AppColors.warning,
          ),
          AppSpacing.hSpaceXxs,
          Text(
            'SAMPLE DATA',
            style: AppTypography.captionSmall.copyWith(
              color: AppColors.warning,
              fontWeight: FontWeight.w700,
              fontSize: 8,
            ),
          ),
        ],
      ),
    );
  }
}
