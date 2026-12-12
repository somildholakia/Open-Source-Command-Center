import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../domain/domain.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../progress/presentation/bloc/intelligence_bloc.dart';

/// Today's account data. Calendar counts and public event counts are
/// independent observations; neither is added to or substituted for the other.
class DashboardTodaySummary extends StatelessWidget {
  const DashboardTodaySummary({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocSelector<
      IntegrationBloc,
      IntegrationState,
      ({
        bool connected,
        ContributionSummary? calendar,
        bool savedCalendar,
        List<DeveloperActivity>? events,
        bool savedEvents,
      })
    >(
      selector: (state) {
        final connected =
            state.isConnected &&
            state.connection?.account != null &&
            !state.isDisconnecting &&
            !state.needsDisconnectRetry;
        return (
          connected: connected,
          calendar: connected ? state.contributions : null,
          savedCalendar: connected && state.isContributionSaved,
          events: connected && state.hasActivitySnapshot
              ? state.activities
              : null,
          savedEvents: connected && state.isActivitySaved,
        );
      },
      builder: (context, source) {
        if (!source.connected) return const SizedBox.shrink();
        // The shared progression clock is rechecked on a real foreground
        // return after midnight. No separate background timer or request.
        final evaluatedAt = context.select(
          (IntelligenceBloc bloc) => bloc.state.computedAt,
        );
        final now = (evaluatedAt ?? DateTime.now()).toLocal();
        final key = contributionDateKey(now);
        final calendar = source.calendar;
        final fetchedAt = calendar?.fetchedAt?.toLocal();
        final currentSnapshot =
            fetchedAt != null &&
            !fetchedAt.isAfter(now) &&
            contributionDateKey(fetchedAt) == key;
        final checkedBeforeToday =
            fetchedAt != null &&
            fetchedAt.isBefore(now) &&
            contributionDateKey(fetchedAt) != key;
        final observed = currentSnapshot ? calendar?.dailyCounts[key] : null;
        final calendarCount = observed != null && observed >= 0
            ? observed
            : null;
        final publicEvents = source.events;
        final datedCount = publicEvents
            ?.where(
              (event) =>
                  event.timestampReported &&
                  !event.timestamp.isAfter(now) &&
                  contributionDateKey(event.timestamp.toLocal()) == key,
            )
            .length;
        final includesUndated =
            publicEvents?.any((event) => !event.timestampReported) ?? false;

        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Card(
            key: const ValueKey('home-today-contributions'),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: AppSpacing.cardPaddingInsets,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Today',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Text(MaterialLocalizations.of(context).formatMediumDate(now)),
                  AppSpacing.vSpaceSm,
                  ResponsiveRowColumn(
                    spacing: AppSpacing.md,
                    rowCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _TodayFact(
                        label: source.savedCalendar
                            ? 'Saved contribution calendar'
                            : calendar == null
                            ? 'Contribution calendar'
                            : 'Loaded contribution calendar',
                        value: switch (calendarCount) {
                          null => 'No contribution calendar count for today.',
                          1 => '1 contribution reported today',
                          final count => '$count contributions reported today',
                        },
                        note: checkedBeforeToday
                            ? 'The calendar was last checked before today. Refresh for today’s count.'
                            : currentSnapshot && calendarCount == null
                            ? 'The calendar was checked today, but no count was reported for this date.'
                            : calendar != null && fetchedAt == null
                            ? 'The calendar does not report when it was checked.'
                            : fetchedAt?.isAfter(now) == true
                            ? 'The calendar’s check time is in the future.'
                            : null,
                      ),
                      _TodayFact(
                        label: source.savedEvents
                            ? 'Saved public activity'
                            : publicEvents == null
                            ? 'Public activity'
                            : 'Loaded public activity',
                        value: switch (datedCount) {
                          null => 'No public activity has loaded yet.',
                          1 => '1 loaded public event dated today',
                          final count =>
                            '$count loaded public events dated today',
                        },
                        note: includesUndated
                            ? 'Undated events aren’t counted.'
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TodayFact extends StatelessWidget {
  const _TodayFact({required this.label, required this.value, this.note});

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final foreground = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      container: true,
      liveRegion: true,
      excludeSemantics: true,
      label: '$label: $value${note == null ? '' : ' $note'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelMedium?.copyWith(color: foreground)),
          AppSpacing.vSpaceXxs,
          Text(value, style: text.titleMedium),
          if (note case final explanation?) ...[
            AppSpacing.vSpaceXxs,
            Text(
              explanation,
              style: text.bodySmall?.copyWith(color: foreground),
            ),
          ],
        ],
      ),
    );
  }
}
