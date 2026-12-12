import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_lifecycle_cycle.dart';
import 'fake_developer_provider.dart';

class _HomeAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'home-today-synthetic', displayName: 'Home fixture');
}

/// Installs the real Home route, restoring only synthetic local snapshots.
Future<void> exerciseHomeToday(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-today';
  const account = 'github:$username';
  final today = DateTime(2026, 11, 29, 20);
  final tomorrow = DateTime(2026, 11, 30, 10);
  var clock = today;
  final yesterday = ContributionWindow.shiftDay(today, -1);
  final savedCalendar = ContributionSummary(
    fetchedAt: today,
    dailyCounts: {
      contributionDateKey(yesterday): 8,
      contributionDateKey(today): 0,
      // The calendar must not treat a date beyond the snapshot as observed.
      contributionDateKey(tomorrow): 99,
    },
  );
  DeveloperActivity event(String id, DateTime when, {bool reported = true}) =>
      DeveloperActivity(
        id: id,
        type: DeveloperActivityType.pullRequestReviewed,
        repository: 'fixture-today/sample',
        title: id,
        timestamp: when,
        timestampReported: reported,
      );
  final savedActivity = [
    event('today-known', DateTime(2026, 11, 29, 12)),
    event('legacy-undated', DateTime(2026, 11, 29, 13), reported: false),
    event('yesterday-known', yesterday),
    event('future-not-yet-occurred', DateTime(2026, 11, 30, 21)),
  ];
  final stored = SharedPrefsConnectionStore(prefs);
  await stored.save(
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
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(savedCalendar),
    schemaVersion: 1,
  );
  await cache.write(
    accountId: account,
    namespace: 'activity',
    payload: {'items': ProviderSnapshotCodec.encodeActivities(savedActivity)},
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    dataFailure: const RateLimited(),
    profile: const DeveloperProfile(
      id: username,
      username: username,
      displayName: '',
      avatarUrl: '',
      profileUrl: '',
    ),
  );
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];

  final todayCard = find.byKey(const ValueKey('home-today-contributions'));
  Finder inToday(String wording) =>
      find.descendant(of: todayCard, matching: find.text(wording));
  Future<void> awaitText(String wording) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (inToday(wording).evaluate().isNotEmpty) return;
    }
    fail("Home Today's summary did not show: $wording");
  }

  try {
    await tester.pumpWidget(
      App(
        authService: _HomeAuth(),
        developerProvider: provider,
        progressionClock: () => clock,
      ),
    );
    await tester.pumpAndSettle();
    await awaitText('0 contributions reported today');
    await tester.ensureVisible(inToday('0 contributions reported today'));
    await tester.pumpAndSettle();
    expect(inToday('Saved contribution calendar'), findsOneWidget);
    void expectFactAnnouncement(String label) {
      final semantics = tester.ensureSemantics();
      try {
        final item = find.bySemanticsLabel(label);
        expect(item, findsOneWidget);
        expect(tester.getSemantics(item).flagsCollection.isLiveRegion, isTrue);
      } finally {
        semantics.dispose();
      }
    }

    expectFactAnnouncement(
      'Saved contribution calendar: 0 contributions reported today',
    );
    expect(inToday('1 loaded public event dated today'), findsOneWidget);
    expect(inToday('Saved public activity'), findsOneWidget);
    expect(inToday('Undated events aren’t counted.'), findsOneWidget);

    final beforeResume = requests();
    clock = tomorrow;
    await simulateForegroundReturn(tester);
    await awaitText('No contribution calendar count for today.');
    expect(inToday('0 contributions reported today'), findsNothing);
    expect(inToday('99 contributions reported today'), findsNothing);
    final oldCalendarNote = inToday(
      'The calendar was last checked before today. Refresh for today’s count.',
    );
    expect(oldCalendarNote, findsOneWidget);
    expect(inToday('0 loaded public events dated today'), findsOneWidget);
    expect(requests(), beforeResume);

    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        fetchedAt: tomorrow,
        dailyCounts: {
          contributionDateKey(today): 0,
          contributionDateKey(tomorrow): 3,
        },
      )
      ..activities = [event('real-morning-event', DateTime(2026, 11, 30, 8))];
    final refresh = find.byTooltip('Refresh GitHub data');
    expect(refresh.hitTestable(), findsOneWidget);
    await tester.tap(refresh);
    await awaitText('3 contributions reported today');
    expect(inToday('Loaded contribution calendar'), findsOneWidget);
    expectFactAnnouncement(
      'Loaded contribution calendar: 3 contributions reported today',
    );
    expect(oldCalendarNote, findsNothing);
    expect(inToday('1 loaded public event dated today'), findsOneWidget);
    expect(inToday('Loaded public activity'), findsOneWidget);
    expect(inToday('4 contributions reported today'), findsNothing);
    expect(inToday('Undated events aren’t counted.'), findsNothing);
    expect(requests(), [for (final count in beforeResume) count + 1]);

    await tester.tap(find.byKey(const ValueKey('navigation-/activity')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('navigation-/')));
    await tester.pumpAndSettle();
    expect(inToday('3 contributions reported today'), findsOneWidget);
    expect(requests(), [for (final count in beforeResume) count + 1]);

    expect(tester.takeException(), isNull, reason: 'Home and Activity reflow');
    // Nearby refreshes can display the same “no count” label both before
    // and after a response. Wait for the intended snapshot, not that label.
    final integration = tester.element(todayCard).read<IntegrationBloc>();
    Future<void> applyCalendar(ContributionSummary calendar) async {
      provider.contributions = calendar;
      await tester.tap(refresh);
      for (var frame = 0; frame < 65; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
        final state = integration.state;
        if (!state.isBusy && state.contributions == calendar) return;
      }
      fail('The fixture calendar did not finish applying');
    }

    final checkedTodayNote = inToday(
      'The calendar was checked today, but no count was reported for this date.',
    );
    await applyCalendar(
      ContributionSummary(
        fetchedAt: tomorrow,
        dailyCounts: {contributionDateKey(today): 9},
      ),
    );
    await awaitText('No contribution calendar count for today.');
    expect(checkedTodayNote, findsOneWidget);
    expect(oldCalendarNote, findsNothing);
    expect(inToday('0 contributions reported today'), findsNothing);
    expect(inToday('1 loaded public event dated today'), findsOneWidget);
    expect(requests(), [for (final count in beforeResume) count + 2]);

    await applyCalendar(
      ContributionSummary(
        fetchedAt: DateTime(2026, 11, 30, 18),
        dailyCounts: {contributionDateKey(tomorrow): 77},
      ),
    );
    await awaitText('No contribution calendar count for today.');
    expect(inToday('77 contributions reported today'), findsNothing);
    const futureCheck = 'The calendar’s check time is in the future.';
    expect(inToday(futureCheck), findsOneWidget);
    await tester.ensureVisible(inToday(futureCheck));
    await tester.pumpAndSettle();
    expectFactAnnouncement(
      'Loaded contribution calendar: No contribution calendar count for today. '
      '$futureCheck',
    );
    expect(inToday('1 loaded public event dated today'), findsOneWidget);
    expect(oldCalendarNote, findsNothing);
    expect(checkedTodayNote, findsNothing);
    expect(requests(), [for (final count in beforeResume) count + 3]);

    await applyCalendar(
      ContributionSummary(dailyCounts: {contributionDateKey(tomorrow): 55}),
    );
    expect(
      inToday('No contribution calendar count for today.'),
      findsOneWidget,
    );
    expect(inToday('55 contributions reported today'), findsNothing);
    const missingCheck = 'The calendar does not report when it was checked.';
    expect(inToday(missingCheck), findsOneWidget);
    expect(inToday(futureCheck), findsNothing);
    await tester.ensureVisible(inToday(missingCheck));
    await tester.pumpAndSettle();
    expectFactAnnouncement(
      'Loaded contribution calendar: No contribution calendar count for today. '
      '$missingCheck',
    );
    expect(oldCalendarNote, findsNothing);
    expect(checkedTodayNote, findsNothing);
    expect(requests(), [for (final count in beforeResume) count + 4]);

    await tester.tap(find.byKey(const ValueKey('navigation-/profile')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Opening Profile');
    final disconnect = find.text('Disconnect');
    await tester.ensureVisible(disconnect);
    await tester.pumpAndSettle();
    expect(disconnect.hitTestable(), findsOneWidget);
    await tester.tap(disconnect);
    await tester.pumpAndSettle();
    expect(
      tester.takeException(),
      isNull,
      reason: 'Opening Disconnect confirmation',
    );
    final confirm = find.widgetWithText(FilledButton, 'Disconnect');
    expect(confirm.hitTestable(), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(provider.disconnectCalls, 1);
    await tester.tap(find.byKey(const ValueKey('navigation-/')));
    await tester.pumpAndSettle();
    expect(todayCard, findsNothing);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
  }
}
