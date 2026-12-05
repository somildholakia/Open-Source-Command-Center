import '../../auth/presentation/bloc/auth.dart';
import '../../integrations/presentation/bloc/integration_bloc.dart';

/// Private, transient identity for a Profile drill-down. No repository data
/// travels in route arguments, URLs or preferences.
typedef RepositoryBrowserScope = ({
  Object session,
  String providerId,
  String username,
  int connectionRevision,
});

// An opaque marker keeps account/profile data out of transient route extras.
final _repositoryBrowserSessions = Expando<Object>();

Object? repositoryBrowserSession(AuthState state) {
  if (state is! AuthAuthenticated ||
      state.user.uid.isEmpty ||
      state.user.uid == 'local-demo') {
    return null;
  }
  return _repositoryBrowserSessions[state] ??= Object();
}

RepositoryBrowserScope? activeRepositoryBrowserScope(
  Object? session,
  IntegrationBloc integration,
) {
  final current = integration.connectedActionScope;
  final account = integration.state.connection?.account;
  if (session == null || current == null || account == null) return null;
  return (
    session: session,
    providerId: account.providerId,
    username: account.username,
    connectionRevision: current.revision,
  );
}

/// Distinguish a reported empty page from one the provider never supplied.
String repositorySnapshotLabel(IntegrationState state) {
  if (!state.hasRepositorySnapshot && state.repositories.isEmpty) {
    return state.isBusy
        ? 'Checking for repositories…'
        : 'Repository list unavailable';
  }
  if (state.repositories.isEmpty) {
    return state.isRepositorySaved
        ? 'No repositories in the saved page'
        : 'No repositories in the loaded page';
  }
  final count = state.repositories.length;
  final repository = count == 1 ? 'repository' : 'repositories';
  return state.isRepositorySaved
      ? '$count saved $repository'
      : '$count loaded $repository';
}
