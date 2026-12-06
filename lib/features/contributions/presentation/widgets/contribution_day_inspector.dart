import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// An alternative to reading or navigating the small heatmap cells directly.
/// Only reports what the current account’s selected calendar period contains.
class ContributionDayInspector extends StatelessWidget {
  const ContributionDayInspector({
    super.key,
    required this.date,
    required this.count,
    required this.isSaved,
    required this.onPick,
    required this.onReveal,
    required this.onClear,
    this.onPreviousDay,
    this.onNextDay,
  });

  final DateTime? date;
  final int? count;
  final bool isSaved;
  final VoidCallback onPick;
  final VoidCallback? onReveal;
  final VoidCallback? onClear;
  final VoidCallback? onPreviousDay;
  final VoidCallback? onNextDay;

  @override
  Widget build(BuildContext context) {
    final calendarDate = date;
    final observed = count;
    final l10n = MaterialLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return Card(
      key: const ValueKey('contribution-day-inspector'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: AppSpacing.cardPaddingInsets,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Inspect a date', style: text.titleMedium),
            ),
            if (calendarDate == null)
              const Text('Choose any date in this period.')
            else
              Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.formatFullDate(calendarDate),
                      style: text.titleSmall,
                    ),
                    Text(switch (observed) {
                      null => 'No contribution data reported for this date.',
                      0 => '0 contributions reported.',
                      1 => '1 contribution reported.',
                      _ =>
                        '${l10n.formatDecimal(observed)} contributions reported.',
                    }),
                    Text(
                      isSaved
                          ? 'Based on saved calendar'
                          : 'Based on loaded calendar',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
            AppSpacing.vSpaceXs,
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                TextButton.icon(
                  onPressed: onPick,
                  style: _minimum,
                  icon: const Icon(Icons.calendar_today_rounded),
                  label: Text(
                    calendarDate == null ? 'Choose date' : 'Change date',
                  ),
                ),
                if (calendarDate != null) ...[
                  TextButton(
                    onPressed: onPreviousDay,
                    style: _minimum,
                    child: const Text('Previous day'),
                  ),
                  TextButton(
                    onPressed: onNextDay,
                    style: _minimum,
                    child: const Text('Next day'),
                  ),
                ],
                if (onReveal != null)
                  TextButton.icon(
                    onPressed: onReveal,
                    style: _minimum,
                    icon: const Icon(Icons.grid_view_rounded),
                    label: const Text('Show date in heatmap'),
                  ),
                if (onClear != null)
                  TextButton(
                    onPressed: onClear,
                    style: _minimum,
                    child: const Text('Clear date'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static final _minimum = TextButton.styleFrom(
    minimumSize: const Size(48, 48),
    tapTargetSize: MaterialTapTargetSize.padded,
  );
}
