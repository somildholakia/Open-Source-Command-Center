import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../progress/presentation/bloc/intelligence_bloc.dart';
import '../../../progress/presentation/widgets/progress_achievement_card.dart';
import 'profile_section_card.dart';

String? _activeAccount(IntegrationState state) {
  if (!state.isConnected ||
      state.isDisconnecting ||
      state.needsDisconnectRetry) {
    return null;
  }
  final account = state.connection?.account;
  if (account == null || account.username.isEmpty) return null;
  return '${account.providerId}:${account.username}';
}

String? _activeSession(AuthState state) =>
    state is AuthSessionState &&
        state is! AuthSigningOut &&
        state.user.uid != 'local-demo'
    ? state.user.uid
    : null;

IntelligenceState? _loadedProgress(IntelligenceState state, String? account) =>
    account != null && state.accountId == account && state.hasData
    ? state
    : null;

/// A read-only view of the same locally derived badges shown in Progress.
class ProfileAchievementsCard extends StatefulWidget {
  const ProfileAchievementsCard({super.key});

  @override
  State<ProfileAchievementsCard> createState() =>
      _ProfileAchievementsCardState();
}

class _ProfileAchievementsCardState extends State<ProfileAchievementsCard> {
  bool _dialogOpen = false;

  Future<void> _show(String account, String session) async {
    if (!mounted || _dialogOpen) return;
    final auth = context.read<AuthBloc>();
    final integration = context.read<IntegrationBloc>();
    final progress = context.read<IntelligenceBloc>();
    if (_activeSession(auth.state) != session ||
        _activeAccount(integration.state) != account ||
        _loadedProgress(progress.state, account) == null) {
      return;
    }
    _dialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => _EarnedAchievementsDialog(
          auth: auth,
          integration: integration,
          progress: progress,
          account: account,
          session: session,
        ),
      );
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.select(
      (AuthBloc bloc) => _activeSession(bloc.state),
    );
    final account = context.select(
      (IntegrationBloc bloc) => _activeAccount(bloc.state),
    );
    final progress = context.select(
      (IntelligenceBloc bloc) =>
          session == null ? null : _loadedProgress(bloc.state, account),
    );
    return ProfileSectionCard(
      icon: Icons.emoji_events_rounded,
      title: 'Achievements',
      subtitle: progress == null
          ? account == null
                ? 'No connected GitHub account'
                : 'No achievements loaded'
          : '${progress.intelligence.unlockedAchievementCount} unlocked'
                '${progress.isStale ? ' · Saved progress' : ''}',
      onTap: progress != null && session != null && account != null
          ? () => _show(account, session)
          : null,
    );
  }
}

class _EarnedAchievementsDialog extends StatefulWidget {
  const _EarnedAchievementsDialog({
    required this.auth,
    required this.integration,
    required this.progress,
    required this.account,
    required this.session,
  });

  final AuthBloc auth;
  final IntegrationBloc integration;
  final IntelligenceBloc progress;
  final String account;
  final String session;

  @override
  State<_EarnedAchievementsDialog> createState() =>
      _EarnedAchievementsDialogState();
}

class _EarnedAchievementsDialogState extends State<_EarnedAchievementsDialog> {
  bool _invalidated = false;

  void _invalidate() {
    if (!_invalidated) setState(() => _invalidated = true);
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<AuthBloc, AuthState>(
          bloc: widget.auth,
          listenWhen: (_, next) => _activeSession(next) != widget.session,
          listener: (_, _) => _invalidate(),
        ),
        BlocListener<IntegrationBloc, IntegrationState>(
          bloc: widget.integration,
          listenWhen: (_, next) => _activeAccount(next) != widget.account,
          listener: (_, _) => _invalidate(),
        ),
      ],
      child: BlocBuilder<IntelligenceBloc, IntelligenceState>(
        bloc: widget.progress,
        builder: (context, state) {
          final progress =
              _invalidated ||
                  _activeSession(widget.auth.state) != widget.session ||
                  _activeAccount(widget.integration.state) != widget.account
              ? null
              : _loadedProgress(state, widget.account);
          final earned = progress?.intelligence.achievements
              .where((badge) => badge.unlocked)
              .toList(growable: false);
          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 20,
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            scrollable: true,
            title: const Text('Earned achievements'),
            content: progress == null
                ? Semantics(
                    liveRegion: true,
                    child: const Text(
                      'Achievements are no longer available here.',
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        progress.isStale ? 'Saved progress' : 'Loaded progress',
                      ),
                      AppSpacing.vSpaceSm,
                      if (earned!.isEmpty)
                        const Text('No achievements unlocked yet.')
                      else ...[
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(
                            '${earned.length} earned ${earned.length == 1 ? 'achievement' : 'achievements'}',
                          ),
                        ),
                        AppSpacing.vSpaceSm,
                        for (final badge in earned) ...[
                          ProgressAchievementCard(status: badge),
                          AppSpacing.vSpaceSm,
                        ],
                      ],
                    ],
                  ),
            actions: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () {
                  if (!context.mounted ||
                      ModalRoute.of(context)?.isCurrent != true) {
                    return;
                  }
                  Navigator.of(context).pop();
                },
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }
}
