import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../domain/activity_date_filter.dart';

class ActivityDateFilterButton extends StatelessWidget {
  const ActivityDateFilterButton({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.onOpened,
  });

  final ActivityDateFilter selected;
  final ValueChanged<ActivityDateFilter> onSelected;
  final VoidCallback onOpened;

  String _label(ActivityDateFilter filter) => switch (filter) {
    ActivityDateFilter.all => 'All loaded',
    ActivityDateFilter.today => 'Today',
    ActivityDateFilter.lastSevenDays => 'Last 7 days',
    ActivityDateFilter.unreported => 'Date not reported',
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: PopupMenuButton<ActivityDateFilter>(
        tooltip: 'Filter loaded activity by date',
        initialValue: selected,
        onOpened: onOpened,
        onSelected: onSelected,
        itemBuilder: (_) => [
          for (final filter in ActivityDateFilter.values)
            PopupMenuItem(
              value: filter,
              height: 48,
              child: Semantics(
                selected: filter == selected,
                child: Row(
                  children: [
                    Expanded(child: Text(_label(filter))),
                    AppSpacing.hSpaceXs,
                    if (filter == selected)
                      const ExcludeSemantics(child: Icon(Icons.check, size: 18))
                    else
                      const SizedBox(width: 18),
                  ],
                ),
              ),
            ),
        ],
        child: Ink(
          decoration: ShapeDecoration(
            shape: RoundedRectangleBorder(
              borderRadius: AppSpacing.borderRadiusSm,
              side: BorderSide(color: colors.outline),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text('Activity dates: ${_label(selected)}')),
                  AppSpacing.hSpaceXs,
                  const Icon(Icons.arrow_drop_down_rounded),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
