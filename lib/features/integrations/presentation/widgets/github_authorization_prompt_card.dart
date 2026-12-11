import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../domain/providers/connection_prompt.dart';
import '../bloc/integration_bloc.dart';
import '../utils/failure_message.dart';

/// Card displayed while a GitHub device-flow authorization is in progress.
///
/// Shows the user code to enter at the verification URL plus a shortcut to
/// open the browser. Dispatches cancel through [IntegrationBloc].
class GitHubAuthorizationPromptCard extends StatefulWidget {
  const GitHubAuthorizationPromptCard({super.key});

  @override
  State<GitHubAuthorizationPromptCard> createState() =>
      _GitHubAuthorizationPromptCardState();
}

class _GitHubAuthorizationPromptCardState
    extends State<GitHubAuthorizationPromptCard>
    with WidgetsBindingObserver {
  bool _copying = false;
  ({ConnectionPrompt prompt, String message})? _copyResult;
  bool _openingVerification = false;
  ConnectionPrompt? _failedVerificationPrompt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<IntegrationBloc>().add(
        const IntegrationAuthorizationResumeRequested(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BlocBuilder<IntegrationBloc, IntegrationState>(
      buildWhen: (previous, current) =>
          previous.prompt != current.prompt ||
          previous.phase != current.phase ||
          previous.isCancellingAuthorization !=
              current.isCancellingAuthorization ||
          previous.failure != current.failure,
      builder: (context, state) {
        final prompt = state.prompt;
        final cancelling = state.isCancellingAuthorization;

        return Container(
          padding: AppSpacing.cardPaddingLargeInsets,
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: AppSpacing.borderRadiusLg,
            border: Border.all(
              color: colorScheme.secondary.withValues(alpha: 0.4),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: colorScheme.secondary.withValues(alpha: 0.15),
                      borderRadius: AppSpacing.borderRadiusSm,
                    ),
                    child: Icon(
                      Icons.link_rounded,
                      color: colorScheme.secondary,
                      size: AppSpacing.iconSizeLarge,
                    ),
                  ),
                  AppSpacing.hSpaceMd,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CONNECT GITHUB',
                          style: AppTypography.headingSmall.copyWith(
                            color: colorScheme.onSurface,
                            letterSpacing: 0.5,
                          ),
                        ),
                        AppSpacing.vSpaceXxs,
                        Text(
                          prompt == null ? 'Starting authorization…' : 'Enter this code to authorize the Command Center:',
                          style: AppTypography.bodySmall.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (prompt?.userCode case final code?) ...[
                AppSpacing.vSpaceMd,
                // Give the code the full width at every text scale. The
                // separate labeled action leaves no icon-sized side gutters.
                Container(
                  width: double.infinity,
                  padding: AppSpacing.cardPaddingInsets,
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: AppSpacing.borderRadiusSm,
                    border: Border.all(color: colorScheme.outline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SelectableText(
                        code,
                        textAlign: TextAlign.center,
                        style: AppTypography.monoLarge.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                      AppSpacing.vSpaceXs,
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: colorScheme.onSurface,
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Copy device code'),
                        onPressed: cancelling || _copying
                            ? null
                            : () => _copyPromptText(
                                context,
                                prompt!,
                                code,
                                'GitHub device code copied',
                              ),
                      ),
                    ],
                  ),
                ),
                if (prompt?.expiresAt != null) ...[
                  AppSpacing.vSpaceXs,
                  Text(
                    'This code expires — complete authorization in your browser.',
                    style: AppTypography.captionSmall.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
              if (state.failure != null) ...[
                AppSpacing.vSpaceSm,
                Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: AppSpacing.iconSizeSmall,
                      color: colorScheme.error,
                    ),
                    AppSpacing.hSpaceXs,
                    Expanded(
                      child: Text(
                        failureMessage(state.failure!),
                        style: AppTypography.captionSmall.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              AppSpacing.vSpaceMd,
              if (cancelling)
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: const Text('Cancelling authorization…'),
                ),
              if (!cancelling && _copying)
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: const Text('Copying to clipboard…'),
                ),
              if (_copyResult case final result?
                  when !cancelling && identical(result.prompt, prompt))
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(result.message),
                ),
              if (!cancelling && _openingVerification)
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: const Text('Opening GitHub…'),
                ),
              if (!cancelling &&
                  prompt != null &&
                  identical(_failedVerificationPrompt, prompt))
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: const Text(
                    'Could not open GitHub. Copy the verification link and open it in a browser.',
                  ),
                ),
              OverflowBar(
                spacing: AppSpacing.sm,
                overflowSpacing: AppSpacing.xs,
                overflowAlignment: OverflowBarAlignment.start,
                children: [
                  OutlinedButton.icon(
                    onPressed:
                        cancelling || prompt == null || _openingVerification
                        ? null
                        : () => _openVerification(context, prompt),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open GitHub'),
                  ),
                  if (prompt != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      onPressed: cancelling || _copying
                          ? null
                          : () => _copyPromptText(
                              context,
                              prompt,
                              prompt.verificationUrl,
                              'GitHub verification link copied',
                            ),
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Copy verification link'),
                    ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    onPressed: cancelling
                        ? null
                        : () => context.read<IntegrationBloc>().add(
                            const IntegrationCancelConnectRequested(),
                          ),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  bool _isCurrent(BuildContext context, ConnectionPrompt prompt) {
    if (!context.mounted) return false;
    final state = context.read<IntegrationBloc>().state;
    return !state.isCancellingAuthorization && identical(state.prompt, prompt);
  }

  Future<void> _copyPromptText(
    BuildContext context,
    ConnectionPrompt prompt,
    String value,
    String success,
  ) async {
    if (_copying || !_isCurrent(context, prompt)) return;
    setState(() {
      _copying = true;
      _copyResult = null;
    });
    var message = success;
    try {
      await Clipboard.setData(ClipboardData(text: value));
    } on PlatformException {
      message = 'Could not copy. Check clipboard access and try again.';
    } on MissingPluginException {
      message = 'Clipboard is unavailable on this device.';
    } finally {
      if (mounted) {
        final current = context.mounted && _isCurrent(context, prompt);
        setState(() {
          _copying = false;
          if (current) _copyResult = (prompt: prompt, message: message);
        });
      }
    }
  }

  Future<void> _openVerification(
    BuildContext context,
    ConnectionPrompt prompt,
  ) async {
    if (_openingVerification || !_isCurrent(context, prompt)) return;
    setState(() {
      _openingVerification = true;
      _failedVerificationPrompt = null;
    });
    final uri = Uri.tryParse(prompt.verificationUrl);
    var opened = false;
    try {
      if (uri != null) {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } on PlatformException {
      // The address is still available through the explicit copy action.
    } on MissingPluginException {
      // No browser launcher is available in this environment.
    } finally {
      if (mounted) {
        final failed =
            !opened && context.mounted && _isCurrent(context, prompt);
        setState(() {
          _openingVerification = false;
          if (failed) _failedVerificationPrompt = prompt;
        });
      }
    }
  }
}
