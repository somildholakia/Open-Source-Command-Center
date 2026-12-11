import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../domain/domain.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../progress/presentation/bloc/intelligence_bloc.dart';
import 'dashboard_daily_quest_card.dart';

/// Spotlights the current daily streak and the developer's next daily quest.
///
/// The Daily Quest spotlight explains which of the current account's quests
/// can actually be evaluated from available data.
///
/// Adapts responsively:
/// - Mobile: vertically stacked cards
/// - Tablet & Desktop: side-by-side cards
class StreakAndQuestCards extends StatelessWidget {
  const StreakAndQuestCards({super.key});

  @override
  Widget build(BuildContext context) {
    return const ResponsiveRowColumn(
      spacing: AppSpacing.md,
      children: [_StreakCard(), DashboardDailyQuestCard()],
    );
  }
}

class _StreakCard extends StatelessWidget {
  const _StreakCard();

  @override
  Widget build(BuildContext context) {
    final session = context.select((AuthBloc bloc) {
      final state = bloc.state;
      return state is AuthSessionState &&
          state is! AuthSigningOut &&
          state.user.uid != 'local-demo';
    });
    final source = context.select((IntegrationBloc bloc) {
      final state = bloc.state;
      final account = state.connection?.account;
      final available =
          state.isConnected &&
          !state.isDisconnecting &&
          !state.needsDisconnectRetry &&
          account != null &&
          account.username.isNotEmpty;
      return (
        account: available ? '${account.providerId}:${account.username}' : null,
        calendar: available ? state.contributions : null,
        savedCalendar: available && state.isContributionSaved,
        activity: available && state.hasActivitySnapshot,
        savedActivity: available && state.isActivitySaved,
        loading: available && state.isBusy,
      );
    });
    final verified = context.select((IntelligenceBloc bloc) {
      final state = bloc.state;
      return session &&
              source.account != null &&
              state.accountId == source.account
          ? (streak: state.intelligence.streak, clock: state.computedAt)
          : null;
    });
    final now = verified?.clock;
    final calendar =
        now != null &&
        StreakEngine.hasCalendarObservations(source.calendar, now: now);
    final dataKnown = now != null && (source.activity || calendar);
    final saved =
        (calendar && source.savedCalendar) ||
        (source.activity && source.savedActivity);
    final streak = dataKnown ? verified?.streak : null;

    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('home-current-streak'),
      padding: AppSpacing.cardPaddingInsets,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: AppSpacing.borderRadiusMd,
        border: Border.all(color: AppColors.streak.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.local_fire_department_rounded,
              color: AppColors.streakAccent,
              size: AppSpacing.iconSizeMedium,
            ),
          ),
          AppSpacing.vSpaceSm,
          Semantics(
            header: true,
            child: Text('CURRENT STREAK', style: theme.textTheme.labelLarge),
          ),
          AppSpacing.vSpaceXs,
          if (streak == null)
            Text(
              !session || source.account == null
                  ? 'Connect GitHub to track your streak.'
                  : source.loading
                  ? 'Checking for activity…'
                  : 'No activity data is available for a streak yet.',
            )
          else ...[
            Semantics(
              container: true,
              liveRegion: true,
              label: 'Current streak: ${_days(streak.currentStreak)}',
              excludeSemantics: true,
              child: Text(
                _days(streak.currentStreak),
                style: AppTypography.streakCounter.copyWith(fontSize: 24),
              ),
            ),
            AppSpacing.vSpaceXs,
            Text(
              streak.activeToday
                  ? 'Activity recorded today.'
                  : streak.currentStreak > 0
                  ? saved
                        ? 'Today’s work may be missing from the saved data.'
                        : 'No activity recorded today. Contribute to keep this run going.'
                  : 'No active streak in the available data.',
            ),
            AppSpacing.vSpaceXs,
            Text(
              saved
                  ? 'Includes saved GitHub data.'
                  : 'Based on loaded GitHub data.',
              style: theme.textTheme.bodySmall,
            ),
            ExpansionTile(
              key: ValueKey(source.account),
              title: const Text('Streak details'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              shape: const Border(),
              collapsedShape: const Border(),
              children: [
                Text('Longest observed run: ${_days(streak.longestStreak)}'),
                if (streak.lastActivityDate case final last?)
                  Text(
                    'Last recorded activity: ${MaterialLocalizations.of(context).formatFullDate(last)}',
                  ),
                AppSpacing.vSpaceXs,
                const Text(
                  'A streak counts consecutive days with recorded work. '
                  'Yesterday’s run stays open through today.',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _days(int count) => '$count ${count == 1 ? 'day' : 'days'}';
}
