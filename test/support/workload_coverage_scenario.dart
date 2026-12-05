import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/repository_workload_coverage.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/repository_workload_section.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _CoverageAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'workload-coverage-fixture', displayName: 'Fixture');
}

/// Exercises real Home, refresh and Profile disconnect navigation. Only
/// provider transport and Firebase identity are synthetic.
Future<void> exerciseWorkloadCoverage(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-counts';
  Repository repo(String name, int? count) => Repository(
    id: name,
    name: name,
    owner: username,
    fullName: '$username/$name',
    url: '',
    openIssues: count,
  );
  final initial = [
    repo('open', 8),
    repo('zero', 0),
    for (var i = 1; i <= 6; i++) repo('unknown-$i', null),
    repo('missing-negative', -3),
  ];
  await SharedPrefsConnectionStore(prefs).save(
    ProviderConnectionRecord.connected(
      providerId: 'github',
      account: const ConnectedAccount(
        providerId: 'github',
        username: username,
        avatarUrl: '',
        profileUrl: '',
      ),
    ),
  );
  await LocalSnapshotStore(prefs).write(
    accountId: 'github:$username',
    namespace: 'repositories',
    payload: {'items': ProviderSnapshotCodec.encodeRepositories(initial)},
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    dataFailure: const NetworkUnavailable(),
    profile: const DeveloperProfile(
      id: username,
      username: username,
      displayName: '',
      avatarUrl: '',
      profileUrl: '',
    ),
  );
  final remove = Completer<void>();
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];
  final viewport = find.descendant(
    of: find.byKey(const ValueKey('dashboard-viewport')),
    matching: find.byType(Scrollable),
  );
  final card = find.byType(RepositoryWorkloadSection);
  final coverage = find.byType(RepositoryWorkloadCoverage);
  Finder inCard(String value) =>
      find.descendant(of: card, matching: find.text(value));
  Finder inCoverage(String value) =>
      find.descendant(of: coverage, matching: find.text(value));
  Finder nav(String route) => find.byKey(ValueKey('navigation-$route'));

  Future<void> waitUntil(bool Function() condition, String stage) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (condition()) return;
    }
    fail('Workload coverage fixture did not reach $stage');
  }

  Future<void> reveal(Finder target) async {
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        220,
        maxScrolls: 36,
        scrollable: viewport,
      );
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  Future<void> tap(Finder target, {bool settle = true}) async {
    await reveal(target);
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  try {
    await tester.pumpWidget(
      App(authService: _CoverageAuth(), developerProvider: provider),
    );
    final shell = find.byType(MainShell);
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home navigation');
    final integration = tester.element(shell).read<IntegrationBloc>();
    await waitUntil(
      () => integration.state.isRepositorySaved && !integration.state.isBusy,
      'saved repository restoration',
    );
    final disclosure = inCard('View count coverage');
    await reveal(disclosure);
    expect(inCard('8 open issues and pull requests'), findsOneWidget);
    expect(
      inCard('2 of 9 loaded repositories reported counts.'),
      findsOneWidget,
    );
    expect(inCard('Saved repository data'), findsOneWidget);
    expect(inCoverage('fixture-counts/zero'), findsNothing);
    final before = requests();

    await tap(disclosure);
    expect(inCoverage('Reported open (1)'), findsOneWidget);
    expect(inCoverage('fixture-counts/open'), findsOneWidget);
    expect(inCoverage('8 open'), findsOneWidget);
    expect(inCoverage('Count unavailable (7)'), findsOneWidget);
    await tap(inCoverage('Reported zero (1)'));
    expect(inCoverage('fixture-counts/zero'), findsOneWidget);
    expect(inCoverage('0 open'), findsOneWidget);
    expect(inCoverage('Not reported'), findsNothing);

    await tap(inCoverage('Count unavailable (7)'));
    expect(inCoverage('fixture-counts/missing-negative'), findsOneWidget);
    expect(inCoverage('fixture-counts/unknown-6'), findsNothing);
    expect(inCoverage('Not reported'), findsNWidgets(5));
    expect(inCoverage('0 open'), findsNothing);
    await tap(inCoverage('Show more count rows'));
    expect(inCoverage('fixture-counts/unknown-6'), findsOneWidget);
    expect(inCoverage('Not reported'), findsNWidgets(7));
    expect(requests(), before);

    provider
      ..dataFailure = null
      ..repositories = [repo('zero', 0), repo('unknown-6', 2)];
    await tap(find.byTooltip('Refresh GitHub data'));
    await waitUntil(
      () => inCoverage('Count unavailable (0)').evaluate().isNotEmpty,
      'refreshed workload coverage',
    );
    expect(inCard('Saved repository data'), findsNothing);
    expect(inCard('2 open issues and pull requests'), findsOneWidget);
    expect(
      inCard('2 of 2 loaded repositories reported counts.'),
      findsOneWidget,
    );
    expect(inCoverage('No loaded repositories in this group.'), findsOneWidget);
    expect(inCoverage('fixture-counts/missing-negative'), findsNothing);
    await tap(inCoverage('Reported open (1)'));
    expect(inCoverage('fixture-counts/unknown-6'), findsOneWidget);
    expect(inCoverage('2 open'), findsOneWidget);
    expect(requests(), [for (final count in before) count + 1]);

    provider.onDisconnect = () => remove.future;
    await tap(nav('/profile'));
    await tap(find.text('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'), settle: false);
    await waitUntil(
      () => integration.state.isDisconnecting && provider.disconnectCalls == 1,
      'pending disconnect',
    );
    final home = nav('/');
    expect(home.hitTestable(), findsOneWidget);
    await tester.tap(home);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(DashboardPage), findsOneWidget);
    expect(coverage, findsNothing);
    remove.complete();
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'completed disconnect',
    );
    expect(coverage, findsNothing);
    expect(requests(), [for (final count in before) count + 1]);
    expect(tester.takeException(), isNull);
  } finally {
    if (!remove.isCompleted) remove.complete();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
