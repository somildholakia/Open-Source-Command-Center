import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/activity/presentation/pages/activity_page.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/progress_quest_card.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activity_feed_test_helpers.dart';
import 'fake_developer_provider.dart';

class _QuestEvidenceAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'quest-evidence-fixture', displayName: 'Fixture');
}

/// Actual Progress and Profile tabs, real platform preferences on Android,
/// no live identity, clock changes to the device, or provider connections.
Future<void> exerciseWeeklyQuestEvidence(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-weekly-evidence';
  const account = 'github:$username';
  final now = DateTime(2026, 7, 8, 12);
  final history = SharedPrefsProgressionStore(prefs);
  await history.save(
    account,
    const ProgressionRecord(
      completedQuestKeys: {'weekly_issues@weekly:2026-07-06'},
    ),
  );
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

  final calendar = ContributionSummary(
    dailyCounts: const {'2026-07-06': 0, '2026-07-07': 0},
    fetchedAt: DateTime(2026, 7, 7, 18),
  );
  await LocalSnapshotStore(prefs).write(
    accountId: account,
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(calendar),
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    profile: sampleProfile(username: username),
    repositories: [sampleRepository()],
    dataFailure: const RateLimited(),
  );

  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];

  Future<void> waitUntil(bool Function() ready, String stage) async {
    for (var i = 0; i < 65; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Weekly evidence fixture did not reach $stage');
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> visible(Finder finder) async {
    expect(finder, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(finder), alignment: .45);
    await tester.pumpAndSettle();
    expect(
      finder.hitTestable(),
      findsOneWidget,
      reason: 'Evidence should be visible at ${tester.getRect(finder)}.',
    );
  }

  Finder quest(String title, String text) => find.descendant(
    of: find.widgetWithText(ProgressQuestCard, title),
    matching: find.text(text),
  );

  final disclosure = find.widgetWithText(
    ExpansionTile,
    'Weekly quest evidence',
  );
  final openFeed = find.widgetWithText(
    TextButton,
    'View loaded public activity',
  );
  final week = find.textContaining('Local week:');
  const coverage =
      ' calendar days reported. Missing dates are not zero contributions.';
  final progressTab = find.byKey(const ValueKey('navigation-/progress'));
  final profileTab = find.byKey(const ValueKey('navigation-/profile'));
  Finder evidenceText(String label) =>
      find.descendant(of: disclosure, matching: find.text(label));
  Future<void> expectEvidenceAnnouncement(
    String label, {
    String? detail,
  }) async {
    final target = evidenceText(label);
    await visible(target);
    final data = tester.getSemantics(target).getSemanticsData();
    expect(data.flagsCollection.isLiveRegion, isTrue);
    expect(data.label, contains(label));
    if (detail != null) expect(data.label, contains(detail));
  }

  final semantics = tester.ensureSemantics();
  try {
    // Saved zero calendar days are real coverage. Add a saved repository so
    // the full Progress view exists independently of weekly quest counts.
    await LocalSnapshotStore(prefs).write(
      accountId: account,
      namespace: 'repositories',
      payload: {
        'items': ProviderSnapshotCodec.encodeRepositories([sampleRepository()]),
      },
      schemaVersion: 1,
    );
    await tester.pumpWidget(
      App(
        authService: _QuestEvidenceAuth(),
        developerProvider: provider,
        progressionStore: history,
        progressionClock: () => now,
      ),
    );
    final shell = find.byType(MainShell);
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    final integration = tester.element(shell).read<IntegrationBloc>();
    await waitUntil(
      () =>
          integration.state.failure is RateLimited && !integration.state.isBusy,
      'saved calendar restore and failed transport',
    );
    final initial = requests();
    await prefs.reload();
    final priorKeys = history.load(account).completedQuestKeys;
    await tap(progressTab);
    expect(
      find.descendant(
        of: disclosure,
        matching: find.text('Saved contribution calendar'),
      ),
      findsNothing,
    );
    await visible(week);
    final date = MaterialLocalizations.of(tester.element(week))
        .formatCompactDate;
    expect(
      tester.widget<Text>(week).data,
      'Local week: ${date(DateTime(2026, 7, 6))} – ${date(DateTime(2026, 7, 12))}',
    );
    expect(tester.getSize(disclosure).height, greaterThanOrEqualTo(48));
    await tap(disclosure);
    await visible(find.text('Counts through ${date(now)}.'));
    // Progress also shows a separate rolling seven-day consistency card.
    expect(
      find.descendant(
        of: disclosure,
        matching: find.text('Saved contribution calendar'),
      ),
      findsOneWidget,
    );
    await visible(find.text('2 of 3$coverage'));
    await expectEvidenceAnnouncement(
      'Saved contribution calendar',
      detail: '2 of 3 calendar days reported.',
    );
    await expectEvidenceAnnouncement('Public activity unavailable');
    await visible(
      find.text('Week Contributions uses the calendar, not the feed.'),
    );
    expect(openFeed, findsNothing);
    await visible(quest('Week Contributions', '0 / 5'));
    await visible(quest('Week Pull Requests', 'No dated activity to count'));
    expect(quest('Week Pull Requests', '0 / 2'), findsNothing);
    await visible(quest('Bug Sweeper', 'COMPLETED'));
    expect(requests(), initial);
    await prefs.reload();
    expect(history.load(account).completedQuestKeys, priorKeys);

    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        dailyCounts: const {},
        fetchedAt: now,
      );
    final refresh = find.byTooltip('Refresh GitHub data');
    await tap(refresh);
    await waitUntil(
      () => !integration.state.isBusy && integration.state.hasActivitySnapshot,
      'loaded empty activity and empty calendar',
    );
    await expectEvidenceAnnouncement(
      'Loaded public activity',
      detail: 'This public activity snapshot is empty.',
    );
    await expectEvidenceAnnouncement(
      'Loaded contribution calendar',
      detail: '0 of 3 calendar days reported.',
    );
    expect(openFeed, findsOneWidget);
    await visible(quest('Week Pull Requests', '0 / 2'));
    await visible(quest('Week Contributions', '0 / 5'));
    expect(requests(), [for (final count in initial) count + 1]);

    provider.activities = [
      sampleActivity(
        id: 'weekly-evidence-pr',
        title: 'Weekly fixture public review',
        type: DeveloperActivityType.pullRequestOpened,
        timestamp: DateTime(2026, 7, 7, 14),
      ),
      sampleActivity(
        id: 'weekly-evidence-star',
        type: DeveloperActivityType.starred,
        timestamp: DateTime(2026, 7, 8, 9),
      ),
      sampleActivity(
        id: 'weekly-evidence-future',
        type: DeveloperActivityType.pullRequestMerged,
        timestamp: DateTime(2026, 7, 8, 20),
      ),
    ];
    await tap(refresh);
    await expectEvidenceAnnouncement(
      'Loaded public activity',
      detail: 'Dated events in this week’s loaded feed: 2.',
    );
    await visible(quest('Week Contributions', '1 / 5'));
    await visible(quest('Weekly Consistency', '1 / 3'));
    await visible(quest('Week Pull Requests', '1 / 2'));
    expect(requests(), [for (final count in initial) count + 2]);
    await visible(openFeed);
    expect(tester.getSize(openFeed).height, greaterThanOrEqualTo(48));
    final openSavedFeed = tester.widget<TextButton>(openFeed).onPressed!;
    final beforeDrillDown = requests();
    openSavedFeed();
    openSavedFeed();
    await tester.pumpAndSettle();
    expect(find.byType(ActivityPage), findsOneWidget);
    await revealActivityText(tester, 'Weekly fixture public review');
    expect(find.text('Weekly fixture public review'), findsOneWidget);
    expect(requests(), beforeDrillDown);
    await tap(find.byTooltip('Back'));
    expect(find.byType(ActivityPage), findsNothing);
    await expectEvidenceAnnouncement(
      'Loaded public activity',
      detail: 'Dated events in this week’s loaded feed: 2.',
    );
    expect(requests(), beforeDrillDown);

    provider.contributions = ContributionSummary(
      dailyCounts: const {'2026-07-05': 4},
      fetchedAt: now,
    );
    await tap(refresh);
    await visible(find.text('0 of 3$coverage'));
    await visible(
      find.text(
        'The calendar has entries, but no dates are reported for this week. Week Contributions does not use the feed instead.',
      ),
    );
    await visible(quest('Week Contributions', 'No calendar dates reported'));
    await visible(quest('Week Pull Requests', '1 / 2'));
    await visible(quest('Bug Sweeper', 'COMPLETED'));
    expect(requests(), [for (final count in initial) count + 3]);

    await tap(profileTab);
    await tap(find.text('Disconnect'));
    final confirmation = find.widgetWithText(FilledButton, 'Disconnect');
    await tap(confirmation);
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'local disconnect',
    );
    await tap(progressTab);
    expect(disclosure, findsNothing);
    openSavedFeed();
    await tester.pumpAndSettle();
    expect(find.byType(ActivityPage), findsNothing);
    expect(quest('Bug Sweeper', 'COMPLETED'), findsNothing);
    expect(requests(), [for (final count in initial) count + 3]);
    expect(provider.disconnectCalls, 1);
    expect(tester.takeException(), isNull);
  } finally {
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
