import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/cartoon_page_banner.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../auth/presentation/widgets/session_sign_out_button.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../progress/presentation/bloc/intelligence_bloc.dart';
import '../widgets/build_identity_section.dart';
import '../widgets/settings_notification_preferences.dart';
import '../widgets/settings_section_card.dart';
import '../widgets/theme_toggle.dart';

/// Settings screen for account, appearance, privacy, and app information.
///
/// Includes theme persistence, local in-app notices, account details, and sign-out.
/// Remote notifications and several privacy explanations are informational.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Settings',
          style: AppTypography.titleLarge.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
        elevation: 0,
        backgroundColor: colorScheme.surface,
        iconTheme: IconThemeData(color: colorScheme.onSurface),
      ),
      body: SafeArea(
        child: BlocBuilder<AuthBloc, AuthState>(
          builder: (context, state) {
            if (state is AuthSessionState) {
              final user = state.user;
              return SingleChildScrollView(
                child: ResponsiveContainer(
                  child: Column(
                    children: [
                      AppSpacing.vSpaceMd,
                      const CartoonPageBanner(
                        eyebrow: 'Make it yours',
                        title: 'Your space, your rules',
                        subtitle: 'Tune the app to fit the way you build.',
                        icon: Icons.palette_rounded,
                        accent: Color(0xFF7C4DFF),
                      ),
                      AppSpacing.vSpaceMd,
                      // Appearance — functional: theme selection + persistence
                      const SettingsSectionCard(
                        icon: Icons.brightness_6_rounded,
                        title: 'Appearance',
                        subtitle: 'Theme and display preferences',
                        child: ThemeToggle(),
                      ),
                      AppSpacing.vSpaceMd,
                      // Account — real authenticated user information
                      SettingsSectionCard(
                        icon: Icons.account_circle_rounded,
                        title: 'Account',
                        subtitle: user.email ?? 'No email',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _AccountInfoRow(
                              icon: Icons.person_outline_rounded,
                              label: 'Name',
                              value: user.displayNameOrDefault,
                            ),
                            AppSpacing.vSpaceXs,
                            _AccountInfoRow(
                              icon: Icons.alternate_email_rounded,
                              label: 'Email',
                              value: user.email ?? 'No email',
                            ),
                            if (user.createdAt != null) ...[
                              AppSpacing.vSpaceXs,
                              _AccountInfoRow(
                                icon: Icons.calendar_today_rounded,
                                label: 'Member since',
                                value: _formatDate(user.createdAt!),
                              ),
                            ],
                          ],
                        ),
                      ),
                      AppSpacing.vSpaceMd,
                      // Progression — functional: XP/achievements/quests summary
                      // and reset of persisted history (Phase 3).
                      const SettingsSectionCard(
                        icon: Icons.emoji_events_rounded,
                        title: 'Progression',
                        subtitle: 'XP, achievements and quest history',
                        child: _ProgressionRow(),
                      ),
                      AppSpacing.vSpaceMd,
                      // Local notices; no remote notifications.
                      const SettingsSectionCard(
                        icon: Icons.notifications_rounded,
                        title: 'Notifications',
                        subtitle: 'In-app feedback',
                        child: SettingsNotificationPreferences(),
                      ),
                      AppSpacing.vSpaceMd,
                      // Privacy — presentation-only (GitHub disconnect in Phase 2)
                      const SettingsSectionCard(
                        icon: Icons.lock_outline_rounded,
                        title: 'Privacy',
                        subtitle: 'Data usage and connections',
                        child: _PrivacyRow(),
                      ),
                      AppSpacing.vSpaceMd,
                      // About and copyable review build details
                      const SettingsSectionCard(
                        icon: Icons.info_outline_rounded,
                        title: 'About',
                        subtitle: 'Build details and project info',
                        child: _AboutContent(),
                      ),
                      AppSpacing.vSpaceXl,
                      const SessionSignOutButton(),
                      AppSpacing.vSpaceMd,
                    ],
                  ),
                ),
              );
            }

            // Unauthenticated — empty/prompt state
            return SingleChildScrollView(
              child: Column(
                children: [
                  AppSpacing.vSpaceXl,
                  Icon(
                    Icons.settings_outlined,
                    size: AppSpacing.avatarSizeXLarge,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                  AppSpacing.vSpaceMd,
                  Text(
                    'No Settings',
                    style: AppTypography.emptyStateHeading.copyWith(
                      color: colorScheme.onSurface,
                    ),
                  ),
                  AppSpacing.vSpaceXs,
                  Text(
                    'Sign in to configure your preferences.',
                    style: AppTypography.emptyStateMessage.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();
    return '$month/$year';
  }
}

/// Progression summary plus a reset for persisted history.
///
/// Reset only forgets history the current data window cannot recreate
/// (recorded unlocks and past quest completions); achievements the live data
/// still satisfies legitimately stay unlocked, which the confirmation says
/// plainly.
class _ProgressionRow extends StatefulWidget {
  const _ProgressionRow();

  @override
  State<_ProgressionRow> createState() => _ProgressionRowState();
}

class _ProgressionRowState extends State<_ProgressionRow> {
  bool _confirmationOpen = false;

  static bool _mayReset(AuthState state) =>
      state is AuthSessionState &&
      state is! AuthSigningOut &&
      state.user.uid != 'local-demo';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final auth = context.select((AuthBloc bloc) => bloc.state);
    final provider = context.select(
      (IntegrationBloc? bloc) => bloc?.connectedActionScope,
    );

    return BlocConsumer<IntelligenceBloc, IntelligenceState>(
      listenWhen: (previous, current) =>
          previous.accountId == current.accountId &&
          previous.resetStatus != current.resetStatus &&
          current.resetStatus == ProgressionResetStatus.succeeded,
      listener: (context, _) => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Progression history cleared.')),
      ),
      builder: (context, state) {
        if (!state.hasData) {
          return Text(
            'Connect GitHub to start building XP, streaks and achievements.',
            style: AppTypography.captionSmall.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          );
        }

        final intelligence = state.intelligence;
        final clearing = state.resetStatus == ProgressionResetStatus.clearing;
        final allowed =
            !clearing &&
            _mayReset(auth) &&
            provider != null &&
            provider.accountId == state.accountId;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _AccountInfoRow(
              icon: Icons.workspace_premium_rounded,
              label: 'Level',
              value:
                  '${intelligence.level.level} · '
                  '${intelligence.level.totalXp} XP',
            ),
            AppSpacing.vSpaceXs,
            _AccountInfoRow(
              icon: Icons.local_fire_department_rounded,
              label: 'Streak',
              value: '${intelligence.streak.currentStreak} days',
            ),
            AppSpacing.vSpaceXs,
            _AccountInfoRow(
              icon: Icons.emoji_events_rounded,
              label: 'Achievements',
              value:
                  '${intelligence.unlockedAchievementCount} / '
                  '${intelligence.achievements.length}',
            ),
            AppSpacing.vSpaceSm,
            OutlinedButton.icon(
              onPressed: allowed
                  ? () => _confirmReset(context, auth, provider)
                  : null,
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: Semantics(
                liveRegion: clearing,
                child: Text(
                  clearing ? 'Clearing history…' : 'Reset progression history',
                ),
              ),
            ),
            if (state.resetStatus == ProgressionResetStatus.failed) ...[
              AppSpacing.vSpaceXs,
              Semantics(
                liveRegion: true,
                child: Text(
                  'Could not confirm that progression history was cleared. '
                  'Try again.',
                  style: AppTypography.bodySmall.copyWith(
                    color: colorScheme.error,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _confirmReset(
    BuildContext context,
    AuthState reviewedAuth,
    ConnectedAccountActionScope reviewedProvider,
  ) async {
    if (!context.mounted || _confirmationOpen) return;
    final auth = context.read<AuthBloc>();
    final integration = context.read<IntegrationBloc?>();
    if (integration == null) return;
    final progress = context.read<IntelligenceBloc>();

    bool stillAuthorized() =>
        !auth.isClosed &&
        identical(auth.state, reviewedAuth) &&
        _mayReset(auth.state) &&
        integration.connectedActionScope == reviewedProvider;
    if (!stillAuthorized() ||
        progress.state.accountId != reviewedProvider.accountId ||
        progress.state.resetStatus == ProgressionResetStatus.clearing) {
      return;
    }

    bool? confirmed;
    _confirmationOpen = true;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => BlocBuilder<AuthBloc, AuthState>(
          bloc: auth,
          builder: (_, _) => BlocBuilder<IntegrationBloc, IntegrationState>(
            bloc: integration,
            builder: (_, _) {
              final allowed = stillAuthorized();
              void finish(bool confirm) {
                if (!dialogContext.mounted ||
                    ModalRoute.of(dialogContext)?.isCurrent != true ||
                    (confirm && !stillAuthorized())) {
                  return;
                }
                Navigator.of(dialogContext).pop(confirm);
              }

              return AlertDialog(
                scrollable: true,
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                title: const Text('Reset progression history?'),
                content: allowed
                    ? const Text(
                        'This forgets recorded achievement unlocks and completed '
                        'quests. Current GitHub activity stays and still earns '
                        'progress. XP from older unlocks or quests may change.',
                      )
                    : Semantics(
                        liveRegion: true,
                        child: const Text(
                          'This progression reset confirmation is no longer valid.',
                        ),
                      ),
                actions: [
                  TextButton(
                    autofocus: true,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => finish(false),
                    child: Text(allowed ? 'Cancel' : 'Close'),
                  ),
                  if (allowed)
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => finish(true),
                      child: const Text('Reset'),
                    ),
                ],
              );
            },
          ),
        ),
      );
    } finally {
      _confirmationOpen = false;
    }

    if (confirmed != true ||
        !context.mounted ||
        progress.isClosed ||
        !stillAuthorized()) {
      return;
    }
    progress.add(
      IntelligenceProgressionResetRequested(
        expectedAccountId: reviewedProvider.accountId,
        canClearReviewedHistory: stillAuthorized,
      ),
    );
  }
}

/// Compact label/value row for the Account section.
class _AccountInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _AccountInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ResponsiveSummaryLine(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: AppSpacing.iconSizeSmall,
              color: colorScheme.onSurfaceVariant,
            ),
            AppSpacing.hSpaceXs,
            Flexible(
              child: Text(
                label,
                style: AppTypography.captionMedium.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        Text(
          value,
          style: AppTypography.labelMedium.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}

/// Presentation-only privacy content — GitHub account management in Phase 2.
class _PrivacyRow extends StatelessWidget {
  const _PrivacyRow();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PrivacyItem(
          icon: Icons.shield_outlined,
          title: 'Secure authorization',
          description:
              'GitHub connects through OAuth with minimum required '
              'permissions. Access tokens are stored only in '
              'device-secure storage.',
          colorScheme: colorScheme,
        ),
        AppSpacing.vSpaceXs,
        _PrivacyItem(
          icon: Icons.link_off_rounded,
          title: 'Disconnect integrations',
          description:
              'Disconnecting GitHub removes its saved token, local snapshots, '
              'and account-scoped progression history.',
          colorScheme: colorScheme,
        ),
      ],
    );
  }
}

class _PrivacyItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final ColorScheme colorScheme;

  const _PrivacyItem({
    required this.icon,
    required this.title,
    required this.description,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: AppSpacing.iconSizeSmall,
          color: colorScheme.onSurfaceVariant,
        ),
        AppSpacing.hSpaceSm,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTypography.bodySmall.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              AppSpacing.vSpaceXxs,
              Text(
                description,
                style: AppTypography.captionSmall.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// About content — app name, version and project context.
///
/// Environment is app configuration; build provenance is compiled in.
class _AboutContent extends StatelessWidget {
  const _AboutContent();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Open Source Developer Command Center',
          style: AppTypography.titleSmall.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
        AppSpacing.vSpaceXs,
        const BuildIdentitySection(),
        _AboutRow(label: 'Environment', value: AppConfig.environmentLabel),
        _AboutRow(label: 'Platform', value: 'GitHub · Progress (Phase 3)'),
        AppSpacing.vSpaceXs,
        Text(
          'A personal operating system for open-source developers: '
          'track contributions, surface what needs attention, and build '
          'streaks, XP and achievements.',
          style: AppTypography.captionSmall.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _AboutRow extends StatelessWidget {
  final String label;
  final String value;

  const _AboutRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: ResponsiveSummaryLine(
        children: [
          Text(
            label,
            style: AppTypography.captionMedium.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: AppTypography.labelMedium.copyWith(
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
