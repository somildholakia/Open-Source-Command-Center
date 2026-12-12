import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/intelligence/level_system.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../bloc/intelligence_bloc.dart';

/// A read-only path backed by the active account's current tracked XP.
class ProgressMilestonesCard extends StatelessWidget {
  const ProgressMilestonesCard({super.key});

  @override
  Widget build(BuildContext context) {
    final hasRealSession = context.select((AuthBloc bloc) {
      final state = bloc.state;
      return state is AuthSessionState &&
          state is! AuthSigningOut &&
          state.user.uid != 'local-demo';
    });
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
        account: '${account.providerId}:${account.username}',
        incomplete: state.isBusy || state.isStale,
      );
    });
    final progress = context.select((IntelligenceBloc bloc) {
      final state = bloc.state;
      return (
        account: state.accountId,
        available: state.connected && state.hasData,
        incomplete: state.busy || state.isStale,
        xp: state.intelligence.level.totalXp,
      );
    });
    if (!hasRealSession ||
        source == null ||
        !progress.available ||
        progress.account != source.account) {
      return const SizedBox.shrink();
    }

    final milestones = LevelSystem.milestonesForXp(progress.xp);
    final nearest = milestones.indexWhere((milestone) => !milestone.reached);
    final next = nearest < 0 ? null : milestones[nearest];
    final number = MaterialLocalizations.of(context).formatDecimal;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Card(
        key: const ValueKey('progress-level-milestones'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: AppSpacing.cardPaddingInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text('Level milestones', style: theme.titleMedium),
              ),
              Text(
                source.incomplete || progress.incomplete
                    ? 'Saved or incomplete progress'
                    : 'Loaded progress',
                style: theme.bodySmall,
              ),
              AppSpacing.vSpaceSm,
              if (next == null)
                const Text('All level milestones reached.')
              else ...[
                Text(
                  'Next: Level ${next.level} · ${next.title}',
                  style: theme.titleSmall,
                ),
                Text(
                  '${number(next.remainingXp)} XP to go · '
                  '${number(next.requiredXp)} XP target',
                ),
                AppSpacing.vSpaceXs,
                LinearProgressIndicator(
                  key: const ValueKey('next-milestone-xp-progress'),
                  value: (progress.xp / next.requiredXp).clamp(0.0, 1.0),
                  borderRadius: AppSpacing.borderRadiusSm,
                  semanticsLabel:
                      'XP progress toward Level ${next.level}: '
                      '${number(progress.xp)} of ${number(next.requiredXp)} XP',
                  semanticsValue:
                      '${(progress.xp * 100 ~/ next.requiredXp).clamp(0, 100)}',
                ),
              ],
              ExpansionTile(
                key: ValueKey('milestones-${source.account}'),
                title: const Text('View milestone path'),
                tilePadding: EdgeInsets.zero,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                shape: const Border(),
                collapsedShape: const Border(),
                children: [
                  Text('Current tracked XP: ${number(progress.xp)}'),
                  AppSpacing.vSpaceXs,
                  for (final (index, milestone) in milestones.indexed)
                    _MilestonePathRow(
                      level: milestone.level,
                      title: milestone.title,
                      targetXp: number(milestone.requiredXp),
                      status: milestone.reached
                          ? 'Reached'
                          : index == nearest
                          ? 'Next'
                          : 'Upcoming',
                    ),
                  const Text(
                    'These checkpoints use your current tracked XP. They can '
                    'change as your activity window changes and do not award XP.',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A single screen-reader stop keeps the status associated with its checkpoint.
class _MilestonePathRow extends StatelessWidget {
  const _MilestonePathRow({
    required this.level,
    required this.title,
    required this.targetXp,
    required this.status,
  });

  final int level;
  final String title;
  final String targetXp;
  final String status;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: 'Level $level, $title. $status. $targetXp XP target.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Level $level · $title',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text('$status · $targetXp XP'),
          ],
        ),
      ),
    );
  }
}
