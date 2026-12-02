import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/cartoon_page_banner.dart';
import '../../../../core/widgets/sample_data_banner.dart';
import '../../../../core/widgets/status_message_card.dart';
import '../../../../domain/domain.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';
import '../../../integrations/presentation/widgets/github_authorization_prompt_card.dart';
import '../../../integrations/presentation/widgets/github_connect_callout.dart';
import '../../../progress/presentation/bloc/intelligence_bloc.dart';
import '../widgets/contribution_trend_card.dart';
import '../widgets/contributions_calendar.dart';
import '../widgets/contributions_header.dart';
import '../widgets/contributions_overview.dart';

/// Contributions screen — overview of developer contribution analytics.
///
/// Phase 2: contribution data comes from the connected provider's
/// [ContributionSummary] through [IntegrationBloc]:
/// - connected: live stats + heatmap derived from real contribution days
/// - connecting: device-flow authorization prompt
/// - disconnected / expired / error: connect callout + clearly-labeled sample
///   preview (never presented as real data)
/// - connected with an empty calendar: explicit empty state
class ContributionsPage extends StatefulWidget {
  const ContributionsPage({super.key});

  @override
  State<ContributionsPage> createState() => _ContributionsPageState();
}

class _ContributionsPageState extends State<ContributionsPage> {
  static const int _weeksPerPage = 4;
  ContributionPeriod _period = ContributionPeriod.lastYear;
  int _historyPage = 0;

