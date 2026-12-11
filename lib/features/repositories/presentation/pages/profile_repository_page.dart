import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../domain/domain.dart';
import '../../../activity/presentation/repository_activity_scope.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';
import '../repository_browser_scope.dart';
import '../widgets/repository_explorer.dart';

/// Profile’s own repository screen uses the same loaded explorer as Home.
/// A stale or direct route never resolves another account’s list.
class ProfileRepositoryPage extends StatelessWidget {
  const ProfileRepositoryPage({super.key, required this.scope});

  final RepositoryBrowserScope? scope;

  Future<void> _openActivity(
    BuildContext context,
    Repository repository,
  ) async {
    final expected = scope;
    if (expected == null || !context.mounted) return;
    final integration = context.read<IntegrationBloc>();
    final state = integration.state;
    final current = activeRepositoryBrowserScope(
      repositoryBrowserSession(context.read<AuthBloc>().state),
      integration,
    );
    // A tap can be dispatched before a refresh or cleanup paints its next
    // frame. Resolve membership again instead of trusting the old card.
    if (current != expected ||
        !state.repositories.any(
          (loaded) =>
              loaded.id == repository.id &&
              loaded.fullName == repository.fullName,
        )) {
      return;
    }
    await context.push<void>(
      AppRouter.activity,
      extra: RepositoryActivityScope(
        repository: repository.fullName,
        providerId: expected.providerId,
        username: expected.username,
      ),
    );
  }

  bool _canRetry(IntegrationState state) =>
      !state.isBusy &&
      state.failure != null &&
      (!state.hasRepositorySnapshot || state.isRepositorySaved);

  String? _retryReason(IntegrationState state) {
    final failure = state.repositoryFailure;
    if (!_canRetry(state) || failure == null) return null;
    // Raw provider detail is not needed to explain retryable repository state.
    final reason = switch (failure) {
      AuthenticationFailed() => 'Authorization failed. Please try again.',
      NetworkUnavailable() => failureMessage(const NetworkUnavailable()),
      _ => failureMessage(failure),
    };
    return 'Could not refresh repositories. $reason';
  }

  void _retryRepositories(BuildContext context) {
    final expected = scope;
    final integration = context.read<IntegrationBloc>();
    final state = integration.state;
    if (expected == null ||
        activeRepositoryBrowserScope(
              repositoryBrowserSession(context.read<AuthBloc>().state),
              integration,
            ) !=
            expected ||
        !_canRetry(state)) {
      return;
    }
    integration.add(const IntegrationDataRefreshRequested());
  }

  @override
  Widget build(BuildContext context) {
    final session = context.select(
      (AuthBloc bloc) => repositoryBrowserSession(bloc.state),
    );
    final source = context.select((IntegrationBloc bloc) {
      final state = bloc.state;
      if (scope == null ||
          activeRepositoryBrowserScope(session, bloc) != scope) {
        return null;
      }
      return (
        repositories: state.repositories,
        hasSnapshot: state.hasRepositorySnapshot,
        caption: repositorySnapshotLabel(state),
        canRetry: _canRetry(state),
        retryReason: _retryReason(state),
        checkingSaved: state.isRepositorySaved && state.isBusy,
        checkingFirstPage: !state.hasRepositorySnapshot && state.isBusy,
      );
    });

    return Scaffold(
      appBar: AppBar(title: const Text('Repositories')),
      body: SafeArea(
        child: ResponsiveContainer(
          child: CustomScrollView(
            key: const ValueKey('profile-repository-viewport'),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: AppSpacing.md,
                    bottom: AppSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        liveRegion: true,
                        child: Text(
                          source?.caption ?? 'Open repositories from Profile',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      AppSpacing.vSpaceXs,
                      Text(
                        source == null
                            ? 'This view is only available for the account that opened it.'
                            : source.repositories.isNotEmpty
                            ? 'Only the available GitHub page is shown. Browsing doesn’t refresh it.'
                            : source.hasSnapshot
                            ? 'The available GitHub page is empty. Viewing its status doesn’t refresh it.'
                            : source.checkingFirstPage
                            ? 'There is no saved repository page to show while GitHub is checked.'
                            : 'No repository page is available yet. Viewing its status doesn’t refresh it.',
                      ),
                      if (source?.checkingSaved ?? false) ...[
                        AppSpacing.vSpaceSm,
                        Semantics(
                          liveRegion: true,
                          child: const Text(
                            'Checking GitHub for updates. Showing saved repositories.',
                          ),
                        ),
                      ],
                      if (source?.retryReason case final reason?) ...[
                        AppSpacing.vSpaceSm,
                        Semantics(liveRegion: true, child: Text(reason)),
                      ],
                      if (source?.canRetry ?? false) ...[
                        AppSpacing.vSpaceSm,
                        OutlinedButton(
                          onPressed: () => _retryRepositories(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            tapTargetSize: MaterialTapTargetSize.padded,
                          ),
                          child: const Text('Retry GitHub refresh'),
                        ),
                      ],
                      if (source == null && !context.canPop()) ...[
                        AppSpacing.vSpaceSm,
                        TextButton(
                          onPressed: () => context.go(AppRouter.profile),
                          child: const Text('Open Profile'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (source != null && source.repositories.isNotEmpty)
                RepositoryExplorer(
                  key: ValueKey(scope),
                  repositories: source.repositories,
                  standalone: true,
                  onViewActivity: (repository) =>
                      _openActivity(context, repository),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
            ],
          ),
        ),
      ),
    );
  }
}
