import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../progress/presentation/bloc/intelligence_bloc.dart';

/// Level, XP and streak for the signed-in developer.
///
/// Values come from the derived [IntelligenceBloc] state — the same numbers the
/// Dashboard and Progress screens show. Before any GitHub data is available the
/// cards read `—` rather than inventing a level.
class ProfileStatsRow extends StatelessWidget {
  const ProfileStatsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BlocBuilder<IntelligenceBloc, IntelligenceState>(
      builder: (context, state) {
        final hasData = state.hasData;
        final level = state.intelligence.level;
        final xp = state.intelligence.xp;
        final streak = state.intelligence.streak;
        final hasStreak = state.intelligence.hasStreakEvidence;

        final cards = [
          _StatCard(
            label: 'Level',
            value: hasData ? '${level.level}' : null,
            subtext: hasData ? level.levelTitle : null,
            color: AppColors.secondaryAccent,
          ),
          _StatCard(
            label: 'XP',
            value: hasData ? '${xp.totalXp}' : null,
            subtext: hasData ? 'total earned' : null,
            color: AppColors.primaryAccent,
          ),
          _StatCard(
            label: 'Streak',
            value: hasStreak ? '${streak.currentStreak}' : null,
            subtext: hasStreak
                ? (streak.currentStreak == 1 ? 'day' : 'days')
                : null,
            color: AppColors.streakAccent,
          ),
        ];
        return LayoutBuilder(
          builder: (context, constraints) {
            // Keep the three-column overview at standard phone text sizes,
            // but give each value space when labels take up the entire row.
            final labelScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            if (constraints.maxWidth < 280 * labelScale) {
              return Column(
                key: const ValueKey('profile-stats-stacked'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: AppSpacing.md,
                        color: colorScheme.outline,
                      ),
                    cards[i],
                  ],
                ],
              );
            }
            return Row(
              key: const ValueKey('profile-stats-inline'),
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < cards.length; i++) ...[
                  if (i > 0)
                    Container(width: 1, height: 40, color: colorScheme.outline),
                  Expanded(child: cards[i]),
                ],
              ],
            );
          },
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String? value;
  final String? subtext;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.color,
    this.subtext,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final number = value;
    final detail = subtext;
    final announcement = number == null
        ? '$label unavailable'
        : detail == null
        ? '$label, $number'
        : '$label, $number $detail';

    return Semantics(
      key: ValueKey('profile-stat-$label'),
      container: true,
      excludeSemantics: true,
      label: announcement,
      child: Column(
        children: [
          Text(
            number ?? '—',
            style: AppTypography.monoMedium.copyWith(color: color),
          ),
          if (subtext != null) ...[
            AppSpacing.vSpaceXxs,
            Text(
              subtext!,
              textAlign: TextAlign.center,
              style: AppTypography.captionSmall.copyWith(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                fontSize: 10,
              ),
            ),
          ],
          AppSpacing.vSpaceXs,
          Text(
            label,
            style: AppTypography.labelMedium.copyWith(
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
