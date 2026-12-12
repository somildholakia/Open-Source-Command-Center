import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/contributions/presentation/pages/contributions_page.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _ConsistencyAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'progress-consistency-fixture',
    displayName: 'Consistency fixture',
  );
}

/// The real Progress route derives its score from saved calendar observations
/// only. Refresh is deliberate and requests use a synthetic adapter.
Future<void> exerciseProgressConsistency(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-consistency';
  const account = 'github:$username';
  final fetched = DateTime(2026, 3, 15, 12);
  const partialCounts = <String, int>{
    '2026-03-07': 180, // Outside the seven completed days.
    '2026-03-08': 3,
    '2026-03-09': 0,
    '2026-03-10': 0,
    '2026-03-12': 1,
    '2026-03-14': 0,
    '2026-03-15': 999, // The snapshot day is not complete.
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
      ContributionSummary(dailyCounts: partialCounts, fetchedAt: fetched),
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
  final card = find.byKey(const ValueKey('progress-weekly-consistency'));
  Finder inCard(String label) =>
      find.descendant(of: card, matching: find.text(label));
  Finder dayRow(int day) => find.byKey(
    ValueKey(
      'weekly-consistency-day-2026-03-${day.toString().padLeft(2, '0')}',
    ),
  );
  Finder dayValue(int day, String value) =>
      find.descendant(of: dayRow(day), matching: find.text(value));
  Finder nav(String route) => find.byKey(ValueKey('navigation-$route'));
  Future<void> waitFor(Finder target, String label) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (target.evaluate().isNotEmpty) return;
    }
    fail('Weekly consistency did not show $label');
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
      App(authService: _ConsistencyAuth(), developerProvider: provider),
    );
    await waitFor(nav('/progress'), 'the Progress route');
    await tap(nav('/progress'));
    final incomplete = inCard('5 of 7 days reported');
    await waitFor(incomplete, 'the saved calendar coverage');
    expect(inCard('Saved contribution calendar'), findsOneWidget);
    final failedCalendar = inCard(
      'Could not refresh the contribution calendar. Showing saved data.',
    );
    await waitFor(failedCalendar, 'the saved calendar refresh notice');
    final semantics = tester.ensureSemantics();
    try {
      expect(
        tester
            .getSemantics(failedCalendar)
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
    } finally {
      semantics.dispose();
    }
    expect(
      inCard('Score unavailable until all 7 days are reported.'),
      findsOneWidget,
    );
    expect(inCard('2 active days observed'), findsOneWidget);
    expect(inCard('29%'), findsNothing);
    expect(inCard('0%'), findsNothing);
    final localization = MaterialLocalizations.of(tester.element(card));
    final start = localization.formatCompactDate(DateTime(2026, 3, 8));
    final end = localization.formatCompactDate(DateTime(2026, 3, 14));
    expect(inCard('$start to $end'), findsOneWidget);
    final cutoff = localization.formatMediumDate(fetched);
    final nextSnapshot = DateTime(2026, 3, 16, 12);
    final nextCutoff = localization.formatMediumDate(nextSnapshot);
    final before = requests();

    expect(dayRow(8), findsNothing);
    await tap(inCard('How this score works'));
    expect(inCard('7 days in this window'), findsOneWidget);
    expect(inCard('Only complete days before $cutoff count.'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => switch (widget.key) {
          ValueKey<String>(:final value) => value.startsWith(
            'weekly-consistency-day-',
          ),
          _ => false,
        },
      ),
      findsNWidgets(7),
    );
    expect(dayValue(8, '3 contributions'), findsOneWidget);
    expect(dayValue(9, '0 contributions'), findsOneWidget);
    expect(dayValue(11, 'Not reported'), findsOneWidget);
    expect(dayValue(13, 'Not reported'), findsOneWidget);
    expect(dayRow(7), findsNothing);
    expect(dayRow(15), findsNothing);
    expect(
      inCard('One or more contributions makes a day active.'),
      findsOneWidget,
    );
    expect(
      inCard(
        'This measures consistency, not the quality or value of your work.',
      ),
      findsOneWidget,
    );
    expect(requests(), before);
    final openHistory = find.widgetWithText(
      TextButton,
      'View contribution calendar',
    );
    expect(openHistory, findsOneWidget);
    await tester.ensureVisible(openHistory);
    await tester.pumpAndSettle();
    expect(tester.getSize(openHistory).height, greaterThanOrEqualTo(48));
    final openCounts = tester.widget<TextButton>(openHistory).onPressed!;
    openCounts();
    openCounts();
    await tester.pumpAndSettle();
    expect(find.byType(ContributionsPage), findsOneWidget);
    expect(card, findsNothing);
    expect(requests(), before);
    await tap(find.byTooltip('Back'));
    expect(find.byType(ContributionsPage), findsNothing);
    expect(
      inCard('One or more contributions makes a day active.'),
      findsOneWidget,
    );
    expect(incomplete, findsOneWidget);
    expect(requests(), before);

    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        fetchedAt: fetched,
        dailyCounts: {...partialCounts, '2026-03-11': 0, '2026-03-13': 12},
      );
    final refresh = find.byTooltip('Refresh GitHub data');
    await tap(refresh);
    await waitFor(inCard('43%'), 'the complete 3-of-7 score');
    expect(inCard('3 of 7 days active'), findsOneWidget);
    expect(inCard('Loaded contribution calendar'), findsOneWidget);
    expect(failedCalendar, findsNothing);
    expect(inCard('7 of 7 days reported'), findsOneWidget);
    expect(dayValue(11, '0 contributions'), findsOneWidget);
    expect(dayValue(13, '12 contributions'), findsOneWidget);
    expect(dayRow(15), findsNothing);
    expect(incomplete, findsNothing);
    expect(requests(), [for (final count in before) count + 1]);

    provider.contributions = ContributionSummary(
      fetchedAt: nextSnapshot,
      dailyCounts: {
        for (var day = 9; day <= 15; day++)
          contributionDateKey(DateTime(2026, 3, day)): 0,
      },
    );
    await tap(refresh);
    await waitFor(inCard('0%'), 'the fully observed zero score');
    expect(inCard('0 of 7 days active'), findsOneWidget);
    expect(
      inCard('Only complete days before $nextCutoff count.'),
      findsOneWidget,
    );
    expect(inCard('Only complete days before $cutoff count.'), findsNothing);
    expect(dayRow(8), findsNothing);
    expect(dayValue(15, '0 contributions'), findsOneWidget);
    expect(dayRow(16), findsNothing);
    expect(
      find.text('No XP-earning work appears in the available data yet.'),
      findsOneWidget,
    );
    expect(inCard('7 of 7 days reported'), findsOneWidget);
    expect(requests(), [for (final count in before) count + 2]);

    await tap(nav('/profile'));
    await tap(find.text('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tap(nav('/progress'));
    expect(card, findsNothing);
    openCounts();
    await tester.pumpAndSettle();
    expect(find.byType(ContributionsPage), findsNothing);
    expect(provider.disconnectCalls, 1);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
