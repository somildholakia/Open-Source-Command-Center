import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../domain/domain.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';

typedef _Account = ({String provider, String username});
typedef _CalendarSource = ({
  _Account account,
  ContributionSummary? summary,
  bool saved,
  bool waiting,
});

String? _sessionOf(AuthState auth) =>
    auth is AuthSessionState &&
        auth is! AuthSigningOut &&
        auth.user.uid != 'local-demo'
    ? auth.user.uid
    : null;

_CalendarSource? _sourceOf(IntegrationState state) {
  final account = state.connection?.account;
  if (!state.isConnected ||
      state.isDisconnecting ||
      state.needsDisconnectRetry ||
      account == null ||
      account.username.isEmpty) {
    return null;
  }

  return (
    account: (provider: account.providerId, username: account.username),
    summary: state.contributions,
    saved: state.isContributionSaved,
    waiting: state.contributions == null && state.isBusy,
  );
}

/// A private, read-only summary of the current account's available calendar.
/// This card does not refresh, copy, or share any calendar data.
class ProfileContributionSummaryCard extends StatefulWidget {
  const ProfileContributionSummaryCard({super.key});

  @override
  State<ProfileContributionSummaryCard> createState() =>
      _ProfileContributionSummaryCardState();
}

class _ProfileContributionSummaryCardState
    extends State<ProfileContributionSummaryCard> {
  bool _openingHistory = false;

  Future<void> _openHistory(String session, _Account account) async {
    if (!mounted ||
        _openingHistory ||
        _sessionOf(context.read<AuthBloc>().state) != session ||
        _sourceOf(context.read<IntegrationBloc>().state)?.account != account) {
      return;
    }

    _openingHistory = true;
    try {
      // A local drill-down; it does not alter the calendar's saved period.
      await context.push<void>(AppRouter.contributions);
    } finally {
      _openingHistory = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.select((AuthBloc auth) => _sessionOf(auth.state));
    final source = context.select(
      (IntegrationBloc integration) => _sourceOf(integration.state),
    );
    if (session == null || source == null) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;
    final summary = source.summary;
    final window = summary == null
        ? null
        : ContributionWindow.forSummary(summary, ContributionPeriod.lastYear);
    final known = summary == null ? null : window!.filter(summary);
    final date = MaterialLocalizations.of(context).formatCompactDate;
    final recorded = known?.dailyCounts.length ?? 0;
    final active = known?.dailyCounts.values.where((count) => count > 0).length;
    final observedZeroes =
        known?.dailyCounts.values.where((count) => count == 0).length ?? 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Card(
        key: const ValueKey('profile-contribution-summary'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: AppSpacing.cardPaddingInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text('Contribution summary', style: text.titleMedium),
              ),
              AppSpacing.vSpaceXs,
              if (window != null) ...[
                Text(
                  source.saved
                      ? 'Saved contribution calendar'
                      : 'Loaded contribution calendar',
                  style: text.bodySmall,
                ),
                Text(
                  'Last 12 months: ${date(window.start)} to ${date(window.end)}',
                ),
                AppSpacing.vSpaceSm,
                if (recorded == 0)
                  const Text('No observations in the available calendar range.')
                else
                  ResponsiveRowColumn(
                    spacing: AppSpacing.sm,
                    rowCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _withCount(known!.total, 'contribution'),
                        style: text.titleSmall,
                      ),
                      Text(_withCount(active!, 'active day')),
                      Text(_withCount(recorded, 'reported calendar day')),
                    ],
                  ),
                if (observedZeroes > 0) ...[
                  AppSpacing.vSpaceXs,
                  Text(
                    "${_withCount(observedZeroes, 'reported day')} with zero contributions",
                    style: text.bodySmall,
                  ),
                ],
              ] else
                Text(
                  source.waiting
                      ? 'Loading contribution calendar…'
                      : 'Contribution calendar has not loaded.',
                ),
              AppSpacing.vSpaceSm,
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => _openHistory(session, source.account),
                child: Text(
                  recorded > 0
                      ? 'Open contribution history'
                      : 'View calendar status',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _withCount(int count, String noun) =>
      '$count $noun${count == 1 ? '' : 's'}';
}
