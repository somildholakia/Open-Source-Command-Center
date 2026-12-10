import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import 'activity_type_badge.dart';

/// The origin/availability of Activity data, independently of other panels.
enum ActivityFeedSource {
  preview('Sample feed', Icons.science_outlined),
  waiting('Waiting for activity', Icons.hourglass_empty_rounded),
  unavailable('Feed unavailable', Icons.cloud_off_rounded),
  saved('Saved feed', Icons.save_outlined),
  synced('Synced feed', Icons.cloud_done_outlined);

  const ActivityFeedSource(this.label, this.icon);

  final String label;
  final IconData icon;
}

class ActivityHeader extends StatelessWidget {
  final ActivityFeedSource source;
  final ActivityFilter selected;
  final ValueChanged<ActivityFilter>? onChanged;

  const ActivityHeader({
    super.key,
    this.source = ActivityFeedSource.preview,
    this.selected = ActivityFilter.all,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Activity Timeline', style: AppTypography.headingLarge),
        ),
        AppSpacing.vSpaceXs,
        Text(
          source == ActivityFeedSource.saved ||
                  source == ActivityFeedSource.synced
              ? 'Search and filters use loaded public events only.'
              : 'Chronological feed of your open-source contributions',
          style: AppTypography.bodySmall.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        AppSpacing.vSpaceXs,
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.secondaryContainer,
            borderRadius: AppSpacing.borderRadiusSm,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Wrap(
              spacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    source.icon,
                    size: 16,
                    color: colors.onSecondaryContainer,
                  ),
                ),
                Text(
                  source.label,
                  style: AppTypography.labelSmall.copyWith(
                    color: colors.onSecondaryContainer,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (onChanged != null) ...[
          AppSpacing.vSpaceMd,
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              for (final filter in ActivityFilter.values)
                ChoiceChip(
                  label: Text(filter.label),
                  selected: selected == filter,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (value) {
                    if (value) onChanged?.call(filter);
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}
