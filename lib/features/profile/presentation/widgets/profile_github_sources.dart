import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';

/// Explains partial sync without making a provider request or exposing data
/// from a previous session. The connection card still owns refresh/retry.
class ProfileGithubSources extends StatelessWidget {
  const ProfileGithubSources({super.key});

  String _status({
    required bool available,
    required bool saved,
    required bool checking,
    String? empty,
  }) {
    if (!available) return checking ? 'Checking…' : 'Unavailable';
    final status = saved ? 'Saved' : 'Loaded';
    return empty == null ? status : '$status · $empty';
  }

  @override
  Widget build(BuildContext context) {
    final session = context.select((AuthBloc auth) {
      final state = auth.state;
      return state is AuthSessionState &&
              state is! AuthSigningOut &&
              state.user.uid != 'local-demo'
          ? state.user.uid
          : null;
    });
    final sources = context.select((IntegrationBloc integration) {
      final state = integration.state;
      final account = state.connection?.account;
      if (!state.isConnected ||
          account == null ||
          account.providerId != 'github' ||
          account.username.isEmpty ||
          state.isDisconnecting ||
          state.needsDisconnectRetry) {
        return null;
      }
      final calendar = state.contributions;
      return (
        account: account.username,
        checking: state.isBusy,
        profile: _status(
          available: state.profile != null,
          saved: state.isProfileSaved,
          checking: state.isBusy,
        ),
        repositories: _status(
          available: state.hasRepositorySnapshot,
          saved: state.isRepositorySaved,
          checking: state.isBusy,
          empty: state.repositories.isEmpty ? 'No loaded repositories' : null,
        ),
        activity: _status(
          available: state.hasActivitySnapshot,
          saved: state.isActivitySaved,
          checking: state.isBusy,
          empty: state.activities.isEmpty ? 'No loaded events' : null,
        ),
        contributions: _status(
          available: calendar != null,
          saved: state.isContributionSaved,
          checking: state.isBusy,
          empty: calendar?.dailyCounts.isEmpty == true
              ? 'No reported calendar days'
              : null,
        ),
      );
    });
    if (session == null || sources == null) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Card(
        key: const ValueKey('profile-github-sources'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: ExpansionTile(
            key: ValueKey((session, sources.account)),
            title: const Text('GitHub data sources'),
            tilePadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            shape: const Border(),
            collapsedShape: const Border(),
            children: [
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  sources.checking
                      ? 'Checking GitHub. Saved data stays visible.'
                      : 'Saved data can still be shown when a refresh is incomplete.',
                ),
              ),
              for (final (name, status) in [
                ('GitHub profile', sources.profile),
                ('Repositories', sources.repositories),
                ('Activity', sources.activity),
                ('Contribution calendar', sources.contributions),
              ])
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    label: '$name: $status',
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: text.titleSmall),
                        Text(
                          status,
                          key: ValueKey('github-source-$name'),
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              AppSpacing.vSpaceMd,
            ],
          ),
        ),
      ),
    );
  }
}
