import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import 'activity_item.dart';

/// Renders only the activity cards needed near the enclosing viewport.
/// This sliver works with already-loaded data; scrolling never fetches more.
class ActivityTimeline extends StatelessWidget {
  final List<ActivityItemData> items;
  final bool isSample;

  const ActivityTimeline({
    super.key,
    required this.items,
    this.isSample = false,
  });

  @override
  Widget build(BuildContext context) {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          if (index == items.length) return _TimelineEnd(isSample: isSample);
          return ActivityItem(
            data: items[index],
            showTimelineConnector: true,
            isFirst: index == 0,
            isLast: index == items.length - 1,
          );
        },
        childCount: items.length + 1,
        // Cards contain no transient controls or state. Drop their render
        // objects after they leave the viewport's cache window.
        addAutomaticKeepAlives: false,
        semanticIndexCallback: (_, index) =>
            index < items.length ? index : null,
      ),
    );
  }
}

class _TimelineEnd extends StatelessWidget {
  const _TimelineEnd({required this.isSample});

  final bool isSample;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant
        .withValues(alpha: 0.6);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Opacity(
        opacity: 0.5,
        child: Center(
          child: Column(
            children: [
              Icon(Icons.check_circle_outline_rounded, size: 32, color: color),
              AppSpacing.vSpaceXs,
              Text(
                isSample ? 'End of sample feed' : 'End of loaded activities',
                style: AppTypography.labelSmall.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
