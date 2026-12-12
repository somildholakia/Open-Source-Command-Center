import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_stat_card.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contribution_trend_card.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'text_contrast_test_helpers.dart';
import 'fake_developer_provider.dart';

class _ComparisonAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'contribution-comparison-fixture',
    displayName: 'Comparison fixture',
  );
}

/// Saved coverage on the actual Contributions route, refreshed only through
/// the explicit UI control. Both weekly detail groups are calculated locally.
Future<void> exerciseContributionComparison(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-compare';
  const account = 'github:$username';
  final fetched = DateTime(2026, 3, 15, 12);
  final counts = {
    for (var i = 1; i <= 14; i++)
      if (i != 3) contributionDateKey(DateTime(2026, 3, i)): i == 7 ? 0 : 2,
    '2026-03-15': 912,
  };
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
    accountId: account,
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(
      ContributionSummary(dailyCounts: counts, fetchedAt: fetched),
    ),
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
  final card = find.byType(ContributionTrendCard);
  final breakdown = find.byKey(const ValueKey('contribution-trend-breakdown'));
  Finder inCard(String label) =>
      find.descendant(of: card, matching: find.text(label));
  Finder inDay(int day, String label) => find.descendant(
    of: find.byKey(
      ValueKey('trend-day-${contributionDateKey(DateTime(2026, 3, day))}'),
    ),
    matching: find.text(label),
  );
  Finder nav(String route) => find.byKey(ValueKey('navigation-$route'));
  Future<void> awaitVisible(Finder target, String label) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (target.evaluate().isNotEmpty) return;
    }
    fail('Contribution comparison did not show $label');
  }

  Future<void> tap(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  final semantics = tester.ensureSemantics();
  Future<void> expectLiveStatus(String label) async {
    final status = find.text(label);
    await tester.ensureVisible(status);
    await tester.pump(const Duration(milliseconds: 300));
    final node = tester.getSemantics(status).getSemanticsData();
    expect(node.label, label);
    expect(node.flagsCollection.isLiveRegion, isTrue);
  }

  try {
    await tester.pumpWidget(
      App(
        authService: _ComparisonAuth(),
        developerProvider: provider,
        progressionClock: () => fetched,
      ),
    );
    await awaitVisible(nav('/contributions'), 'the route');
    await tap(nav('/contributions'));
    final annual = find.widgetWithText(ChoiceChip, 'Last 12 Months');
    await awaitVisible(annual, 'calendar period controls');
    final stats = find.byType(ContributionStatCard);
    expect(stats, findsNWidgets(6));
    for (var index = 0; index < 6; index++) {
      final stat = stats.at(index);
      final value = tester.widget<ContributionStatCard>(stat).value;
      final label = find.descendant(of: stat, matching: find.text(value));
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      expectReadableText(tester, label);
    }
    if (!tester.widget<ChoiceChip>(annual).selected) await tap(annual);
    final partial = inCard('13 of 14 complete calendar days are recorded.');
    await awaitVisible(partial, 'the saved calendar coverage');
    await expectLiveStatus(
      'GitHub rate limit reached. Try again in a little while. '
      'Showing saved data where available.',
    );
    final retryLabel = find.text('Retry calendar refresh');
    expect(retryLabel, findsOneWidget);
    await tester.ensureVisible(retryLabel);
    await tester.pumpAndSettle();
    final retryData = tester.getSemantics(retryLabel).getSemanticsData();
    expect(retryData.label, 'Retry calendar refresh');
    expect(retryData.flagsCollection.isLiveRegion, isFalse);

    expect(inCard('Saved contribution calendar'), findsOneWidget);
    final snapshotDay = MaterialLocalizations.of(tester.element(card))
        .formatMediumDate(fetched);
    final cutoff = inCard(
      'Only complete days before $snapshotDay are compared.',
    );
    expect(cutoff, findsOneWidget);
    expect(inCard('6 of 7 days recorded'), findsOneWidget);
    expect(inCard('7 of 7 days recorded'), findsOneWidget);
    expect(breakdown, findsNothing);
    final before = requests();
    await tap(inCard('View comparison days'));
    expect(breakdown, findsOneWidget);
    expect(inDay(3, 'Not reported'), findsOneWidget);
    expect(inDay(7, '0 contributions'), findsOneWidget);
    expect(inDay(14, '2 contributions'), findsOneWidget);
    expect(find.byKey(const ValueKey('trend-day-2026-03-15')), findsNothing);
    expect(inCard('14 contributions · 2 more'), findsNothing);
    expect(requests(), before);

    // The comparison is tied to the snapshot, not the chosen heatmap page.
    final position = find.byKey(
      const ValueKey('contribution-history-position'),
    );
    final latest = find.widgetWithText(TextButton, 'Latest weeks');
    final initialPosition = tester.widget<Text>(position).data;
    expect(tester.widget<TextButton>(latest).onPressed, isNull);
    await tap(find.text('Earlier weeks'));
    expect(cutoff, findsOneWidget);
    expect(inDay(3, 'Not reported'), findsOneWidget);
    expect(inDay(14, '2 contributions'), findsOneWidget);
    expect(partial, findsOneWidget);
    await tap(find.text('Later weeks'));
    expect(tester.widget<Text>(position).data, initialPosition);
    await tap(find.text('Earlier weeks'));
    await tap(find.text('Earlier weeks'));
    expect(tester.widget<Text>(position).data, isNot(initialPosition));
    await tester.ensureVisible(latest);
    expect(tester.getSize(latest).height, greaterThanOrEqualTo(48));
    await tap(latest);
    expect(tester.widget<Text>(position).data, initialPosition);
    expect(tester.widget<TextButton>(latest).onPressed, isNull);
    expect(inDay(3, 'Not reported'), findsOneWidget);
    expect(partial, findsOneWidget);
    expect(requests(), before);

    final refreshGate = Completer<void>();
    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        fetchedAt: fetched,
        dailyCounts: {...counts, '2026-03-03': 2},
      )
      ..onFetch = () => refreshGate.future;
    final retry = find.widgetWithText(TextButton, 'Retry calendar refresh');
    final staleRetry = tester.widget<TextButton>(retry).onPressed!;
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    final retryCenter = tester.getCenter(retry);
    await tester.tapAt(retryCenter);
    await tester.tapAt(retryCenter);
    await awaitVisible(
      find.text('Checking GitHub for updates. Showing saved calendar.'),
      'refresh with saved data',
    );
    expect(partial, findsOneWidget);
    expect(inDay(7, '0 contributions'), findsOneWidget);
    expect(retry, findsNothing);
    await expectLiveStatus(
      'Checking GitHub for updates. Showing saved calendar.',
    );
    provider.onFetch = null;
    refreshGate.complete();
    await awaitVisible(
      inCard('14 contributions · 2 more'),
      'a complete comparison',
    );
    expect(partial, findsNothing);
    expect(inCard('Loaded contribution calendar'), findsOneWidget);
    expect(inDay(3, '2 contributions'), findsOneWidget);
    expect(inDay(7, '0 contributions'), findsOneWidget);
    expect(requests(), [for (final count in before) count + 1]);
    // An activation delivered from an old painted card after a completed
    // refresh must not start a second request or change the replacement view.
    staleRetry();
    await tester.pumpAndSettle();
    expect(requests(), [for (final count in before) count + 1]);
    expect(inCard('Loaded contribution calendar'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final month = find.widgetWithText(ChoiceChip, 'This Month');
    await tap(month);
    expect(card, findsNothing);
    await tap(find.widgetWithText(ChoiceChip, 'Last 12 Months'));
    expect(inCard('14 contributions · 2 more'), findsOneWidget);
    expect(breakdown, findsNothing);
    expect(requests(), [for (final count in before) count + 1]);

    await tap(nav('/profile'));
    await tap(find.text('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tap(nav('/contributions'));
    expect(card, findsNothing);
    expect(provider.disconnectCalls, 1);
    expect(
      tester.takeException(),
      isNull,
      reason: '320/800dp Contributions and Profile reflow',
    );
  } finally {
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
