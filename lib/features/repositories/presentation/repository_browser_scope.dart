import '../../auth/presentation/bloc/auth.dart';
import '../../integrations/presentation/bloc/integration_bloc.dart';

/// Private, transient identity for a Profile drill-down. No repository data
/// travels in route arguments, URLs or preferences.
typedef RepositoryBrowserScope = ({
  String sessionId,
  String providerId,
  String username,
});

String? repositoryBrowserSession(AuthState state) {
  if (state is! AuthSessionState || state is AuthSigningOut) return null;
  final uid = state.user.uid;
  return uid.isEmpty || uid == 'local-demo' ? null : uid;
}

RepositoryBrowserScope? activeRepositoryBrowserScope(
  String? sessionId,
  IntegrationState state,
) {
  final account = state.connection?.account;
  if (sessionId == null ||
      !state.isConnected ||
      state.isDisconnecting ||
      state.needsDisconnectRetry ||
      account == null ||
      account.username.isEmpty) {
    return null;
  }
  return (
    sessionId: sessionId,
    providerId: account.providerId,
    username: account.username,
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
