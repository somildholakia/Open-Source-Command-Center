import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/theme/theme_preference.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/progress_quest_card.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_lifecycle_cycle.dart';
import 'fake_developer_provider.dart';

class _QuestAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'home-quest-fixture', displayName: 'Quest fixture');
}

/// Exercises Home's real, scoped quest workflow, with local Android storage
/// and a synthetic GitHub transport. Details and date changes are read-only.
Future<void> exerciseHomeDailyQuest(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-quest';
  const account = 'github:$username';
  final today = DateTime(2026, 11, 29, 19);
  final tomorrow = DateTime(2026, 11, 30, 10);
  var clock = today;
  final cache = LocalSnapshotStore(prefs);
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
  await cache.write(
    accountId: account,
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(
      ContributionSummary(
        dailyCounts: {
          contributionDateKey(today): 1,
          contributionDateKey(tomorrow): 9,
        },
        fetchedAt: today,
      ),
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
  final home = find.byKey(const ValueKey('navigation-/'));
  final progress = find.byKey(const ValueKey('navigation-/progress'));
  Finder questStatus(String quest, String status) => find.descendant(
    of: find.widgetWithText(ProgressQuestCard, quest),
    matching: find.text(status),
  );
  void expectReadable(Finder finder) {
    expect(finder, findsOneWidget);
    final element = tester.element(finder);
    final fills = <Color>[];
    element.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is Container) {
        final decoration = widget.decoration;
        if (decoration is BoxDecoration && decoration.color != null) {
          fills.add(decoration.color!);
        }
      }
      return true;
    });
    final background = fills.reversed.fold(
      Theme.of(element).scaffoldBackgroundColor,
      (below, above) => Color.alphaBlend(above, below),
    );
    final label = tester.widget<Text>(finder);
    final foreground = Color.alphaBlend(label.style!.color!, background);
    final a = foreground.computeLuminance();
    final b = background.computeLuminance();
    final contrast = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    expect(
      contrast,
      greaterThanOrEqualTo(4.5),
      reason: 'Quest status must remain readable against its painted surface.',
    );
  }

  Future<void> checkProgressContrast() async {
    final initialTheme = ThemePreference.notifier.value;
    final daily = find.widgetWithText(ProgressQuestCard, 'Daily Commit');
    try {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        ThemePreference.notifier.value = mode;
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(daily)).brightness,
          mode == ThemeMode.light ? Brightness.light : Brightness.dark,
        );
        for (final label in [
          find.text('RESETS MONDAY'),
          find.text('RESETS AT MIDNIGHT'),
          find.descendant(
            of: daily,
            matching: find.textContaining(RegExp(r'^\+\d+ XP$')),
          ),
          find.descendant(
            of: daily,
            matching: find.textContaining(RegExp(r'^RESETS ')),
          ),
          questStatus(
            'Daily Commit',
            'Waiting for a public activity snapshot.',
          ),
        ]) {
          expectReadable(label);
        }
        expect(tester.takeException(), isNull);
      }
    } finally {
      ThemePreference.notifier.value = initialTheme;
      await tester.pumpAndSettle();
    }
  }

  final card = find.byKey(const ValueKey('home-daily-quest'));
  Finder inCard(String title) =>
      find.descendant(of: card, matching: find.text(title));
  Future<void> awaitCard(String wording) async {
    for (var attempt = 0; attempt < 60; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (inCard(wording).evaluate().isNotEmpty) return;
    }
    fail('Home Daily Quest did not show: $wording');
  }

  Future<void> expectLiveCompletionCount(String label) async {
    final semantics = tester.ensureSemantics();
    try {
      final count = inCard(label);
      expect(count, findsOneWidget);
      await tester.ensureVisible(count);
      await tester.pumpAndSettle();
      final data = tester.getSemantics(count).getSemanticsData();
      expect(data.label, label);
      expect(data.flagsCollection.isLiveRegion, isTrue);
    } finally {
      semantics.dispose();
    }
  }

  Future<void> tapVisible(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  try {
    await tester.pumpWidget(
      App(
        authService: _QuestAuth(),
        developerProvider: provider,
        progressionClock: () => clock,
      ),
    );
    await tester.pumpAndSettle();

    // Only the calendar is available. A missing feed is not evidence that
    // either type of activity has a zero count.
    await awaitCard('More quests need activity data.');
    expect(
      inCard('Based on your saved contribution calendar.'),
      findsOneWidget,
    );
    expect(find.text('DAILY QUEST #1'), findsNothing);
    await expectLiveCompletionCount('1 of 3 daily quests confirmed complete');
    final before = requests();
    await tapVisible(inCard('Today’s quest details'));
    expect(inCard('Make 1 contribution today.'), findsOneWidget);
    expect(inCard('Push 1 commit today.'), findsOneWidget);
    expect(inCard('Leave 1 pull request review today.'), findsOneWidget);
    expect(inCard('Waiting for a public activity snapshot.'), findsNWidgets(2));
    expect(inCard('Evidence: saved contribution calendar'), findsOneWidget);
    expect(inCard('Evidence: saved public activity'), findsNothing);
    expect(requests(), before);

    // With no new request, a genuine foreground return shifts the quest
    // window, even while the list is expanded.
    clock = tomorrow;
    await simulateForegroundReturn(tester);
    await tester.pumpAndSettle();
    await awaitCard('Quest progress hasn’t loaded for today.');
    expect(inCard('More quests need activity data.'), findsNothing);
    expect(inCard('1 of 3 daily quests confirmed complete'), findsNothing);
    expect(inCard('0 of 3 daily quests confirmed complete'), findsNothing);
    expect(inCard('Make 1 contribution today.'), findsOneWidget);
    expect(requests(), before);

    await tapVisible(progress);
    expect(
      questStatus(
        'Daily Contribution',
        'Waiting for today’s contribution data.',
      ),
      findsOneWidget,
    );
    expect(questStatus('Daily Contribution', '0 / 1'), findsNothing);
    expect(
      questStatus('Daily Commit', 'Waiting for a public activity snapshot.'),
      findsOneWidget,
    );
    await checkProgressContrast();
    await tapVisible(home);
    await awaitCard('Quest progress hasn’t loaded for today.');
    if (inCard('Make 1 contribution today.').evaluate().isEmpty) {
      await tapVisible(inCard('Today’s quest details'));
    }
    expect(requests(), before);

    final refresh = find.byTooltip('Refresh GitHub data');
    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        dailyCounts: {contributionDateKey(tomorrow): 1},
        fetchedAt: tomorrow,
      )
      ..activities = [
        DeveloperActivity(
          id: 'undated-review',
          type: DeveloperActivityType.pullRequestReviewed,
          repository: '$username/sample',
          title: 'Undated synthetic review',
          timestamp: tomorrow.subtract(const Duration(hours: 1)),
          timestampReported: false,
        ),
        DeveloperActivity(
          id: 'future-push',
          type: DeveloperActivityType.commitPushed,
          commitCount: 1,
          repository: '$username/sample',
          title: 'Future synthetic push',
          timestamp: tomorrow.add(const Duration(hours: 1)),
        ),
      ];
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    await awaitCard('Daily Commit');
    expect(inCard('Daily Commit'), findsNWidgets(2));
    expect(inCard('Completed'), findsOneWidget);
    expect(inCard('Based on your loaded public activity.'), findsOneWidget);
    expect(inCard('Evidence: loaded contribution calendar'), findsOneWidget);
    expect(inCard('Evidence: loaded public activity'), findsNWidgets(2));
    expect(inCard('Waiting for a public activity snapshot.'), findsNothing);
    expect(requests(), [for (final count in before) count + 1]);

    await tapVisible(progress);
    expect(questStatus('Daily Contribution', 'COMPLETED'), findsOneWidget);
    expect(questStatus('Daily Commit', '0 / 1'), findsOneWidget);
    await tapVisible(home);
    await awaitCard('Daily Commit');
    if (inCard('Make 1 contribution today.').evaluate().isEmpty) {
      await tapVisible(inCard('Today’s quest details'));
    }
    expect(requests(), [for (final count in before) count + 1]);

    provider.activities = [
      DeveloperActivity(
        id: 'fixture-push',
        type: DeveloperActivityType.commitPushed,
        commitCount: 1,
        repository: '$username/sample',
        title: 'Synthetic commit',
        timestamp: tomorrow.subtract(const Duration(hours: 2)),
      ),
      DeveloperActivity(
        id: 'fixture-review',
        type: DeveloperActivityType.pullRequestReviewed,
        repository: '$username/sample',
        title: 'Synthetic review',
        timestamp: tomorrow.subtract(const Duration(hours: 1)),
      ),
    ];
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    await awaitCard('All daily quests complete.');
    expect(inCard('Completed'), findsNWidgets(3));
    await expectLiveCompletionCount('3 of 3 daily quests confirmed complete');
    expect(requests(), [for (final count in before) count + 2]);

    await tester.tap(find.byKey(const ValueKey('navigation-/profile')));
    await tester.pumpAndSettle();
    await tapVisible(find.text('Disconnect'));
    await tapVisible(find.widgetWithText(FilledButton, 'Disconnect'));
    await tester.tap(find.byKey(const ValueKey('navigation-/')));
    await tester.pumpAndSettle();
    await awaitCard('Connect GitHub to track today’s quests.');
    expect(inCard('Today’s quest details'), findsNothing);
    expect(inCard('All daily quests complete.'), findsNothing);
    expect(inCard('3 of 3 daily quests confirmed complete'), findsNothing);
    expect(provider.disconnectCalls, 1);
    expect(requests(), [for (final count in before) count + 2]);
    expect(tester.takeException(), isNull, reason: 'Home and Profile reflow');
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
  }
}
