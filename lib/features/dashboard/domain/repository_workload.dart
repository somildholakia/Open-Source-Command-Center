import '../../../domain/entities/repository.dart';

/// GitHub's combined open issue and pull-request counts for the loaded
/// repository page, not an assigned-task, notification, or CI inbox.
class RepositoryWorkload {
  RepositoryWorkload(Iterable<Repository> repositories) {
    final reported = <Repository>[];
    var loaded = 0;
    for (final repository in repositories) {
      loaded++;
      final count = repository.openIssues;
      if (count != null && count >= 0) reported.add(repository);
    }
    loadedCount = loaded;
    reportedCount = reported.length;
    total = reported.fold(0, (sum, repo) => sum + repo.openIssues!);

    final open = reported.where((repo) => repo.openIssues! > 0).toList();
    open.sort((a, b) {
      final count = b.openIssues!.compareTo(a.openIssues!);
      if (count != 0) return count;
      final name = a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
      return name != 0 ? name : a.id.compareTo(b.id);
    });
    active = List.unmodifiable(open);
  }

  late final int loadedCount;
  late final int reportedCount;
  late final int total;
  late final List<Repository> active;

  static final _owner = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _name = RegExp(r'^[A-Za-z0-9_.-]+$');

  /// Creates a canonical GitHub URL from simple owner/repository identifiers.
  /// Never launches an arbitrary cached URL or accepts a path/query fragment.
  static Uri? githubRepositoryUrl(Repository repo) {
    final parts = repo.fullName.split('/');
    if (parts.length != 2 ||
        parts.first.toLowerCase() != repo.owner.toLowerCase() ||
        parts.last.toLowerCase() != repo.name.toLowerCase() ||
        !_owner.hasMatch(parts.first) ||
        !_name.hasMatch(parts.last) ||
        parts.last == '.' ||
        parts.last == '..') {
      return null;
    }
    return Uri.https('github.com', '/${parts.first}/${parts.last}');
  }
}