  void _changePeriod(ContributionPeriod period) {
    setState(() {
      _period = period;
      _historyPage = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Contributions', style: AppTypography.titleLarge),
        elevation: 0,
      ),
      body: SafeArea(
        child: BlocBuilder<IntegrationBloc, IntegrationState>(
          builder: (context, state) {
            return ResponsiveContainer(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CartoonPageBanner(
                      eyebrow: 'Your impact',
                      title: 'Look how far you have grown',
                      subtitle: 'A colorful map of the work you have shipped.',
                      icon: Icons.local_florist_rounded,
                      accent: Color(0xFF7C4DFF),
                    ),
                    AppSpacing.vSpaceLg,
                    ContributionsHeader(
                      isSample: !state.isConnected,
                      isSaved: state.isContributionSaved,
                      hasCalendar:
                          state.contributions?.dailyCounts.isNotEmpty ?? false,
                      period: _period,
                      onPeriodChanged: _changePeriod,
                    ),
                    AppSpacing.vSpaceLg,
                    if (state.isContributionSaved &&
                        state.failure != null &&
                        state.contributions != null) ...[
                      StatusMessageCard(
                        icon: Icons.cloud_off_rounded,
                        message:
                            '${failureMessage(state.failure!)} Showing saved data where available.',
                        isError: true,
                        actionLabel: 'Retry',
                        onAction: () => context.read<IntegrationBloc>().add(
                          const IntegrationDataRefreshRequested(),
                        ),
                      ),
                      AppSpacing.vSpaceMd,
                    ] else if (state.isContributionSaved) ...[
                      StatusMessageCard(
                        icon: Icons.cloud_off_rounded,
                        message:
                            'Showing saved data. Refresh to check for updates.',
                        actionLabel: 'Refresh',
                        onAction: () => context.read<IntegrationBloc>().add(
                          const IntegrationDataRefreshRequested(),
                        ),
                      ),
                      AppSpacing.vSpaceMd,
                    ],
                    ..._buildBody(context, state),
                    AppSpacing.vSpaceXl,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _buildBody(BuildContext context, IntegrationState state) {
    if (!state.isConnected) {
      if (state.phase == IntegrationPhase.connecting) {
        return const [GitHubAuthorizationPromptCard()];
      }
      return [
        const GithubConnectCallout(
          title: 'CONNECT GITHUB',
          message:
              'Link your account to replace this preview with your real '
              'contribution history and heatmap.',
          icon: Icons.grid_view_rounded,
        ),
        AppSpacing.vSpaceMd,
        const SampleDataBanner(),
        AppSpacing.vSpaceLg,
        const ContributionsOverview(),
      ];
    }

    final summary = state.contributions;

    // First load (no data yet).
    if (summary == null && state.isLoadingData) {
      return const [
        StatusMessageCard(
          icon: Icons.calendar_month_rounded,
          message: 'Loading your contribution calendar…',
        ),
      ];
    }

    // Failure with nothing cached for this screen.
    if (summary == null && state.failure != null) {
      return [
        StatusMessageCard(
          icon: Icons.error_outline_rounded,
          message: failureMessage(state.failure!),
          isError: true,
          actionLabel: 'Retry',
          onAction: () => context.read<IntegrationBloc>().add(
            const IntegrationDataRefreshRequested(),
          ),
        ),
      ];
    }

    if (summary == null || summary.dailyCounts.isEmpty) {
      return const [
        StatusMessageCard(
          icon: Icons.inbox_rounded,
          message:
              'No contributions recorded in the last year yet. Push a '
              'commit or open a pull request to start your heatmap.',
        ),
      ];
    }

    final window = ContributionWindow.forSummary(summary, _period);
    final filtered = window.filter(summary);
    final mondays = window.weekStarts();
    final isYear = _period == ContributionPeriod.lastYear;
    final pageCount = isYear
        ? (mondays.length + _weeksPerPage - 1) ~/ _weeksPerPage
        : 1;
    final page = math.min(_historyPage, pageCount - 1);
    final end = isYear ? mondays.length - page * _weeksPerPage : mondays.length;
    final start = isYear ? math.max(0, end - _weeksPerPage) : 0;
    final weeks = ContributionDayData.weeksForWindow(
      filtered,
      window,
      mondays.sublist(start, end),
    );
    final date = MaterialLocalizations.of(context).formatCompactDate;

    return [
      Semantics(
        liveRegion: true,
        child: Text(
          '${date(window.start)} to ${date(window.end)}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
      AppSpacing.vSpaceMd,
      if (filtered.dailyCounts.isEmpty) ...[
        const StatusMessageCard(
          icon: Icons.calendar_today_rounded,
          message: 'No calendar observations for this period.',
        ),
        AppSpacing.vSpaceMd,
        ContributionsCalendar(weeks: weeks, isSaved: state.isContributionSaved),
      ] else
        // Progression stats (streak, current week) come from the intelligence
        // engine; the contribution aggregates come from the calendar itself.
        BlocBuilder<IntelligenceBloc, IntelligenceState>(
          builder: (context, intelligenceState) {
            final intelligence = intelligenceState.intelligence;
            final stats = <ContributionStatData>[
              ...ContributionsOverview.statsFromSummary(filtered),
              if (isYear && intelligenceState.hasData) ...[
                ContributionStatData(
                  label: 'Current Streak',
                  value: '${intelligence.streak.currentStreak}',
                  icon: Icons.local_fire_department_rounded,
                  accentColor: AppColors.streakAccent,
                  subtext: intelligence.streak.currentStreak == 1
                      ? 'day in a row'
                      : 'days in a row',
                ),
                ContributionStatData(
                  label: 'This Week',
                  value: '${intelligence.metrics.contributionsThisWeek}',
                  icon: Icons.date_range_rounded,
                  accentColor: AppColors.secondaryAccent,
                  subtext: 'since Monday',
                ),
              ],
            ];

            return ContributionsOverview(
              isSample: false,
              isSaved: state.isContributionSaved,
              stats: stats,
              weeks: weeks,
              periodLabel: _period.label.toUpperCase(),
            );
          },
        ),
      if (pageCount > 1) ...[
        AppSpacing.vSpaceSm,
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: page + 1 < pageCount
                  ? () => setState(() => _historyPage = page + 1)
                  : null,
              icon: const Icon(Icons.chevron_left_rounded),
              label: const Text('Earlier weeks'),
            ),
            TextButton.icon(
              onPressed: page > 0
                  ? () => setState(() => _historyPage = page - 1)
                  : null,
              icon: const Icon(Icons.chevron_right_rounded),
              label: const Text('Later weeks'),
            ),
          ],
        ),
        Semantics(
          liveRegion: true,
          child: Text('Weeks ${start + 1}–$end of ${mondays.length}'),
        ),
      ],
      if (isYear) ...[
        AppSpacing.vSpaceLg,
        ContributionTrendCard(summary: summary),
      ],
    ];
  }
}
