import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/domain.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../progress/presentation/bloc/intelligence_bloc.dart';
import '../../../progress/presentation/utils/daily_quest_evidence.dart';

/// A read-only spotlight for the next verifiable daily goal, with an inline
/// checklist of the actual daily requirements. Nothing here awards XP or
/// requests provider data.
class DashboardDailyQuestCard extends StatelessWidget {
  const DashboardDailyQuestCard({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.select((AuthBloc bloc) {
      final auth = bloc.state;
      return auth is AuthSessionState &&
              auth is! AuthSigningOut &&
              auth.user.uid != 'local-demo'
          ? auth.user.uid
          : null;
    });
    final source = context.select((IntegrationBloc bloc) {
      final state = bloc.state;
      final account = state.connection?.account;
      return (
        account:
            state.isConnected &&
                !state.isDisconnecting &&
                !state.needsDisconnectRetry &&
                account != null &&
                account.username.isNotEmpty
            ? '${account.providerId}:${account.username}'
            : null,
        calendar: state.contributions,
        savedCalendar: state.isContributionSaved,
        activity: state.hasActivitySnapshot,
        savedActivity: state.isActivitySaved,
        restoring: state.isBusy || state.phase == IntegrationPhase.unknown,
      );
    });
    final progress = context.select((IntelligenceBloc bloc) {
      final state = bloc.state;
      // Await the matching derivation. Integration may emit an account change
      // before the intelligence listener removes the old account's data.
      return session != null && state.accountId == source.account
          ? (
              quests: state.intelligence.quests,
              clock: state.computedAt,
              clearing: state.resetStatus == ProgressionResetStatus.clearing,
            )
          : null;
    });

    final theme = Theme.of(context);
    final now = progress?.clock;
    final calendar = source.calendar;
    final calendarToday = dailyQuestCalendarReportsToday(calendar, now);

    final activity = source.activity
        ? source.savedActivity
              ? _Evidence.savedActivity
              : _Evidence.loadedActivity
        : null;
    final calendarEvidence = calendarToday
        ? source.savedCalendar
              ? _Evidence.savedCalendar
              : _Evidence.loadedCalendar
        : null;

    final active = session != null && source.account != null;
    final clearing = progress?.clearing ?? false;
    final quests = <({QuestProgress quest, _Evidence? evidence})>[
      if (active && now != null && !clearing)
        for (final quest in progress!.quests)
          if (quest.definition.period == QuestPeriod.daily)
            (
              quest: quest,
              evidence:
                  (quest.definition.id == 'daily_contribution'
                      ? calendarEvidence ??
                            // The engine only falls back to public events
                            // when there is no usable calendar at all.
                            ((calendar?.dailyCounts.isEmpty ?? true)
                                ? activity
                                : null)
                      : activity) ??
                  (quest.isCompleted ? _Evidence.recorded : null),
            ),
    ];
    final next = quests
        .where((item) => item.evidence != null && !item.quest.isCompleted)
        .firstOrNull;
    final completedCount = quests
        .where((item) => item.quest.isCompleted)
        .length;
    final complete = quests.isNotEmpty && completedCount == quests.length;
    final someDone = completedCount > 0;
    final knownEvidence = quests.where((item) => item.evidence != null);
    final firstEvidence = knownEvidence.firstOrNull?.evidence;
    final evidence =
        next?.evidence ??
        (knownEvidence.every((item) => item.evidence == firstEvidence)
            ? firstEvidence
            : null);
    final headline = switch ((
      active,
      clearing,
      source.restoring,
      next,
      complete,
      someDone,
    )) {
      (false, _, true, _, _, _) => 'Loading today’s quest progress…',
      (false, _, false, _, _, _) => 'Connect GitHub to track today’s quests.',
      (true, true, _, _, _, _) => 'Clearing local quest history…',
      (_, _, _, final goal?, _, _) => goal.quest.definition.title,
      (_, _, _, _, true, _) => 'All daily quests complete.',
      (_, _, _, _, _, true) when activity == null =>
        'More quests need activity data.',
      (_, _, _, _, _, true) => 'More quests need GitHub data.',
      (_, _, true, _, _, _) => 'Loading today’s quest progress…',
      _ => 'Quest progress hasn’t loaded for today.',
    };

    return Container(
      key: const ValueKey('home-daily-quest'),
      padding: AppSpacing.cardPaddingInsets,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: AppSpacing.borderRadiusMd,
        border: Border.all(color: AppColors.quest.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Daily quest', style: theme.textTheme.labelLarge),
          ),
          AppSpacing.vSpaceXs,
          Text(headline, style: theme.textTheme.titleMedium),
          if (next case final goal?) ...[
            AppSpacing.vSpaceXxs,
            Text(goal.quest.definition.description),
            Text(
              '${goal.quest.progress} of ${goal.quest.target} · +${goal.quest.xpReward} XP',
            ),
          ],
          if (evidence != null) ...[
            AppSpacing.vSpaceXs,
            Text(evidence.label, style: theme.textTheme.bodySmall),
          ],
          if (knownEvidence.isNotEmpty) ...[
            AppSpacing.vSpaceXs,
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                '$completedCount of ${quests.length} daily quests confirmed complete',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
          if (quests.isNotEmpty) ...[
            AppSpacing.vSpaceXs,
            ExpansionTile(
              key: ValueKey((session, source.account)),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: const Text('Today’s quest details'),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Daily quests reset at local midnight.'),
                for (final item in quests) ...[
                  const Divider(),
                  Text(
                    item.quest.definition.title,
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(item.quest.definition.description),
                  Text(switch ((item.quest.isCompleted, item.evidence)) {
                    (true, _) => 'Completed',
                    (false, final _?) =>
                      '${item.quest.progress} of ${item.quest.target} · +${item.quest.xpReward} XP',
                    (false, null)
                        when item.quest.definition.id == 'daily_contribution' =>
                      'Waiting for today’s contribution data.',
                    (false, null) => 'Waiting for a public activity snapshot.',
                  }, style: theme.textTheme.bodySmall),
                  if (item.evidence case final source?)
                    Text(
                      'Evidence: ${source.shortLabel}',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

enum _Evidence {
  savedActivity(
    'Based on your saved public activity.',
    'saved public activity',
  ),
  loadedActivity(
    'Based on your loaded public activity.',
    'loaded public activity',
  ),
  savedCalendar(
    'Based on your saved contribution calendar.',
    'saved contribution calendar',
  ),
  loadedCalendar(
    'Based on your loaded contribution calendar.',
    'loaded contribution calendar',
  ),
  recorded('Based on your saved quest history.', 'saved quest history');

  const _Evidence(this.label, this.shortLabel);
  final String label;
  final String shortLabel;
}
