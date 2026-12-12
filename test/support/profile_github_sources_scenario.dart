import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_overview.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/integrations/presentation/widgets/github_connection_card.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _SourcesAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'profile-sources-fixture', displayName: 'Fixture');
}

class _PartialProvider extends FakeDeveloperProvider {
  _PartialProvider({required super.profile, required super.contributions})
    : super(connected: true, dataFailure: const NetworkUnavailable());

  bool failProfile = false;
  bool failRepositories = false;
  bool failActivity = false;

  @override
  Future<DeveloperProfile> fetchProfile() async {
    if (!failProfile) return super.fetchProfile();
    fetchProfileCalls++;
    throw const RateLimited();
  }

  @override
  Future<List<Repository>> fetchRepositories() async {
    if (!failRepositories) return super.fetchRepositories();
    fetchRepositoriesCalls++;
    throw const NetworkUnavailable();
  }

  @override
  Future<List<DeveloperActivity>> fetchActivity({int limit = 30}) async {
    if (!failActivity) return super.fetchActivity(limit: limit);
    fetchActivityCalls++;
    throw const NetworkUnavailable();
  }
}

/// Exercises the real Profile route and the platform cache plugin on Android.
/// The account and transport are synthetic; no real GitHub account is used.
Future<void> exerciseProfileGithubSources(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-sources';
  const account = 'github:$username';
  final clock = DateTime(2026, 3, 15, 12);
  final profile = sampleProfile(username: username);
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
  final cache = LocalSnapshotStore(prefs);
  await cache.write(
    accountId: account,
    namespace: 'profile',
    payload: ProviderSnapshotCodec.encodeProfile(profile),
    schemaVersion: 1,
  );
  await cache.write(
    accountId: account,
    namespace: 'activity',
    payload: {'items': ProviderSnapshotCodec.encodeActivities([])},
    schemaVersion: 1,
  );
  final provider = _PartialProvider(
    profile: profile,
    contributions: ContributionSummary(
      dailyCounts: {contributionDateKey(clock): 0},
      fetchedAt: clock,
    ),
  );
  final finishRefresh = Completer<void>();
  final finishDisconnect = Completer<void>();
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];
  final disclosure = find.byKey(const ValueKey('profile-github-sources'));
  Finder source(String name) => find.byKey(ValueKey('github-source-$name'));
  String? status(String name) => tester.widget<Text>(source(name)).data;
  Finder action(String text) => find.descendant(
    of: find.byType(GithubConnectionCard),
    matching: find.text(text),
  );
  void expectSources(
    String profile,
    String repositories,
    String activity,
    String calendar,
  ) {
    expect(status('GitHub profile'), profile);
    expect(status('Repositories'), repositories);
    expect(status('Activity'), activity);
    expect(status('Contribution calendar'), calendar);
  }

  void expectAccessibleSource(String name, String state) {
    final semantics = tester.ensureSemantics();
    try {
      final row = find.bySemanticsLabel('$name: $state');
      expect(row, findsOneWidget);
      final node = tester.getSemantics(row);
      expect(node.flagsCollection.isLiveRegion, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    } finally {
      semantics.dispose();
    }
  }

  Future<void> waitUntil(bool Function() condition, String stage) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (condition()) return;
    }
    fail('Profile sources fixture did not reach $stage');
  }

  Future<void> tap(Finder finder, {bool settle = true}) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    if (settle) await tester.pumpAndSettle();
  }

  try {
    await tester.pumpWidget(
      App(
        authService: _SourcesAuth(),
        developerProvider: provider,
        progressionClock: () => clock,
      ),
    );
    final shell = find.byType(MainShell);
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    final integration = tester.element(shell).read<IntegrationBloc>();
    await waitUntil(
      () =>
          integration.state.failure is NetworkUnavailable &&
          !integration.state.isBusy,
      'initial cache restore with the provider unavailable',
    );
    final beforeEmptyActivity = requests();
    expect(
      find.text('The saved feed contains no public events.'),
      findsOneWidget,
    );
    final openEmpty = find.widgetWithText(TextButton, 'View activity status');
    expect(openEmpty, findsOneWidget);
    await tap(openEmpty);
    expect(
      find.text('No public activity was present at the last successful sync.'),
      findsOneWidget,
    );
    expect(requests(), beforeEmptyActivity);
    await tap(find.byKey(const ValueKey('navigation-/profile')));
    final levelStat = find.byKey(const ValueKey('profile-stat-Level'));
    final streakStat = find.byKey(const ValueKey('profile-stat-Streak'));
    expect(
      tester.widget<Semantics>(streakStat).properties.label,
      'Streak unavailable',
    );
    final media = MediaQuery.of(tester.element(levelStat));
    if (media.size.width <= 360 && media.textScaler.scale(14) >= 25) {
      expect(
        tester.getCenter(levelStat).dy,
        lessThan(tester.getCenter(streakStat).dy),
      );
    } else if (media.size.width >= 760) {
      expect(
        tester.getCenter(levelStat).dx,
        lessThan(tester.getCenter(streakStat).dx),
      );
    }
    final opener = find.widgetWithText(ExpansionTile, 'GitHub data sources');
    expect(source('Activity'), findsNothing);
    await tester.ensureVisible(opener);
    expect(tester.getSize(opener).height, greaterThanOrEqualTo(48));
    final initial = requests();
    await tap(opener);
    expectSources(
      'Saved',
      'Unavailable',
      'Saved · No loaded events',
      'Unavailable',
    );
    expectAccessibleSource('Activity', 'Saved · No loaded events');
    const initialSummary = '0 loaded, 2 saved, 2 unavailable.';
    expect(find.text(initialSummary), findsOneWidget);
    const pendingNote = 'Checking GitHub. Saved data stays visible.';
    expect(find.text(pendingNote), findsNothing);
    expect(requests(), initial);

    // Keep the known snapshots visible while unknown endpoints are pending.
    provider
      ..dataFailure = null
      ..failActivity = true;
    provider.onFetch = () => finishRefresh.future;
    await tap(action('Refresh'), settle: false);
    await waitUntil(() => integration.state.isBusy, 'explicit refresh pending');
    expectSources(
      'Saved',
      'Checking…',
      'Saved · No loaded events',
      'Checking…',
    );
    expectAccessibleSource('Repositories', 'Checking…');
    final update = find.text(pendingNote);
    expect(update, findsOneWidget);
    expect(find.text(initialSummary), findsNothing);
    await tester.ensureVisible(update);
    await tester.pump();
    final updateSemantics = tester.ensureSemantics();
    try {
      await tester.pump();
      final result = find.bySemanticsLabel(pendingNote);
      expect(result, findsOneWidget);
      expect(tester.getSemantics(result).flagsCollection.isLiveRegion, isTrue);
    } finally {
      updateSemantics.dispose();
    }
    finishRefresh.complete();
    provider.onFetch = null;
    await waitUntil(
      () =>
          !integration.state.isBusy && integration.state.hasRepositorySnapshot,
      'partial refresh with a successful empty repository page',
    );
    expectSources(
      'Loaded',
      'Loaded · No loaded repositories',
      'Saved · No loaded events',
      'Loaded',
    );
    expectAccessibleSource('Repositories', 'Loaded · No loaded repositories');
    expect(update, findsNothing);
    const partialSummary = '3 loaded, 1 saved, 0 unavailable.';
    final totals = find.text(partialSummary);
    expect(totals, findsOneWidget);
    expect(find.text(initialSummary), findsNothing);
    await tester.ensureVisible(totals);
    await tester.pumpAndSettle();
    final totalsSemantics = tester.ensureSemantics();
    try {
      await tester.pump();
      final result = find.bySemanticsLabel(partialSummary);
      expect(result, findsOneWidget);
      expect(tester.getSemantics(result).flagsCollection.isLiveRegion, isTrue);
    } finally {
      totalsSemantics.dispose();
    }
    await waitUntil(
      () =>
          tester.widget<Semantics>(streakStat).properties.label ==
          'Streak, 0 days',
      'explicit zero streak announced after the calendar loads',
    );
    final afterCalendar = requests();
    expect(afterCalendar, [for (final count in initial) count + 1]);
    // This known zero is the only reported day in the current week. Both
    // views show the observed zero; Contributions names the partial coverage.
    await tap(find.byKey(const ValueKey('navigation-/contributions')));
    final annual = find.widgetWithText(ChoiceChip, 'Last 12 Months');
    if (!tester.widget<ChoiceChip>(annual).selected) await tap(annual);
    final overview = tester.widget<ContributionsOverview>(
      find.byType(ContributionsOverview),
    );
    final stats = overview.stats!;
    expect(
      stats.singleWhere((stat) => stat.label == 'Current Streak').value,
      '0',
    );
    final week = stats.singleWhere((stat) => stat.label == 'This Week');
    expect(week.value, '0');
    expect(week.subtext, '1 of ${clock.weekday} days reported');
    expect(requests(), afterCalendar);
    await tap(find.byKey(const ValueKey('navigation-/profile')));
    if (source('Activity').evaluate().isEmpty) await tap(opener);
    expect(requests(), afterCalendar);

    // Independent failures retain profile and the known empty repository page.
    provider
      ..failActivity = false
      ..failProfile = true
      ..failRepositories = true
      ..contributions = ContributionSummary(
        dailyCounts: const {},
        fetchedAt: clock,
      );
    await tap(action('Refresh'));
    await waitUntil(
      () =>
          integration.state.failure is RateLimited && !integration.state.isBusy,
      'independent profile and repository failure',
    );
    expectSources(
      'Saved',
      'Saved · No loaded repositories',
      'Loaded · No loaded events',
      'Loaded · No reported calendar days',
    );
    expect(requests(), [for (final count in initial) count + 2]);

    provider
      ..failProfile = false
      ..failRepositories = false;
    await tap(action('Refresh'));
    await waitUntil(
      () => integration.state.failure == null && !integration.state.isBusy,
      'successful refresh recovery',
    );
    expectSources(
      'Loaded',
      'Loaded · No loaded repositories',
      'Loaded · No loaded events',
      'Loaded · No reported calendar days',
    );
    expect(requests(), [for (final count in initial) count + 3]);

    provider.onDisconnect = () => finishDisconnect.future;
    await tap(action('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'), settle: false);
    await waitUntil(
      () => integration.state.isDisconnecting && provider.disconnectCalls == 1,
      'disconnect pending',
    );
    expect(disclosure, findsNothing);
    finishDisconnect.complete();
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'disconnect complete',
    );
    expect(disclosure, findsNothing);
    expect(requests(), [for (final count in initial) count + 3]);
    expect(tester.takeException(), isNull);
  } finally {
    if (!finishRefresh.isCompleted) finishRefresh.complete();
    if (!finishDisconnect.isCompleted) finishDisconnect.complete();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
