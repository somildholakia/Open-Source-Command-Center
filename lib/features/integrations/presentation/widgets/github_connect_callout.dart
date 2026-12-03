import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/status_message_card.dart';
import '../../../../domain/domain.dart';
import '../bloc/integration_bloc.dart';
import '../utils/failure_message.dart';

/// Compact "connect GitHub" callout used by screens that are not connected.
///
/// Shows a title, an explanatory line, and a primary connect action; when the
/// last attempt failed (or authorization expired) the typed failure copy and a
/// retry label are shown instead. Actions dispatch through [IntegrationBloc].
class GithubConnectCallout extends StatelessWidget {
  final String title;
  final String message;
  final IconData icon;

  const GithubConnectCallout({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.link_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BlocBuilder<IntegrationBloc, IntegrationState>(
      buildWhen: (previous, current) =>
          previous.phase != current.phase ||
          previous.failure != current.failure ||
          previous.isDisconnecting != current.isDisconnecting,
      builder: (context, state) {
        if (state.phase == IntegrationPhase.preview) {
          return const StatusMessageCard(
            icon: Icons.lock_outline_rounded,
            message: 'GitHub is disabled in local preview.',
          );
        }
        final isDisconnecting = state.isDisconnecting;
        final failed =
            state.phase == IntegrationPhase.error && !isDisconnecting;
        final retryDisconnect = state.needsDisconnectRetry;
        final expired = state.phase == IntegrationPhase.expired;
        final bodyText = isDisconnecting
            ? 'Removing GitHub access from this device. This does not start a new GitHub sign-in.'
            : failed && state.failure != null
            ? failureMessage(state.failure!)
            : expired
            ? failureMessage(const AuthorizationExpired())
            : message;

        return Container(
          width: double.infinity,
          padding: AppSpacing.cardPaddingLargeInsets,
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: AppSpacing.borderRadiusLg,
            border: Border.all(
              color: (failed ? colorScheme.error : colorScheme.primary)
                  .withValues(alpha: 0.35),
            ),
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
                      failed ? Icons.error_outline_rounded : icon,
                      color: failed ? colorScheme.error : colorScheme.primary,
                      size: AppSpacing.iconSizeMedium,
                    ),
                  ),
                  AppSpacing.hSpaceSm,
                  Expanded(
                    child: Text(
                      isDisconnecting
                          ? 'REMOVING GITHUB ACCESS'
                          : retryDisconnect
                          ? 'DISCONNECT NOT COMPLETED'
                          : failed
                          ? 'GITHUB UNAVAILABLE'
                          : title,
                      style: AppTypography.headingSmall.copyWith(
                        color: colorScheme.onSurface,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              AppSpacing.vSpaceXs,
              Text(
                bodyText,
                style: AppTypography.bodySmall.copyWith(
                  color: failed
                      ? colorScheme.error
                      : colorScheme.onSurfaceVariant,
                ),
              ),
              AppSpacing.vSpaceMd,
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: isDisconnecting
                      ? null
                      : () => context.read<IntegrationBloc>().add(
                          retryDisconnect
                              ? const IntegrationDisconnectRequested()
                              : const IntegrationConnectRequested(),
                        ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: Icon(
                    isDisconnecting
                        ? Icons.link_off_rounded
                        : failed || expired
                        ? Icons.refresh_rounded
                        : Icons.link_rounded,
                    size: 18,
                  ),
                  label: isDisconnecting
                      ? Semantics(
                          liveRegion: true,
                          child: const Text('Disconnecting GitHub…'),
                        )
                      : Text(
                          retryDisconnect
                              ? 'Retry disconnect'
                              : failed
                              ? 'Try Again'
                              : expired
                              ? 'Reconnect GitHub'
                              : 'Connect GitHub',
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
