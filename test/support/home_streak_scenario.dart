import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_lifecycle_cycle.dart';
import 'fake_developer_provider.dart';

class _StreakAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'home-streak-fixture',
    displayName: 'Streak fixture',
  );
}

/// Actual Home route with a saved calendar and public activity. The connected
/// identity and all events are disposable fixture data.
Future<void> exerciseHomeStreak(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-streak';
  const account = 'github:$username';
  final today = DateTime(2026, 11, 29, 12);
  final tomorrow = DateTime(2026, 11, 30, 8);
  var clock = today;
  final yesterday = ContributionWindow.shiftDay(today, -1);
  final prior = ContributionWindow.shiftDay(today, -2);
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
    payload: ProviderSnapshotCodec.encodeContributions(
      ContributionSummary(
        fetchedAt: yesterday,
        dailyCounts: {
          contributionDateKey(prior): 4,
          contributionDateKey(yesterday): 5,
          contributionDateKey(today): 7, // Beyond the saved observation.
        },
      ),
    ),
    schemaVersion: 1,
  );

  DeveloperActivity event(String id, DateTime at, {bool reported = true}) =>
      DeveloperActivity(
        id: id,
        type: DeveloperActivityType.pullRequestReviewed,
        repository: '$username/sample',
        title: id,
        timestamp: at,
        timestampReported: reported,
      );
  await cache.write(
    accountId: account,
    namespace: 'activity',
    payload: {
      'items': ProviderSnapshotCodec.encodeActivities([
        event('undated-review', today, reported: false),
        event('future-review', DateTime(2026, 11, 30, 21)),
      ]),
    },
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
  final card = find.byKey(const ValueKey('home-current-streak'));
  Finder inCard(String label) =>
      find.descendant(of: card, matching: find.text(label));
  Finder nav(String route) => find.byKey(ValueKey('navigation-$route'));

  Future<void> waitFor(Finder target, String label) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (target.evaluate().isNotEmpty) return;
    }
    fail('Home streak did not show $label');
  }

  Future<void> tap(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  try {
    await tester.pumpWidget(
      App(
        authService: _StreakAuth(),
        developerProvider: provider,
        progressionClock: () => clock,
      ),
    );
    final saved = inCard('Includes saved GitHub data.');
    await waitFor(saved, 'the saved data label');
    expect(inCard('2 days'), findsOneWidget);
    void expectStreakAnnouncement(String duration) {
      final semantics = tester.ensureSemantics();
      try {
        final node = find.bySemanticsLabel('Current streak: $duration');
        expect(node, findsOneWidget);
        expect(tester.getSemantics(node).flagsCollection.isLiveRegion, isTrue);
      } finally {
        semantics.dispose();
      }
    }

    expectStreakAnnouncement('2 days');
    expect(
      inCard('Today’s work may be missing from the saved data.'),
      findsOneWidget,
    );
    expect(inCard('3 days'), findsNothing);
    expect(inCard('Activity recorded today.'), findsNothing);
    final before = requests();
    await tap(inCard('Streak details'));
    expect(inCard('Longest observed run: 2 days'), findsOneWidget);
    final date = MaterialLocalizations.of(tester.element(card)).formatFullDate;
    expect(
      inCard('Last recorded activity: ${date(yesterday)}'),
      findsOneWidget,
    );
    expect(requests(), before);

    clock = tomorrow;
    await simulateForegroundReturn(tester);
    await waitFor(inCard('0 days'), 'rollover after an unobserved day');
    expectStreakAnnouncement('0 days');
    expect(inCard('No active streak in the available data.'), findsOneWidget);
    expect(inCard('Longest observed run: 2 days'), findsOneWidget);
    expect(requests(), before);

    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        fetchedAt: tomorrow,
        dailyCounts: {
          contributionDateKey(prior): 4,
          contributionDateKey(yesterday): 5,
          contributionDateKey(today): 0,
          contributionDateKey(tomorrow): 1,
        },
      )
      ..activities = [event('documented-review', DateTime(2026, 11, 30, 7))];
    await tap(find.byTooltip('Refresh GitHub data'));
    await waitFor(inCard('1 day'), 'freshly reported work');
    expect(inCard('Activity recorded today.'), findsOneWidget);
    expect(
      inCard('Today’s work may be missing from the saved data.'),
      findsNothing,
    );
    expect(inCard('Based on loaded GitHub data.'), findsOneWidget);
    expect(inCard('Longest observed run: 2 days'), findsOneWidget);
    expect(saved, findsNothing);
    expect(requests(), [for (final count in before) count + 1]);

    await tap(nav('/profile'));
    await tap(find.text('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tap(nav('/'));
    expect(inCard('Connect GitHub to track your streak.'), findsOneWidget);
    expect(inCard('0 days'), findsNothing);
    expect(inCard('Streak details'), findsNothing);
    expect(provider.disconnectCalls, 1);
    provider
      ..dataFailure = const RateLimited()
      ..profile = const DeveloperProfile(
        id: 'fixture-streak-replacement',
        username: 'fixture-streak-replacement',
        displayName: '',
        avatarUrl: '',
        profileUrl: '',
      );
    await tap(nav('/profile'));
    await tap(find.widgetWithText(FilledButton, 'Connect GitHub'));
    await tap(nav('/'));
    await waitFor(
      inCard('No activity data is available for a streak yet.'),
      'the replacement account’s unavailable streak',
    );
    expect(inCard('1 day'), findsNothing);
    expect(inCard('0 days'), findsNothing);
    expect(inCard('Streak details'), findsNothing);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
