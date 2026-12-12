import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../domain/entities/contribution_summary.dart';
import '../../../../domain/intelligence/contribution_trend.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';

/// A calendar-only score. It measures frequency, not quality, and never
/// assumes missing calendar observations represent inactivity.
class ProgressConsistencyCard extends StatefulWidget {
  const ProgressConsistencyCard({super.key});

  @override
  State<ProgressConsistencyCard> createState() =>
      _ProgressConsistencyCardState();
}

class _ProgressConsistencyCardState extends State<ProgressConsistencyCard> {
  bool _opening = false;

  static String? _sessionOf(AuthState auth) =>
      auth is AuthSessionState &&
          auth is! AuthSigningOut &&
          auth.user.uid != 'local-demo'
      ? auth.user.uid
      : null;

  Future<void> _openCalendar(
    String session,
    ConnectedAccountActionScope expectedScope,
  ) async {
    if (!mounted ||
        _opening ||
        _sessionOf(context.read<AuthBloc>().state) != session) {
      return;
    }
    final integration = context.read<IntegrationBloc>();
    if (integration.connectedActionScope != expectedScope ||
        integration.state.contributions == null) {
      return;
    }
    _opening = true;
    try {
      await context.push<void>(AppRouter.contributions);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.select((AuthBloc bloc) => _sessionOf(bloc.state));
    final source = context.select((IntegrationBloc bloc) {
      final state = bloc.state;
      final account = state.connection?.account;
      if (!state.isConnected ||
          state.isDisconnecting ||
          state.needsDisconnectRetry ||
          account == null ||
          account.username.isEmpty) {
        return null;
      }
      return (
        account: (account.providerId, account.username),
        scope: bloc.connectedActionScope,
        calendar: state.contributions,
        saved: state.isContributionSaved,
        waiting: state.contributions == null && state.isBusy,
        failed: !state.isBusy && state.contributionFailure != null,
      );
    });
    if (session == null || source == null) return const SizedBox.shrink();

    final summary = source.calendar;
    final recent = summary == null
        ? null
        : ContributionTrendBreakdown.from(summary).recent;
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatCompactDate;
    final lastComplete = recent?.end;
    final cutoffLabel = lastComplete == null
        ? null
        : localizations.formatMediumDate(
            DateTime(
              lastComplete.year,
              lastComplete.month,
              lastComplete.day + 1,
            ),
          );
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Card(
        key: const ValueKey('progress-weekly-consistency'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: AppSpacing.cardPaddingInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Weekly consistency',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              AppSpacing.vSpaceXs,
              if (recent == null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    source.waiting
                        ? 'Checking for calendar data…'
                        : source.failed
                        ? 'Could not load the contribution calendar.'
                        : 'Contribution calendar has not loaded.',
                  ),
                )
              else ...[
                Text(
                  source.saved
                      ? 'Saved contribution calendar'
                      : 'Loaded contribution calendar',
                  style: theme.textTheme.bodySmall,
                ),
                if (source.saved && source.failed)
                  Semantics(
                    liveRegion: true,
                    child: const Text(
                      'Could not refresh the contribution calendar. '
                      'Showing saved data.',
                    ),
                  ),
                Text('${date(recent.start)} to ${date(recent.end)}'),
                AppSpacing.vSpaceSm,
                if (recent.consistencyPercent case final percent?)
                  ResponsiveSummaryLine(
                    children: [
                      Text('$percent%', style: theme.textTheme.headlineMedium),
                      Text('${recent.activeDays} of 7 days active'),
                    ],
                  )
                else ...[
                  const Text(
                    'Score unavailable until all 7 days are reported.',
                  ),
                  Text(
                    '${recent.activeDays} active ${recent.activeDays == 1 ? 'day' : 'days'} observed',
                  ),
                ],
                Text(
                  '${recent.recordedDays} of 7 days reported',
                  style: theme.textTheme.bodySmall,
                ),
                if (source.scope case final scope?)
                  TextButton.icon(
                    onPressed: () => _openCalendar(session, scope),
                    icon: const Icon(Icons.calendar_month_rounded),
                    label: const Text('View contribution calendar'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                  ),
              ],
              ExpansionTile(
                key: ValueKey(source.account),
                title: const Text('How this score works'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                shape: const Border(),
                collapsedShape: const Border(),
                children: [
                  const Text('One or more contributions makes a day active.'),
                  const Text('Active days ÷ 7, rounded to a whole percent.'),
                  Text(
                    cutoffLabel == null
                        ? 'Only complete days count.'
                        : 'Only complete days before $cutoffLabel count.',
                  ),
                  const Text(
                    'This measures consistency, not the quality or value of your work.',
                  ),
                  if (recent != null) ...[
                    AppSpacing.vSpaceSm,
                    Semantics(
                      header: true,
                      child: Text(
                        '7 days in this window',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    for (final observation in recent.days) ...[
                      const Divider(),
                      ResponsiveSummaryLine(
                        key: ValueKey(
                          'weekly-consistency-day-${contributionDateKey(observation.date)}',
                        ),
                        children: [
                          Text(localizations.formatFullDate(observation.date)),
                          Text(switch (observation.count) {
                            null => 'Not reported',
                            1 => '1 contribution',
                            final count =>
                              '${localizations.formatDecimal(count)} contributions',
                          }, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
