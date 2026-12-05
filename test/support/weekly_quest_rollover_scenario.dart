import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/progress_quest_card.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_lifecycle_cycle.dart';
import 'fake_developer_provider.dart';

class _WeeklyAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'weekly-quest-fixture', displayName: 'Fixture');
}

/// Real Progress route; only the calendar clock, identity and provider data
/// are synthetic. The emulator's device date and timezone are not changed.
Future<void> exerciseWeeklyQuestRollover(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-weekly';
  const account = 'github:$username';
  const other = 'github:unrelated-weekly-fixture';
  const raw = {
    'weekly_contributions@weekly:2026-10-19',
    'weekly_contributions@weekly:2026-10-26',
    'weekly_contributions@weekly:2026-10-27',
    'weekly_issues@weekly:2026-10-25',
    'weekly_pull_requests@weekly:2026-10-27',
  };
  const unrelated = ProgressionRecord(
    completedQuestKeys: {'weekly_issues@weekly:2026-10-19'},
  );
  final history = SharedPrefsProgressionStore(prefs);
  await history.save(account, const ProgressionRecord(completedQuestKeys: raw));
  await history.save(other, unrelated);
  var now = DateTime(2026, 11, 1, 23, 30);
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
      ContributionSummary(dailyCounts: const {'2026-10-26': 5}, fetchedAt: now),
    ),
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    profile: sampleProfile(username: username),
    dataFailure: const RateLimited(),
  );
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];
  Future<void> waitUntil(bool Function() ready, String stage) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Weekly quest fixture did not reach $stage');
  }

  Future<void> requirePersisted(Set<String> expected) async {
    Set<String> stored = {};
    for (var i = 0; i < 40; i++) {
      await prefs.reload();
      stored = SharedPrefsProgressionStore(prefs)
          .load(account)
          .completedQuestKeys;
      if (stored.length == expected.length && stored.containsAll(expected)) {
        return;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(stored, expected);
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> requireCardText(String title, String text) async {
    final card = find.widgetWithText(ProgressQuestCard, title);
    final content = find.descendant(of: card, matching: find.text(text));
    await tester.ensureVisible(content);
    await tester.pumpAndSettle();
    expect(content.hitTestable(), findsOneWidget);
  }

  int reward(String id) =>
      QuestCatalog.all.singleWhere((quest) => quest.id == id).xpReward;

  try {
    await tester.pumpWidget(
      App(
        authService: _WeeklyAuth(),
        developerProvider: provider,
        progressionStore: history,
        progressionClock: () => now,
      ),
    );
    final shell = find.byType(MainShell);
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    final progress = tester.element(shell).read<IntelligenceBloc>();
    QuestProgress tracked(String id) => progress.state.intelligence.quests
        .singleWhere((quest) => quest.id == id);
    await waitUntil(
      () => progress.state.isStale && !progress.state.busy,
      'restored offline week',
    );
    await tap(find.byKey(const ValueKey('navigation-/progress')));
    const weekly = 'weekly_contributions';
    await requireCardText('Week Contributions', 'COMPLETED');
    await requireCardText('Week Pull Requests', 'COMPLETED');
    await requireCardText('Bug Sweeper', 'COMPLETED');
    expect(tracked(weekly).periodKey, 'weekly_contributions@weekly:2026-10-26');
    final earned =
        2 * reward(weekly) +
        reward('weekly_issues') +
        reward('weekly_pull_requests');
    expect(progress.state.intelligence.completedQuestCount, 4);
    expect(progress.state.intelligence.xp.questXp, earned);
    expect(progress.state.intelligence.newlyCompletedQuestKeys, isEmpty);
    await requirePersisted(raw);
    final before = requests();

    now = DateTime(2026, 11, 2, 0, 1);
    await simulateForegroundReturn(tester);
    await waitUntil(
      () =>
          tracked(weekly).periodKey == 'weekly_contributions@weekly:2026-11-02',
      'the real Progress week after local Monday',
    );
    await requireCardText('Week Contributions', 'No calendar dates reported');
    expect(tracked('weekly_pull_requests').isCompleted, isFalse);
    expect(tracked('weekly_issues').isCompleted, isFalse);
    expect(progress.state.intelligence.xp.questXp, earned);
    await requirePersisted(raw);
    expect(requests(), before);

    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        dailyCounts: const {'2026-11-02': 5},
        fetchedAt: now,
      );
    await tap(find.byTooltip('Refresh GitHub data'));
    await waitUntil(
      () => tracked(weekly).isCompleted && !progress.state.busy,
      'new Monday quest completion after explicit refresh',
    );
    await requireCardText('Week Contributions', 'COMPLETED');
    final current = earned + reward(weekly) + reward('daily_contribution');
    expect(progress.state.intelligence.xp.questXp, current);
    expect(progress.state.intelligence.completedQuestCount, 6);
    final expectedKeys = {
      ...raw,
      'weekly_contributions@weekly:2026-11-02',
      'daily_contribution@daily:2026-11-02',
    };
    await requirePersisted(expectedKeys);
    expect(SharedPrefsProgressionStore(prefs).load(other), unrelated);
    expect(requests(), [for (final count in before) count + 1]);

    await tap(find.byTooltip('Refresh GitHub data'));
    await waitUntil(() => !progress.state.busy, 'same-week repeated refresh');
    expect(progress.state.intelligence.xp.questXp, current);
    expect(progress.state.intelligence.completedQuestCount, 6);
    await requirePersisted(expectedKeys);
    expect(requests(), [for (final count in before) count + 2]);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
