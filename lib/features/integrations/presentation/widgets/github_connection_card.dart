import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/time_ago.dart';
import '../../../../core/widgets/provider_avatar.dart';
import '../../../../domain/domain.dart';
import '../bloc/integration_bloc.dart';
import '../utils/failure_message.dart';
import 'github_authorization_prompt_card.dart';

/// Profile card that reflects the real GitHub provider connection.
///
/// Renders one of the [IntegrationPhase] states:
/// - disconnected: "Connect GitHub" CTA
/// - connecting: device-flow prompt ([GitHubAuthorizationPromptCard])
/// - connected: GitHub account summary, refresh + disconnect actions
/// - expired: authorization revoked, reconnect CTA
/// - error: typed failure message with retry
///
/// Contains no provider/API code — all data and actions go through
/// [IntegrationBloc].
class GithubConnectionCard extends StatefulWidget {
  const GithubConnectionCard({super.key});

  @override
  State<GithubConnectionCard> createState() => _GithubConnectionCardState();
}

class _GithubConnectionCardState extends State<GithubConnectionCard> {
  bool _disconnectConfirmationOpen = false;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<IntegrationBloc, IntegrationState>(
      builder: (context, state) {
        if (state.isDisconnecting) {
          return _CardShell(
            icon: Icons.link_off_rounded,
            title: 'GitHub',
            subtitle: 'Removing access from this device',
            child: Semantics(
              liveRegion: true,
              child: const Text('Disconnecting GitHub…'),
            ),
          );
        }
        switch (state.phase) {
          case IntegrationPhase.preview:
            return const _CardShell(
              icon: Icons.lock_outline_rounded,
              title: 'GitHub',
              subtitle: 'GitHub is disabled in local preview.',
            );
          case IntegrationPhase.unknown:
            // No indeterminate spinner here: this phase is a quick local
            // check, and an always-animating indicator would keep the screen
            // permanently "busy" (and break pump-and-settle in tests).
            return const _CardShell(
              icon: Icons.code_rounded,
              title: 'GitHub',
              subtitle: 'Checking connection…',
            );
          case IntegrationPhase.connecting:
            return const GitHubAuthorizationPromptCard();
          case IntegrationPhase.disconnected:
            return const _DisconnectedCard();
          case IntegrationPhase.connected:
            return _ConnectedCard(
              state: state,
              onDisconnect: _confirmDisconnect,
            );
          case IntegrationPhase.expired:
            return const _ExpiredCard();
          case IntegrationPhase.error:
            return _ErrorCard(failure: state.failure);
        }
      },
    );
  }

  Future<void> _confirmDisconnect(ConnectedAccount displayedAccount) async {
    if (!mounted || _disconnectConfirmationOpen) return;
    final context = this.context;
    final bloc = context.read<IntegrationBloc>();
    final confirmation = bloc.disconnectConfirmationFor(displayedAccount);
    if (confirmation == null) return;
    bool? confirmed;
    _disconnectConfirmationOpen = true;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => BlocBuilder<IntegrationBloc, IntegrationState>(
          bloc: bloc,
          builder: (_, _) {
            final allowed = bloc.canConfirmDisconnect(confirmation);
            return AlertDialog(
              scrollable: true,
              title: const Text('Disconnect GitHub?'),
              content: allowed
                  ? Text(
                      'Remove access for @${confirmation.username} and clear '
                      'that account’s local GitHub data. You can reconnect any time.',
                    )
                  : Semantics(
                      liveRegion: true,
                      child: const Text(
                        'This disconnect confirmation is no longer valid.',
                      ),
                    ),
              actions: [
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () {
                    if (!dialogContext.mounted ||
                        ModalRoute.of(dialogContext)?.isCurrent != true) {
                      return;
                    }
                    Navigator.of(dialogContext).pop(false);
                  },
                  child: Text(allowed ? 'Cancel' : 'Close'),
                ),
                if (allowed)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () {
                      // A queued tap must not pop a newer route or authorize
                      // removal for a connection that was not in this dialog.
                      if (!dialogContext.mounted ||
                          ModalRoute.of(dialogContext)?.isCurrent != true ||
                          !bloc.canConfirmDisconnect(confirmation)) {
                        return;
                      }
                      Navigator.of(dialogContext).pop(true);
                    },
                    child: const Text('Disconnect'),
                  ),
              ],
            );
          },
        ),
      );
    } finally {
      _disconnectConfirmationOpen = false;
    }
    if (confirmed != true ||
        !context.mounted ||
        !bloc.canConfirmDisconnect(confirmation)) {
      return;
    }
    bloc.add(IntegrationDisconnectRequested(confirmation: confirmation));
  }
}

// -----------------------------------------------------------------------------
// Shared shell
// -----------------------------------------------------------------------------

