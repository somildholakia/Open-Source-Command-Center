import '../../../domain/entities/connected_account.dart';
import '../../../domain/entities/developer_activity.dart';

/// Transient in-app context. This is not serialized into the route URL or
/// saved preferences. Only the account that opened it may see the scope.
class RepositoryActivityScope {
  const RepositoryActivityScope({
    required this.repository,
    required this.providerId,
    required this.username,
  });

  final String repository;
  final String providerId;
  final String username;

  bool belongsTo(ConnectedAccount? account) =>
      account != null &&
      account.providerId == providerId &&
      account.username.toLowerCase() == username.toLowerCase();

  bool includes(DeveloperActivity event) =>
      event.repository.toLowerCase() == repository.toLowerCase();
}
