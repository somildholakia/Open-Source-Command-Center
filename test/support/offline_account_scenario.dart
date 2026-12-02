import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_overview.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _FixtureAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'offline-fixture',
    email: 'fixture@example.invalid',
    displayName: 'Fixture Developer',
  );
}

class _FixtureGitHub extends FakeDeveloperProvider {
  _FixtureGitHub({
    required super.profile,
    required super.contributions,
    required super.repositories,
  }) : super(connected: true);

  bool failActivity = false;

  @override
  Future<List<DeveloperActivity>> fetchActivity({int limit = 30}) async {
    if (failActivity) throw const NetworkUnavailable();
    return super.fetchActivity(limit: limit);
  }
}

/// Runs against the real routed app. Only Firebase identity and the GitHub
/// transport are replaced; Android exercises the real preference plugin.
/// Callers own preference isolation (in-memory or disposable clean emulator).
Future<void> exerciseOfflineAccount(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  final connection = SharedPrefsConnectionStore(prefs);
  final cache = LocalSnapshotStore(prefs);
  const alice = ConnectedAccount(
    providerId: 'github',
    username: 'fixture-alice',
    avatarUrl: '',
    profileUrl: '',
  );
  // A fixed day within the previous month makes the week/month/year
  // totals distinct on any runner, regardless of the current weekday.
  final clock = DateTime.now();
  final now = DateTime(clock.year, clock.month - 1, 15, 12);
  ContributionSummary calendar(int value) => ContributionSummary(
    dailyCounts: {
      contributionDateKey(now): value,
      contributionDateKey(ContributionWindow.shiftDay(now, -9)): 4,
      contributionDateKey(DateTime(now.year, now.month - 1, 20)): 2,
    },
    fetchedAt: now,
  );
  DeveloperProfile profile(String login) => DeveloperProfile(
    id: login,
    username: login,
    displayName: '',
    avatarUrl: '',
    profileUrl: '',
  );
  await connection.save(
    ProviderConnectionRecord.connected(providerId: 'github', account: alice),
  );
  await cache.write(
    accountId: 'github:fixture-alice',
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(calendar(17)),
    schemaVersion: 1,
  );
  Repository repo(String owner, int count) => Repository(
    id: owner,
    name: 'demo-workload',
    fullName: '$owner/demo-workload',
    owner: owner,
    url: '',
    openIssues: count,
  );
  await cache.write(
    accountId: 'github:fixture-alice',
    namespace: 'repositories',
    payload: {
      'items': ProviderSnapshotCodec.encodeRepositories([
        repo('fixture-alice', 8),
      ]),
    },
    schemaVersion: 1,
  );
  final github = _FixtureGitHub(
    profile: profile('fixture-alice'),
    contributions: calendar(23),
    repositories: [repo('fixture-alice', 12)],
  )..dataFailure = const NetworkUnavailable();

  Future<void> until(bool Function() ready, String description) async {
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Timed out waiting for $description');
  }

  Future<void> launch() async {
    await tester.pumpWidget(
      App(authService: _FixtureAuth(), developerProvider: github),
    );
    await until(
      () => find.byType(MainShell).evaluate().isNotEmpty,
      'main shell',
    );
  }

  Future<void> openTab(String label) async {
    final targets = find.descendant(
      of: find.byType(MainShell),
      matching: find.text(label),
    );
    await tester.tap(targets.last);
    await tester.pumpAndSettle();
  }

  bool visible(String text) => find.text(text).evaluate().isNotEmpty;
  String? total() {
    final view = find.byType(ContributionsOverview);
    return view.evaluate().isEmpty
        ? null
        : tester.widget<ContributionsOverview>(view).stats?.first.value;
  }

  Future<void> checkPeriod(String label, int expected) async {
    final chip = find.widgetWithText(ChoiceChip, label);
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
    expect(total(), '$expected');
  }

  await launch();
  await until(
    () => visible('8 open issues and pull requests'),
    'saved workload',
  );
  expect(find.text('Saved repository data'), findsOneWidget);
  await openTab('Contributions');
  await until(
    () => visible('SAVED') && visible('Retry'),
    'saved calendar while offline',
  );
  expect(total(), '23');
  expect(find.text('LIVE'), findsNothing);
  expect(find.text('SAMPLE DATA'), findsNothing);

  // Recreate the whole application while the provider still fails.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await launch();
  await openTab('Contributions');
  await until(
    () => visible('SAVED') && visible('Retry'),
    'same snapshot after offline relaunch',
  );
  expect(total(), '23');

  final requestsBeforeFilter = github.fetchContributionsCalls;
  await checkPeriod('This Week', 17);
  await checkPeriod('This Month', 21);
  await checkPeriod('Last 12 Months', 23);
  expect(github.fetchContributionsCalls, requestsBeforeFilter);

  github
    ..dataFailure = null
    // One failed panel must not label a newly fetched heatmap as saved.
    ..failActivity = true;
  final retry = find.text('Retry');
  await tester.ensureVisible(retry);
  await tester.tap(retry);
  await until(
    () => visible('LIVE') && total() == '29',
    'fresh calendar after reconnect',
  );
  expect(find.text('SAVED'), findsNothing);

  await openTab('Home');
  await until(
    () => visible('12 open issues and pull requests'),
    'fresh workload',
  );
  expect(find.text('Saved repository data'), findsNothing);

  await openTab('Profile');
  final disconnect = find.text('Disconnect');
  await tester.ensureVisible(disconnect);
  await tester.tap(disconnect);
  await tester.pumpAndSettle();
  expect(find.text('Disconnect GitHub?'), findsOneWidget);
  await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
  await until(() => visible('Connect GitHub'), 'account disconnect');
  expect(connection.load(), isNull);
  expect(
    await cache.read(
      accountId: 'github:fixture-alice',
      namespace: 'contributions',
      schemaVersion: 1,
    ),
    isNull,
  );

  github
    ..profile = profile('fixture-bob')
    ..contributions = calendar(31)
    ..repositories = [repo('fixture-bob', 3)]
    ..failActivity = false;
  final connect = find.widgetWithText(FilledButton, 'Connect GitHub');
  await tester.ensureVisible(connect);
  await tester.tap(connect);
  await until(
    () => connection.load()?.account?.username == 'fixture-bob',
    'replacement account',
  );
  await openTab('Contributions');
  await until(
    () => visible('LIVE') && total() == '37',
    'replacement account calendar',
  );
  expect(total(), '37');
  expect(
    tester
        .element(find.byType(MainShell))
        .read<IntegrationBloc>()
        .state
        .connection
        ?.account
        ?.username,
    'fixture-bob',
  );
  await openTab('Home');
  await until(
    () => visible('3 open issues and pull requests'),
    'replacement workload',
  );
  expect(find.text('8 open issues and pull requests'), findsNothing);
  expect(find.text('12 open issues and pull requests'), findsNothing);
  expect(find.text('fixture-alice/demo-workload'), findsNothing);
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}
