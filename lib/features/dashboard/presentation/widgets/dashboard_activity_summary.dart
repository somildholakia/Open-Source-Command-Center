import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../domain/domain.dart';
import '../../../activity/presentation/widgets/activity_item.dart';
import '../../../activity/presentation/widgets/activity_type_badge.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';

/// A compact snapshot of the current account's loaded public activities.
/// All values are derived from the normalized, cached provider feed.
class DashboardActivitySummary extends StatelessWidget {
  const DashboardActivitySummary({super.key});

  static bool _hasActiveAccount(IntegrationState state) =>
      state.isConnected &&
      state.connection?.account != null &&
      !state.isDisconnecting &&
      !state.needsDisconnectRetry;

  static void _openActivity(BuildContext context, ConnectedAccount account) {
    final current = context.read<IntegrationBloc>().state;
    final identity = current.connection?.account;
    // A stale card tapped before rebuild cannot open for a different account.
    if (!_hasActiveAccount(current) ||
        identity?.providerId != account.providerId ||
        identity?.username.toLowerCase() != account.username.toLowerCase() ||
        !current.hasActivitySnapshot) {
      return;
    }
    context.go(AppRouter.activity);
  }

  static void _retryActivity(BuildContext context, ConnectedAccount account) {
    final integration = context.read<IntegrationBloc>();
    final current = integration.state;
    if (!_hasActiveAccount(current) ||
        current.connection?.account != account ||
        current.isBusy ||
        current.activityFailure == null) {
      return;
    }
    integration.add(const IntegrationDataRefreshRequested());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BlocBuilder<IntegrationBloc, IntegrationState>(
      buildWhen: (previous, current) =>
          previous.phase != current.phase ||
          previous.connection?.account != current.connection?.account ||
          previous.activities != current.activities ||
          previous.hasActivitySnapshot != current.hasActivitySnapshot ||
          previous.isActivitySaved != current.isActivitySaved ||
          previous.activityFailure != current.activityFailure ||
          previous.isDisconnecting != current.isDisconnecting ||
          previous.needsDisconnectRetry != current.needsDisconnectRetry ||
          previous.isBusy != current.isBusy,
      builder: (context, state) {
        final account = state.connection?.account;
        if (account == null || !_hasActiveAccount(state)) {
          return const SizedBox.shrink();
        }

        final updateStatus = switch ((
          state.hasActivitySnapshot,
          state.isBusy,
          state.activityFailure,
        )) {
          (true, true, _) => 'Checking GitHub for activity updates…',
          (false, true, _) => 'Loading your recent activity…',
          (_, false, final failure?) => failureMessage(failure),
          (false, false, null) => 'Recent activity has not loaded yet.',
          _ => null,
        };
        final recent = state.hasActivitySnapshot
            ? state.activities.take(5).toList(growable: false)
            : const <DeveloperActivity>[];
        final preview = recent.take(3).toList(growable: false);
        final loadedEvents = state.activities.length;
        final metricCoverage = recent.length == loadedEvents
            ? 'Counts use ${recent.length} loaded public ${recent.length == 1 ? 'event' : 'events'}.'
            : 'Counts use ${recent.length} of $loadedEvents loaded public events.';
        final pullRequests = recent
            .where(
              (event) =>
                  event.type == DeveloperActivityType.pullRequestOpened ||
                  event.type == DeveloperActivityType.pullRequestMerged,
            )
            .length;
        final issuesClosed = recent
            .where((event) => event.type == DeveloperActivityType.issueClosed)
            .length;

        return Container(
          width: double.infinity,
          padding: AppSpacing.cardPaddingLargeInsets,
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFB9F2E6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      color: Color(0xFF00695C),
                    ),
                  ),
                  AppSpacing.hSpaceSm,
                  Expanded(
                    child: Text(
                      'YOUR ACTIVITY SNAPSHOT',
                      style: AppTypography.labelLarge.copyWith(
                        color: scheme.onSurface,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  if (state.isBusy && !state.hasActivitySnapshot)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              AppSpacing.vSpaceMd,
              if (state.hasActivitySnapshot) ...[
                Text(
                  state.isActivitySaved
                      ? 'Saved activity on this device'
                      : 'Synced activity',
                  style: AppTypography.captionSmall.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                AppSpacing.vSpaceSm,
              ],
              if (updateStatus != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    updateStatus,
                    style: AppTypography.bodySmall.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                AppSpacing.vSpaceSm,
              ],
              if (!state.isBusy && state.activityFailure != null)
                OutlinedButton(
                  onPressed: () => _retryActivity(context, account),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  child: const Text('Retry activity refresh'),
                ),
              if (state.hasActivitySnapshot && recent.isEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    state.isActivitySaved
                        ? 'The saved feed contains no public events.'
                        : 'No recent public events were reported.',
                    style: AppTypography.bodySmall.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else if (recent.isNotEmpty) ...[
                Text(
                  metricCoverage,
                  style: AppTypography.bodySmall.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                AppSpacing.vSpaceXs,
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    _ActivityMetric(
                      label: 'Pull requests',
                      value: pullRequests,
                      accent: const Color(0xFF6C4CE8),
                    ),
                    _ActivityMetric(
                      label: 'Issues closed',
                      value: issuesClosed,
                      accent: AppColors.successAccent,
                    ),
                    _ActivityMetric(
                      label: 'Events in snapshot',
                      value: recent.length,
                      accent: const Color(0xFFFF8A4C),
                    ),
                  ],
                ),
                AppSpacing.vSpaceLg,
                Column(
                  key: const ValueKey('home-recent-activity-preview'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Recent events',
                        style: AppTypography.labelLarge.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    AppSpacing.vSpaceXs,
                    if (preview.length < loadedEvents) ...[
                      Text(
                        'Showing ${preview.length} of $loadedEvents loaded public events.',
                        style: AppTypography.bodySmall.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      AppSpacing.vSpaceXs,
                    ],
                    for (final event in preview)
                      _RecentActivityRow(event: event),
                  ],
                ),
              ],
              if (state.hasActivitySnapshot)
                TextButton.icon(
                  onPressed: () => _openActivity(context, account),
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: Text(
                    recent.isEmpty
                        ? 'View activity status'
                        : 'View loaded activity',
                  ),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _RecentActivityRow extends StatelessWidget {
  const _RecentActivityRow({required this.event});

  final DeveloperActivity event;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final kind = activityTypeFromDomain(event.type);
    final metadata = [
      kind.label,
      if (event.repository.isNotEmpty) event.repository,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: [event.title, ...metadata].join(', '),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ActivityTypeBadge(type: kind, size: 26),
            AppSpacing.hSpaceSm,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    metadata.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.captionSmall.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityMetric extends StatelessWidget {
  const _ActivityMetric({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final int value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = accent.withValues(alpha: 0.10);
    final paintedFill = Color.alphaBlend(fill, scheme.surface);
    Color ink(Color preferred) =>
        AppColors.hasSufficientContrast(
          Color.alphaBlend(preferred, paintedFill),
          paintedFill,
        )
        ? preferred
        : scheme.onSurface;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$label: $value',
      child: Container(
        constraints: const BoxConstraints(minWidth: 104),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent.withValues(alpha: 0.32)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$value',
              style: AppTypography.monoLarge.copyWith(
                color: ink(accent),
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: AppTypography.captionSmall.copyWith(
                color: ink(scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
