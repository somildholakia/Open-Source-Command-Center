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
    this.onCopyReference,
  });

  final DeveloperActivity? activity;
  final bool isSaved;
  final Future<bool> Function()? onCopyReference;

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
        : _EventDetails(
            event: event,
            isSaved: isSaved,
            onCopyReference: onCopyReference,
          );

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
                    onPressed: () {
                      if (!context.mounted ||
                          ModalRoute.of(context)?.isCurrent != true) {
                        return;
                      }
                      Navigator.of(context).pop();
                    },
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
  const _EventDetails({
    required this.event,
    required this.isSaved,
    required this.onCopyReference,
  });

  final DeveloperActivity event;
  final bool isSaved;
  final Future<bool> Function()? onCopyReference;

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
          if (onCopyReference case final copy?)
            _ReferenceCopyAction(
              key: ValueKey((event.repository, event.identifier)),
              onCopy: copy,
            ),
          _DetailField(
            label: 'Date and time (local)',
            value: event.timestampReported
                ? '$date • $time'
                : 'Exact event time was not recorded.',
          ),
          if (!event.timestampReported)
            Text(
              'Refresh Activity to check whether GitHub reports the original time.',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

class _ReferenceCopyAction extends StatefulWidget {
  const _ReferenceCopyAction({super.key, required this.onCopy});

  final Future<bool> Function() onCopy;

  @override
  State<_ReferenceCopyAction> createState() => _ReferenceCopyActionState();
}

class _ReferenceCopyActionState extends State<_ReferenceCopyAction> {
  bool _busy = false;
  bool? _copied;

  Future<void> _copy() async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _copied = null;
    });
    final copied = await widget.onCopy();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _copied = copied;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: _busy ? null : _copy,
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copy reference'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
          ),
          if (_busy || _copied != null)
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                _busy
                    ? 'Copying reference…'
                    : _copied == true
                    ? 'Reference copied.'
                    : 'Could not copy reference.',
              ),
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
