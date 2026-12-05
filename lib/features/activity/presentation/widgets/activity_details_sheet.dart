import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/developer_activity.dart';
import 'activity_item.dart';
import 'activity_type_badge.dart';

/// Read-only details for one event still in the current account's loaded feed.
class ActivityDetailsSheet extends StatelessWidget {
  const ActivityDetailsSheet({
    super.key,
    required this.activity,
    required this.isSaved,
  });

  final DeveloperActivity? activity;
  final bool isSaved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final event = activity;
    final details = event == null
        ? Semantics(
            liveRegion: true,
            child: const Text(
              'This event is no longer available in this feed.',
            ),
          )
        : _EventDetails(event: event, isSaved: isSaved);

    return FractionallySizedBox(
      key: const ValueKey('activity-details-sheet'),
      heightFactor: 0.85,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Activity details',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close activity details',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: AppSpacing.cardPaddingInsets,
                child: details,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventDetails extends StatelessWidget {
  const _EventDetails({required this.event, required this.isSaved});

  final DeveloperActivity event;
  final bool isSaved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final local = event.timestamp.toLocal();
    final strings = MaterialLocalizations.of(context);
    final date = strings.formatFullDate(local);
    final time = strings.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isSaved ? 'Saved activity' : 'Synced activity',
            style: theme.textTheme.labelLarge,
          ),
          AppSpacing.vSpaceXs,
          Text(event.title, style: theme.textTheme.headlineSmall),
          if (event.subtitle case final subtitle? when subtitle.isNotEmpty) ...[
            AppSpacing.vSpaceXs,
            Text(subtitle),
          ],
          AppSpacing.vSpaceLg,
          _DetailField(
            label: 'Event type',
            value: activityTypeFromDomain(event.type).label,
          ),
          if (event.repository.isNotEmpty)
            _DetailField(label: 'Repository', value: event.repository),
          if (event.identifier case final id? when id.isNotEmpty)
            _DetailField(label: 'Reference', value: id),
          _DetailField(
            label: 'Date and time (local)',
            value: event.timestampReported
                ? '$date • $time'
                : 'Exact event time was not recorded.',
          ),
        ],
      ),
    );
  }
}

class _DetailField extends StatelessWidget {
  const _DetailField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          AppSpacing.vSpaceXxs,
          Text(value, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}
