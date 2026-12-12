import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/activity/presentation/pages/activity_page.dart';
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

import 'activity_feed_test_helpers.dart';
import 'fake_developer_provider.dart';

class _CoverageAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'workload-coverage-fixture', displayName: 'Fixture');
}

/// Exercises real Home → scoped Activity, Back, refresh and Profile disconnect. Only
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
    repo('extra-three', 3),
    repo('extra-two', 2),
    repo('extra-one', 1),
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
  await LocalSnapshotStore(prefs).write(
    accountId: 'github:$username',
    namespace: 'activity',
    payload: {
      'items': ProviderSnapshotCodec.encodeActivities([
        sampleActivity(
          id: 'coverage-zero',
          title: 'Saved zero-count documentation',
          repository: '$username/zero',
        ),
        sampleActivity(
          id: 'coverage-unknown',
          title: 'Saved unreported-count navigation fix',
          repository: '$username/unknown-6',
        ),
        sampleActivity(
          id: 'coverage-unrelated',
          title: 'Activity from a similar repository',
          repository: '$username/unknown-6-mirror',
        ),
      ]),
    },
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
  Finder rowActivity(String id) =>
      find.byKey(ValueKey('workload-coverage-activity-$id'));
  Finder chip(String text) => find.widgetWithText(ChoiceChip, text);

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
        136,
        maxScrolls: 74,
        scrollable: viewport,
      );
    }
    await Scrollable.ensureVisible(tester.element(target), alignment: .36);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  Future<void> tap(Finder target, {bool settle = true}) async {
    await reveal(target);
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> review(String id, String event, {bool doubleTap = false}) async {
    final action = rowActivity(id);
    await reveal(action);
    expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    final scrollOffset = tester
        .state<ScrollableState>(viewport)
        .position
        .pixels;
    if (doubleTap) {
      final point = tester.getCenter(action);
      await tester.tapAt(point);
      await tester.tapAt(point);
      await tester.pumpAndSettle();
    } else {
      await tester.tap(action);
      await tester.pumpAndSettle();
    }
    final activity = find.byType(ActivityPage);
    expect(activity, findsOneWidget);
    expect(
      GoRouterState.of(tester.element(activity)).uri.toString(),
      '/activity',
    );
    expect(
      find.text('Showing loaded activity for $username/$id.'),
      findsOneWidget,
    );
    await revealActivityText(tester, event);
    expect(find.text(event).hitTestable(), findsOneWidget);
    expect(loadedActivityTitles(), [event]);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(activity, findsNothing);
    expect(find.byType(DashboardPage), findsOneWidget);
    expect(
      tester.state<ScrollableState>(viewport).position.pixels,
      closeTo(scrollOffset, 1),
    );
  }

  final semantics = tester.ensureSemantics();

  Future<void> expectRepositoryCount(String repository, String label) async {
    await reveal(inCoverage(repository));
    final result = find.bySemanticsLabel('$repository: $label');
    expect(result, findsOneWidget);
    expect(tester.getSemantics(result).flagsCollection.isLiveRegion, isFalse);
  }

  Future<void> expectLiveCoverage(String label) async {
    final message = inCoverage(label);
    expect(message, findsOneWidget);
    await reveal(message);
    final data = tester.getSemantics(message).getSemanticsData();
    expect(data.label, label);
    expect(data.flagsCollection.isLiveRegion, isTrue);
  }

  try {
    await tester.pumpWidget(
      App(authService: _CoverageAuth(), developerProvider: provider),
    );
    final shell = find.byType(MainShell);
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home navigation');
    final integration = tester.element(shell).read<IntegrationBloc>();
    await waitUntil(
      () =>
          integration.state.isRepositorySaved &&
          integration.state.isActivitySaved &&
          integration.state.failure is NetworkUnavailable &&
          !integration.state.isBusy,
      'saved repository and Activity restoration after the initial offline request',
    );
    final disclosure = inCard('View count coverage');
    await reveal(disclosure);
    expect(inCard('14 open issues and pull requests'), findsOneWidget);
    expect(
      inCard('5 of 12 loaded repositories reported counts.'),
      findsOneWidget,
    );
    expect(inCard('Saved repository data'), findsOneWidget);
    expect(inCoverage('fixture-counts/zero'), findsNothing);
    final before = requests();

    final moreRepositories = inCard('Show more repositories');
    await reveal(moreRepositories);
    final moreFocus = Focus.of(tester.element(moreRepositories));
    moreFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(moreFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(moreRepositories, findsNothing);
    final lastAction = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.semanticsLabel == 'View activity for fixture-counts/extra-one',
    );
    expect(lastAction.hitTestable(), findsOneWidget);
    expect(Focus.of(tester.element(lastAction)).hasPrimaryFocus, isTrue);
    expect(requests(), before);

    await tap(disclosure);
    expect(inCoverage('Reported open (4)'), findsOneWidget);
    expect(inCoverage('fixture-counts/open'), findsOneWidget);
    expect(inCoverage('8 open'), findsOneWidget);
    await expectRepositoryCount('fixture-counts/open', '8 open items');
    expect(inCoverage('Count unavailable (7)'), findsOneWidget);
    await tap(inCoverage('Reported zero (1)'));
    expect(inCoverage('fixture-counts/zero'), findsOneWidget);
    expect(inCoverage('0 open'), findsOneWidget);
    await expectRepositoryCount('fixture-counts/zero', '0 open items');
    expect(inCoverage('Not reported'), findsNothing);
    await review('zero', 'Saved zero-count documentation', doubleTap: true);
    expect(
      tester.widget<ChoiceChip>(chip('Reported zero (1)')).selected,
      isTrue,
    );
    expect(inCoverage('0 open'), findsOneWidget);
    expect(requests(), before);

    await tap(inCoverage('Count unavailable (7)'));
    expect(inCoverage('fixture-counts/missing-negative'), findsOneWidget);
    await expectRepositoryCount(
      'fixture-counts/missing-negative',
      'Open count not reported',
    );
    expect(inCoverage('fixture-counts/unknown-6'), findsNothing);
    expect(inCoverage('Not reported'), findsNWidgets(5));
    await expectLiveCoverage(
      'Showing 5 of 7 loaded repositories in this group.',
    );
    expect(inCoverage('0 open'), findsNothing);
    final showMore = inCoverage('Show more count rows');
    await reveal(showMore);
    final showMoreFocus = Focus.of(tester.element(showMore));
    showMoreFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(showMoreFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final firstNewAction = rowActivity('unknown-5');
    final firstNewLabel = find.descendant(
      of: firstNewAction,
      matching: find.text('View activity'),
    );
    expect(Focus.of(tester.element(firstNewLabel)).hasPrimaryFocus, isTrue);
    expect(firstNewAction.hitTestable(), findsOneWidget);
    expect(inCoverage('fixture-counts/unknown-6'), findsOneWidget);
    expect(inCoverage('Not reported'), findsNWidgets(7));
    await expectLiveCoverage(
      'Showing 7 of 7 loaded repositories in this group.',
    );
    await review('unknown-6', 'Saved unreported-count navigation fix');
    expect(
      tester.widget<ChoiceChip>(chip('Count unavailable (7)')).selected,
      isTrue,
    );
    expect(inCoverage('Not reported'), findsNWidgets(7));
    expect(rowActivity('unknown-6'), findsOneWidget);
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
    await expectLiveCoverage('No loaded repositories in this group.');
    expect(inCoverage('fixture-counts/missing-negative'), findsNothing);
    await tap(inCoverage('Reported open (1)'));
    expect(inCoverage('fixture-counts/unknown-6'), findsOneWidget);
    expect(inCoverage('2 open'), findsOneWidget);
    expect(requests(), [for (final count in before) count + 1]);
    final staleAction = tester
        .widget<TextButton>(rowActivity('unknown-6'))
        .onPressed!;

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
    // A queued tap from the removed row cannot start Activity after cleanup
    // has begun, even though the original callback held its repository.
    staleAction();
    await tester.pump();
    expect(find.byType(ActivityPage), findsNothing);
    remove.complete();
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'completed disconnect',
    );
    expect(coverage, findsNothing);
    expect(requests(), [for (final count in before) count + 1]);
    expect(tester.takeException(), isNull);
  } finally {
    semantics.dispose();
    if (!remove.isCompleted) remove.complete();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
