import '../../../domain/entities/repository.dart';

/// GitHub's combined open issue and pull-request counts for the loaded
/// repository page, not an assigned-task, notification, or CI inbox.
class RepositoryWorkload {
  RepositoryWorkload(Iterable<Repository> repositories) {
    final open = <Repository>[];
    final zero = <Repository>[];
    final missing = <Repository>[];
    var sum = 0;
    for (final repository in repositories) {
      final count = repository.openIssues;
      if (count == null || count < 0) {
        missing.add(repository);
      } else if (count == 0) {
        zero.add(repository);
      } else {
        open.add(repository);
        sum += count;
      }
    }
    reportedCount = open.length + zero.length;
    loadedCount = reportedCount + missing.length;
    total = sum;

    open.sort((a, b) {
      final count = b.openIssues!.compareTo(a.openIssues!);
      return count != 0 ? count : _byName(a, b);
    });
    active = List.unmodifiable(open);
    reportedZero = List.unmodifiable(zero..sort(_byName));
    unreported = List.unmodifiable(missing..sort(_byName));
  }

  late final int loadedCount;
  late final int reportedCount;
  late final int total;
  late final List<Repository> active;
  late final List<Repository> reportedZero;
  late final List<Repository> unreported;

  static int _byName(Repository a, Repository b) {
    final name = a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
    return name != 0 ? name : a.id.compareTo(b.id);
  }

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