class _CardShell extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? child;

  const _CardShell({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: AppSpacing.cardPaddingLargeInsets,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: AppSpacing.borderRadiusLg,
        border: Border.all(color: colorScheme.outline.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.xs),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: AppSpacing.borderRadiusSm,
                ),
                child: Icon(
                  icon,
                  color: colorScheme.primary,
                  size: AppSpacing.iconSizeMedium,
                ),
              ),
              AppSpacing.hSpaceSm,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.titleSmall.copyWith(
                        color: colorScheme.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    AppSpacing.vSpaceXxs,
                    Text(
                      subtitle,
                      style: AppTypography.bodySmall.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (child != null) ...[AppSpacing.vSpaceMd, child!],
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Disconnected
// -----------------------------------------------------------------------------

class _DisconnectedCard extends StatelessWidget {
  const _DisconnectedCard();

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      icon: Icons.link_rounded,
      title: 'GitHub',
      subtitle: 'Not connected',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Connect your GitHub account to replace sample data with your '
            'real repositories, activity, and contributions.',
            style: AppTypography.bodySmall.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          AppSpacing.vSpaceMd,
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => context.read<IntegrationBloc>().add(
                const IntegrationConnectRequested(),
              ),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text(
                'Connect GitHub',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Connected
// -----------------------------------------------------------------------------

class _ConnectedCard extends StatelessWidget {
  final IntegrationState state;

  final ValueChanged<ConnectedAccount> onDisconnect;

  const _ConnectedCard({required this.state, required this.onDisconnect});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final account = state.connection?.account;
    final profile = state.profile;
    final username = account?.username ?? profile?.username ?? 'github';
    final avatarUrl = account?.avatarUrl ?? profile?.avatarUrl;
    final lastSyncedAt = state.connection?.lastSyncedAt;
    // A stored credential only makes the account connected. It says nothing
    // about whether the latest refresh completed or the device is online.
    final syncStatus = switch ((state.isBusy, state.isStale, lastSyncedAt)) {
      (true, _, _) => 'Checking GitHub for updates…',
      (false, true, _) => 'Latest GitHub sync incomplete',
      (false, false, null) => 'No complete sync yet',
      _ => 'GitHub data synced',
    };

    return _CardShell(
      icon: Icons.link_rounded,
      title: 'GitHub',
      subtitle: 'Connected',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProviderAvatar(
                imageUrl: avatarUrl,
                fallbackText: username,
                size: AppSpacing.avatarSizeMedium,
              ),
              AppSpacing.hSpaceSm,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '@$username',
                      style: AppTypography.titleSmall.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                    if (profile?.effectiveDisplayName != null &&
                        profile!.effectiveDisplayName.isNotEmpty)
                      Text(
                        profile.effectiveDisplayName,
                        style: AppTypography.captionMedium.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (profile != null) ...[
            AppSpacing.vSpaceSm,
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              children: [
                _StatPill(
                  label: 'Repos',
                  value: '${profile.publicRepositoryCount}',
                ),
                _StatPill(
                  label: 'Followers',
                  value: '${profile.followersCount}',
                ),
              ],
            ),
          ],
          AppSpacing.vSpaceSm,
          Semantics(
            liveRegion: true,
            child: Text(
              syncStatus,
              style: AppTypography.bodySmall.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
          ),
          if (lastSyncedAt != null || state.isStale) ...[
            AppSpacing.vSpaceXxs,
            Text(
              lastSyncedAt == null
                  ? 'No complete sync yet'
                  : 'Last complete sync ${formatTimeAgo(lastSyncedAt)}',
              style: AppTypography.captionSmall.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (state.failure != null) ...[
            AppSpacing.vSpaceXs,
            Text(
              failureMessage(state.failure!),
              style: AppTypography.captionSmall.copyWith(
                color: colorScheme.error,
              ),
            ),
          ],
          AppSpacing.vSpaceMd,
          // Side-by-side actions on normal phones; stacked when the card is
          // too narrow for two buttons.
          LayoutBuilder(
            builder: (context, constraints) {
              final refreshButton = OutlinedButton.icon(
                onPressed: state.isBusy
                    ? null
                    : () => context.read<IntegrationBloc>().add(
                        const IntegrationDataRefreshRequested(),
                      ),
                icon: state.isBusy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  state.isBusy ? 'Syncing…' : 'Refresh',
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              );
              final disconnectButton = TextButton.icon(
                onPressed: account == null || account.username.isEmpty
                    ? null
                    : () => onDisconnect(account),
                icon: const Icon(Icons.link_off_rounded, size: 18),
                label: const Text(
                  'Disconnect',
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              );

              if (constraints.maxWidth < 260) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    refreshButton,
                    AppSpacing.vSpaceXs,
                    disconnectButton,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: refreshButton),
                  AppSpacing.hSpaceSm,
                  Expanded(child: disconnectButton),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  final String label;
  final String value;

  const _StatPill({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: AppSpacing.borderRadiusSm,
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$value ',
              style: AppTypography.captionMedium.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            TextSpan(
              text: label,
              style: AppTypography.captionSmall.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Expired / error
// -----------------------------------------------------------------------------

class _ExpiredCard extends StatelessWidget {
  const _ExpiredCard();

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      icon: Icons.link_off_rounded,
      title: 'GitHub',
      subtitle: 'Authorization expired',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            failureMessage(const AuthorizationExpired()),
            style: AppTypography.bodySmall.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          AppSpacing.vSpaceMd,
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => context.read<IntegrationBloc>().add(
                const IntegrationConnectRequested(),
              ),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('Reconnect GitHub'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final ProviderFailure? failure;

  const _ErrorCard({this.failure});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final retryDisconnect = failure is CredentialRemovalFailed;

    return _CardShell(
      icon: Icons.error_outline_rounded,
      title: 'GitHub',
      subtitle: retryDisconnect
          ? 'Disconnect not completed'
          : 'Connection problem',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: retryDisconnect,
            child: Text(
              failure == null
                  ? 'Something went wrong. Please try again.'
                  : failureMessage(failure!),
              style: AppTypography.bodySmall.copyWith(color: colorScheme.error),
            ),
          ),
          AppSpacing.vSpaceMd,
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => context.read<IntegrationBloc>().add(
                retryDisconnect
                    ? const IntegrationDisconnectRequested()
                    : const IntegrationConnectRequested(),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(retryDisconnect ? 'Retry disconnect' : 'Try again'),
            ),
          ),
        ],
      ),
    );
  }
}
