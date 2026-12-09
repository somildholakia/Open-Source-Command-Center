import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../activity/presentation/repository_activity_scope.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';
import '../../../repositories/presentation/widgets/repository_explorer.dart';

/// Dashboard section listing the developer's most recently updated
/// repositories from the connected provider.
///
/// Renders nothing while disconnected (the connect hero covers that), and
/// handles loading, empty and error states explicitly. All data comes from
/// [IntegrationBloc] — no provider or API access here.
class DashboardRepositoriesSection extends StatelessWidget {
  const DashboardRepositoriesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BlocBuilder<IntegrationBloc, IntegrationState>(
      buildWhen: (previous, current) =>
          previous.phase != current.phase ||
          previous.repositories != current.repositories ||
          previous.connection?.account?.username !=
              current.connection?.account?.username ||
          previous.connection?.account?.providerId !=
              current.connection?.account?.providerId ||
          previous.isLoadingData != current.isLoadingData ||
          previous.isDisconnecting != current.isDisconnecting ||
          previous.needsDisconnectRetry != current.needsDisconnectRetry ||
          previous.failure != current.failure ||
          previous.repositoryFailure != current.repositoryFailure ||
          previous.isRepositorySaved != current.isRepositorySaved ||
          previous.isBusy != current.isBusy,
      builder: (context, state) {
        // Nothing to show until a provider is connected.
        if (state.phase == IntegrationPhase.preview ||
            state.phase == IntegrationPhase.disconnected ||
            state.phase == IntegrationPhase.unknown ||
            state.phase == IntegrationPhase.connecting ||
            state.phase == IntegrationPhase.expired) {
          return const SliverToBoxAdapter();
        }

        // Self-spacing: the section disappears entirely while disconnected,
        // so the dashboard must not leave a doubled gap behind it.
        return SliverPadding(
          padding: const EdgeInsets.only(top: AppSpacing.lg),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'REPOSITORIES',
                            style: AppTypography.labelLarge.copyWith(
                              color: colorScheme.onSurface,
                              letterSpacing: 0.5,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        AppSpacing.hSpaceXs,
                        Text(
                          jobLabel(state),
                          style: AppTypography.captionSmall.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.vSpaceSm,
                    if (state.isConnected &&
                        !state.isDisconnecting &&
                        !state.needsDisconnectRetry &&
                        !state.isBusy &&
                        state.isRepositorySaved &&
                        state.repositories.isNotEmpty &&
                        state.repositoryFailure != null) ...[
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(
                            'Repository refresh failed. Showing saved repositories.',
                            style: AppTypography.bodySmall.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      AppSpacing.vSpaceSm,
                    ],
                  ],
                ),
              ),
              _body(context, state),
            ],
          ),
        );
      },
    );
  }

  /// Caption reflecting the section's current data condition.
  static String jobLabel(IntegrationState state) {
    if (state.isLoadingData && state.repositories.isEmpty) return 'LOADING…';
    if (state.repositories.isEmpty) return 'NONE FOUND';
    return 'MOST RECENT';
  }

  Widget _body(BuildContext context, IntegrationState state) {
    if (state.repositories.isNotEmpty) {
      final account = state.connection?.account;
      return RepositoryExplorer(
        key: ValueKey((account?.providerId, account?.username)),
        repositories: state.repositories,
        onViewActivity:
            account == null || !state.isConnected || state.isDisconnecting
            ? null
            : (repo) async {
                final scope = RepositoryActivityScope(
                  repository: repo.fullName,
                  providerId: account.providerId,
                  username: account.username,
                );
                // A cached row can be tapped before a pending UI rebuild.
                // Never carry it into a replacement or disconnecting account.
                final current = context.read<IntegrationBloc>().state;
                if (!current.isConnected ||
                    current.isDisconnecting ||
                    !scope.belongsTo(current.connection?.account) ||
                    !current.repositories.any(
                      (loaded) =>
                          loaded.id == repo.id &&
                          loaded.fullName == repo.fullName,
                    )) {
                  return;
                }
                await context.push<void>(AppRouter.activity, extra: scope);
              },
      );
    }
    // Non-list states are ordinary boxes in the same viewport.
    return SliverToBoxAdapter(
      child: state.isLoadingData
          ? const _MessageCard(
              icon: Icons.folder_rounded,
              message: 'Loading repositories…',
            )
          : state.failure != null
          ? _MessageCard(
              icon: Icons.error_outline_rounded,
              message: failureMessage(state.failure!),
              isError: true,
              actionLabel: 'Retry',
              onAction: () => context.read<IntegrationBloc>().add(
                const IntegrationDataRefreshRequested(),
              ),
            )
          : const _MessageCard(
              icon: Icons.folder_off_rounded,
              message: 'No repositories found for this account.',
            ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  final IconData icon;
  final String message;
  final bool isError;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _MessageCard({
    required this.icon,
    required this.message,
    this.isError = false,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = isError ? colorScheme.error : colorScheme.onSurfaceVariant;

    return Container(
      width: double.infinity,
      padding: AppSpacing.cardPaddingInsets,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: AppSpacing.borderRadiusMd,
        border: Border.all(
          color: isError
              ? colorScheme.error.withValues(alpha: 0.4)
              : colorScheme.outline.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: AppSpacing.iconSizeSmall, color: color),
          AppSpacing.hSpaceXs,
          Expanded(
            child: Text(
              message,
              style: AppTypography.bodySmall.copyWith(color: color),
            ),
          ),
          if (actionLabel != null) ...[
            AppSpacing.hSpaceXs,
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
