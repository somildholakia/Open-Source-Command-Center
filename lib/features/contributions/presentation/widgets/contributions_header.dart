import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../domain/domain.dart';

extension ContributionPeriodLabel on ContributionPeriod {
  String get label => switch (this) {
    ContributionPeriod.lastYear => 'Last 12 Months',
    ContributionPeriod.thisWeek => 'This Week',
    ContributionPeriod.thisMonth => 'This Month',
  };
}

/// Contributions header with source disclosure and real calendar filters.
class ContributionsHeader extends StatelessWidget {
  /// Whether preview sample data is being shown.
  final bool isSample;

  final bool isSaved;
  final bool hasCalendar;
  final ContributionPeriod period;
  final ValueChanged<ContributionPeriod>? onPeriodChanged;

  const ContributionsHeader({
    super.key,
    this.isSample = true,
    this.isSaved = false,
    this.hasCalendar = true,
    this.period = ContributionPeriod.lastYear,
    this.onPeriodChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Title row with Phase 2 badge
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Contribution Analytics',
                  style: AppTypography.headingLarge,
                ),
              ),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.secondaryAccent.withValues(alpha: 0.12),
                    borderRadius: AppSpacing.borderRadiusFull,
                    border: Border.all(
                      color: AppColors.secondaryAccent.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.analytics_rounded,
                        size: 12,
                        color: AppColors.secondaryAccent,
                      ),
                      AppSpacing.hSpaceXxs,
                      Text(
                        'ANALYTICS',
                        style: AppTypography.captionSmall.copyWith(
                          color: AppColors.secondaryAccent,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        AppSpacing.vSpaceXs,

        // Description
        Text(
          'Track your open-source contribution patterns and trends',
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        AppSpacing.vSpaceMd,

        if (isSample || hasCalendar) _buildDataLabel(),
        if (!isSample && hasCalendar && onPeriodChanged != null) ...[
          AppSpacing.vSpaceXs,
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              for (final option in ContributionPeriod.values)
                ChoiceChip(
                  label: Text(option.label),
                  selected: period == option,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (selected) {
                    if (selected) onPeriodChanged!(option);
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// Distinguishes sample, saved, and freshly fetched calendar data.
  Widget _buildDataLabel() {
    final isLive = !isSample && !isSaved;
    final accent = isLive ? AppColors.successAccent : AppColors.warningAccent;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: isLive
            ? accent.withValues(alpha: 0.12)
            : AppColors.warningBackground,
        borderRadius: AppSpacing.borderRadiusFull,
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isLive ? Icons.public_rounded : Icons.schedule_rounded,
            size: 12,
            color: accent,
          ),
          AppSpacing.hSpaceXxs,
          Text(
            isSample
                ? 'SAMPLE DATA'
                : isSaved
                ? 'SAVED'
                : 'LIVE',
            style: AppTypography.captionSmall.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}
