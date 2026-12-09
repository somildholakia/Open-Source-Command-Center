import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../repositories/presentation/repository_browser_scope.dart';

/// Entry to the connected account’s existing local repository page.
class ProfileRepositoriesCard extends StatefulWidget {
  const ProfileRepositoriesCard({super.key});

  @override
  State<ProfileRepositoriesCard> createState() =>
      _ProfileRepositoriesCardState();
}

class _ProfileRepositoriesCardState extends State<ProfileRepositoriesCard> {
  bool _opening = false;

  Future<void> _open(RepositoryBrowserScope expected) async {
    if (!mounted || _opening) return;
    final current = activeRepositoryBrowserScope(
      repositoryBrowserSession(context.read<AuthBloc>().state),
      context.read<IntegrationBloc>(),
    );
    if (current != expected) return;
    _opening = true;
    try {
      await context.push<void>(AppRouter.profileRepositories, extra: expected);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.select(
      (AuthBloc bloc) => repositoryBrowserSession(bloc.state),
    );
    final source = context.select((IntegrationBloc bloc) {
      final state = bloc.state;
      return (
        scope: activeRepositoryBrowserScope(session, bloc),
        caption: repositorySnapshotLabel(state),
        hasRows: state.repositories.isNotEmpty,
      );
    });
    final scope = source.scope;
    if (scope == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Card(
        key: const ValueKey('profile-repositories'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: AppSpacing.cardPaddingInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Repositories',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              AppSpacing.vSpaceXs,
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(source.caption),
              ),
              AppSpacing.vSpaceSm,
              TextButton.icon(
                onPressed: () => _open(scope),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.folder_open_rounded),
                label: Text(
                  source.hasRows
                      ? 'Browse loaded repositories'
                      : 'View repository status',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
