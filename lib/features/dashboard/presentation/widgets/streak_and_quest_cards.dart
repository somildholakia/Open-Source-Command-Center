import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../domain/domain.dart';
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
    final colorScheme = Theme.of(context).colorScheme;

    return BlocBuilder<IntelligenceBloc, IntelligenceState>(
      buildWhen: (previous, current) =>
          previous.intelligence.streak != current.intelligence.streak ||
          previous.hasData != current.hasData,
      builder: (context, state) {
        final streak = state.intelligence.streak;
        final days = streak.currentStreak;

        return Container(
          padding: AppSpacing.cardPaddingInsets,
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: AppSpacing.borderRadiusMd,
            border: Border.all(
              color: AppColors.streak.withValues(alpha: 0.35),
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResponsiveSummaryLine(
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: AppColors.streak.withValues(alpha: 0.15),
                      borderRadius: AppSpacing.borderRadiusSm,
                    ),
                    child: Icon(
                      Icons.local_fire_department_rounded,
                      color: AppColors.streakAccent,
                      size: AppSpacing.iconSizeMedium,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.streak.withValues(alpha: 0.12),
                      borderRadius: AppSpacing.borderRadiusFull,
                    ),
                    child: Text(
                      _statusLabel(streak),
                      style: AppTypography.captionSmall.copyWith(
                        color: AppColors.streakAccent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              AppSpacing.vSpaceSm,
              Text(
                'CURRENT STREAK',
                style: AppTypography.labelSmall.copyWith(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                  letterSpacing: 0.5,
                ),
              ),
              AppSpacing.vSpaceXxs,
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '$days',
                    style: AppTypography.streakCounter.copyWith(fontSize: 32),
                  ),
                  AppSpacing.hSpaceXs,
                  Text(
                    days == 1 ? 'DAY' : 'DAYS',
                    style: AppTypography.monoSmall.copyWith(
                      color: AppColors.streakAccent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              AppSpacing.vSpaceXs,
              Text(
                _message(streak),
                style: AppTypography.captionMedium.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _statusLabel(StreakStats streak) {
    if (streak.activeToday) return 'ACTIVE TODAY';
    if (streak.currentStreak > 0) return 'KEEP IT ALIVE';
    return 'READY';
  }

  static String _message(StreakStats streak) {
    if (streak.activeToday) {
      return 'Logged today — longest run so far: ${streak.longestStreak} '
          '${streak.longestStreak == 1 ? 'day' : 'days'}.';
    }
    if (streak.currentStreak > 0) {
      return 'Contribute today to keep your streak alive.';
    }
    return 'Make your first contribution today to ignite your streak.';
  }
}
