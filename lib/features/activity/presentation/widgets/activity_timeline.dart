import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import 'activity_item.dart';

/// Renders only the activity cards needed near the enclosing viewport.
/// This sliver works with already-loaded data; scrolling never fetches more.
class ActivityTimeline extends StatelessWidget {
  final List<ActivityItemData> items;
  final bool isSample;
  final ValueChanged<ActivityItemData>? onDetails;

  const ActivityTimeline({
    super.key,
    required this.items,
    this.isSample = false,
    this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          if (index == items.length) {
            return _TimelineEnd(
              isSample: isSample,
              showLimitNote: !isSample && items.length >= 30,
            );
          }
          final item = items[index];
          final open = onDetails;
          return ActivityItem(
            data: item,
            onDetails: open == null || item.eventId == null
                ? null
                : () => open(item),
            showTimelineConnector: true,
            isFirst: index == 0,
            isLast: index == items.length - 1,
          );
        },
        childCount: items.length + 1,
        // The page owns details; drop offscreen cards outside the cache window.
        addAutomaticKeepAlives: false,
        semanticIndexCallback: (_, index) =>
            index < items.length ? index : null,
      ),
    );
  }
}

class _TimelineEnd extends StatelessWidget {
  const _TimelineEnd({required this.isSample, required this.showLimitNote});

  final bool isSample;
  final bool showLimitNote;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Center(
        child: Column(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: 32,
              color: color.withValues(alpha: 0.6),
            ),
            AppSpacing.vSpaceXs,
            Text(
              isSample ? 'End of sample feed' : 'End of loaded activities',
              style: AppTypography.labelSmall.copyWith(color: color),
            ),
            if (showLimitNote) ...[
              AppSpacing.vSpaceXxs,
              Text(
                'Scrolling does not load more events from GitHub.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(color: color),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
