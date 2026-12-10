import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/intelligence/contribution_peak_day.dart';

class ContributionPeakDayCard extends StatelessWidget {
  const ContributionPeakDayCard({
    super.key,
    required this.peak,
    required this.isSaved,
    required this.onShowInHeatmap,
  });

  final ContributionPeakDay peak;
  final bool isSaved;
  final VoidCallback? onShowInHeatmap;

  @override
  Widget build(BuildContext context) {
    final date = peak.date;
    final count = peak.count;
    final text = Theme.of(context).textTheme;
    final localizations = MaterialLocalizations.of(context);
    final number = localizations.formatDecimal;
    final result = date == null || count == null
        ? (peak.reportedDays == 0
              ? 'No reported days to compare.'
              : 'No contributions on the reported days.')
        : '${localizations.formatMediumDate(date)} · '
              '${number(count)} contribution${count == 1 ? '' : 's'}';
    return Card(
      key: const ValueKey('contribution-peak-day'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: AppSpacing.cardPaddingInsets,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Peak reported day', style: text.titleMedium),
            ),
            Text(
              isSaved ? 'Based on saved calendar' : 'Based on loaded calendar',
              style: text.bodySmall,
            ),
            Text(
              '${number(peak.reportedDays)} of ${number(peak.selectedDays)} '
              'selected dates reported',
              style: text.bodySmall,
            ),
            AppSpacing.vSpaceXs,
            Semantics(
              container: true,
              liveRegion: true,
              excludeSemantics: true,
              label: 'Peak reported day: $result',
              child: Text(result, style: date == null ? null : text.titleSmall),
            ),
            if (date != null && count != null) ...[
              if (peak.tiedDays > 1)
                Text(
                  'Tied across ${number(peak.tiedDays)} dates. '
                  'Showing the latest.',
                ),
              TextButton.icon(
                onPressed: onShowInHeatmap,
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.event_available_rounded),
                label: const Text('Show peak in heatmap'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
