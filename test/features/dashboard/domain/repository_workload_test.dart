import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/entities/repository.dart';
import 'package:opensource_command_center/features/dashboard/domain/repository_workload.dart';

Repository repo(
  String name,
  int? open, {
  String owner = 'fixture',
  String? fullName,
}) => Repository(
  id: name,
  name: name,
  fullName: fullName ?? '$owner/$name',
  owner: owner,
  // Never trusted when deriving the visible browser target.
  url: 'https://elsewhere.invalid/not-a-repository',
  openIssues: open,
);

void main() {
  test('combines reported counts and ranks only actual open-work rows', () {
    final workload = RepositoryWorkload([
      repo('Zulu', 4),
      repo('alpha', 4),
      repo('core', 7),
      repo('zero', 0),
      repo('unknown', null),
      repo('invalid', -5),
    ]);
    expect(workload.loadedCount, 6);
    expect(workload.reportedCount, 4);
    expect(workload.total, 15);
    expect(workload.active.map((repo) => repo.name), ['core', 'alpha', 'Zulu']);
    expect(workload.reportedZero.map((repo) => repo.name), ['zero']);
    expect(workload.unreported.map((repo) => repo.name), [
      'invalid',
      'unknown',
    ]);
  });

  test('missing counts are not treated as reported zeroes', () {
    final absent = RepositoryWorkload([repo('missing', null)]);
    final zero = RepositoryWorkload([repo('clear', 0)]);
    expect(absent.reportedCount, 0);
    expect(zero.reportedCount, 1);
    expect(zero.total, 0);
    expect(zero.active, isEmpty);
  });

  test('repository action stays on a canonical GitHub owner/repo URL', () {
    expect(
      RepositoryWorkload.githubRepositoryUrl(
        repo('Repo.v2', 1, owner: 'fixture_team'),
      ),
      Uri.parse('https://github.com/fixture_team/Repo.v2'),
    );
    for (final unsafe in [
      repo('..', 1),
      repo('name?x=1', 1),
      repo('name#readme', 1),
      repo('name', 1, owner: 'other/owner'),
      repo('name', 1, owner: 'mismatch', fullName: 'real/name'),
    ]) {
      expect(RepositoryWorkload.githubRepositoryUrl(unsafe), isNull);
    }
  });
}
