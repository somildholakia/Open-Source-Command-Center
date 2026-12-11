import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../domain/domain.dart';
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
          previous.hasRepositorySnapshot != current.hasRepositorySnapshot ||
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

        final showingSavedAfterFailure =
            state.isConnected &&
            !state.isDisconnecting &&
            !state.needsDisconnectRetry &&
            !state.isBusy &&
            state.isRepositorySaved &&
            state.repositories.isNotEmpty &&
            state.repositoryFailure != null;
        final caption = Text(
          showingSavedAfterFailure ? 'SAVED' : jobLabel(state),
          style: AppTypography.captionSmall.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        );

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
                        if (showingSavedAfterFailure)
                          Tooltip(
                            message: 'Repository refresh failed. Showing saved repositories.',
                            child: caption,
                          )
                        else
                          caption,
                      ],
                    ),
                    AppSpacing.vSpaceSm,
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
    if (state.repositories.isNotEmpty) return 'MOST RECENT';
    if (state.hasRepositorySnapshot) return 'NONE FOUND';
    if (state.isBusy) return 'LOADING…';
    return 'UNAVAILABLE';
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
    // Only a repository response or saved page can establish that it is empty.
    final failure = state.repositoryFailure;
    final checkingFirstPage = !state.hasRepositorySnapshot && state.isBusy;
    final canRetry =
        !state.hasRepositorySnapshot &&
        !state.isBusy &&
        state.failure != null &&
        !state.isDisconnecting &&
        !state.needsDisconnectRetry;
    final status = switch (failure) {
      null => 'Repository list unavailable.',
      AuthenticationFailed() =>
        'Repository list unavailable. Authorization failed. Please try again.',
      NetworkUnavailable() =>
        'Repository list unavailable. ${failureMessage(const NetworkUnavailable())}',
      _ => 'Repository list unavailable. ${failureMessage(failure)}',
    };
    return SliverToBoxAdapter(
      child: state.hasRepositorySnapshot
          ? const _MessageCard(
              icon: Icons.folder_off_rounded,
              message: 'No repositories were reported in the loaded page.',
            )
          : checkingFirstPage
          ? const _MessageCard(
              icon: Icons.folder_rounded,
              message: 'Loading repositories…',
            )
          : _MessageCard(
              icon: Icons.error_outline_rounded,
              message: status,
              isError: true,
              actionLabel: canRetry ? 'Retry repository refresh' : null,
              onAction: canRetry
                  ? () => context.read<IntegrationBloc>().add(
                      const IntegrationDataRefreshRequested(),
                    )
                  : null,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: AppSpacing.iconSizeSmall, color: color),
              AppSpacing.hSpaceXs,
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: AppTypography.bodySmall.copyWith(color: color),
                  ),
                ),
              ),
            ],
          ),
          if (actionLabel != null)
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}
