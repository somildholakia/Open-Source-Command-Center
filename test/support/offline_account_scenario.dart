import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/core/theme/theme_preference.dart';
import 'package:opensource_command_center/features/activity/presentation/pages/activity_page.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_item.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_milestones_card.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_calendar.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_header.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_overview.dart';
import 'package:opensource_command_center/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/dashboard_activity_summary.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/integrations/presentation/widgets/github_connection_card.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_section_card.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/progress_achievement_card.dart';
import 'package:opensource_command_center/features/repositories/presentation/widgets/repository_list.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activity_contrast_test_helpers.dart';
import 'activity_feed_test_helpers.dart';
import 'app_lifecycle_cycle.dart';
import 'clipboard_test_helpers.dart';
import 'fake_developer_provider.dart';
import 'text_contrast_test_helpers.dart';

class _FixtureAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'offline-fixture',
    email: 'fixture@example.invalid',
    displayName: 'Fixture Developer',
  );
}

class _GatedProgressionStore extends SharedPrefsProgressionStore {
  _GatedProgressionStore(super.preferences);

  final clearedAccounts = <String>[];
  Future<void> Function()? beforeClear;

  @override
  Future<void> clear(String accountId) async {
    clearedAccounts.add(accountId);
    await beforeClear?.call();
    await super.clear(accountId);
  }
}

class _FixtureGitHub extends FakeDeveloperProvider {
  _FixtureGitHub({
    required super.profile,
    required super.contributions,
    required super.repositories,
    required super.activities,
  }) : super(connected: true);

  bool failActivity = false;
  bool failContributions = false;
  ProviderFailure? contributionFailure;

  @override
  Future<List<DeveloperActivity>> fetchActivity({int limit = 30}) async {
    if (failActivity) {
      fetchActivityCalls++;
      throw const NetworkUnavailable();
    }
    return super.fetchActivity(limit: limit);
  }

  @override
  Future<ContributionSummary> fetchContributions() async {
    if (contributionFailure case final failure?) {
      fetchContributionsCalls++;
      throw failure;
    }
    if (failContributions) throw const NetworkUnavailable();
    return super.fetchContributions();
  }
}

/// Runs against the real routed app. Only Firebase identity and the GitHub
/// transport are replaced; Android exercises the real preference plugin.
/// Callers own preference isolation (in-memory or disposable clean emulator).
Future<void> exerciseOfflineAccount(
  WidgetTester tester, {
  VoidCallback Function()? holdNextClipboardCopy,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final connection = SharedPrefsConnectionStore(prefs);
  final cache = LocalSnapshotStore(prefs);
  final progression = _GatedProgressionStore(prefs);
  const aliceProgression = 'github:fixture-alice';
  const otherProgression = 'github:unrelated-fixture';
  const historicalQuest = 'daily_commit@daily:2020-01-01';
  final previousProgress = ProgressionRecord.empty.withQuestCompleted(
    historicalQuest,
  );
  await progression.save(
    aliceProgression,
    previousProgress.withAchievement('release_engineer', DateTime(2020, 1, 1)),
  );
  await progression.save(otherProgression, previousProgress);
  const alice = ConnectedAccount(
    providerId: 'github',
    username: 'fixture-alice',
    avatarUrl: '',
    profileUrl: 'https://example.invalid/not-the-public-profile',
  );
  // A fixed day within the previous month makes the week/month/year
  // totals distinct on any runner, regardless of the current weekday.
  final clock = DateTime.now();
  final now = DateTime(clock.year, clock.month - 1, 15, 12);
  ContributionSummary calendar(int value) => ContributionSummary(
    dailyCounts: {
      contributionDateKey(now): value,
      contributionDateKey(ContributionWindow.shiftDay(now, -1)): 0,
      contributionDateKey(ContributionWindow.shiftDay(now, -9)): 4,
      contributionDateKey(DateTime(now.year, now.month - 1, 20)): 2,
    },
    fetchedAt: now,
  );
  DeveloperProfile profile(String login) => DeveloperProfile(
    id: login,
    username: login,
    displayName: '',
    avatarUrl: '',
    profileUrl: '',
  );
  await connection.save(
    ProviderConnectionRecord.connected(providerId: 'github', account: alice),
  );
  await cache.write(
    accountId: 'github:fixture-alice',
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(calendar(17)),
    schemaVersion: 1,
  );
  Repository repo(String owner, int count) => Repository(
    id: owner,
    name: 'demo-workload',
    fullName: '$owner/demo-workload',
    owner: owner,
    url: '',
    openIssues: count,
  );
  List<Repository> aliceRepositories(int workload) => [
    repo('fixture-alice', workload),
    for (var i = 2; i <= 30; i++)
      Repository(
        id: 'fixture-alice-archive-$i',
        name: 'Archive project ${i.toString().padLeft(2, '0')}',
        fullName: 'fixture-alice/archive-${i.toString().padLeft(2, '0')}',
        owner: 'fixture-alice',
        url: '',
        language: i.isEven ? 'Dart' : 'Rust',
        isPrivate: i % 3 == 0 && i != 30,
        isFork: i % 5 == 0,
        stars: i,
      ),
  ];
  await cache.write(
    accountId: 'github:fixture-alice',
    namespace: 'repositories',
    payload: {
      'items': ProviderSnapshotCodec.encodeRepositories(aliceRepositories(8)),
    },
    schemaVersion: 1,
  );
  DeveloperActivity activity(
    String owner,
    String title,
    DeveloperActivityType type,
  ) => sampleActivity(
    id: title,
    title: title,
    type: type,
    repository: '$owner/demo-workload',
  );
  const savedReviewTitle =
      'Saved review notes for the offline repository timeline, including the complete reference and exact event time';
  final savedReviewAt = DateTime(2026, 10, 2, 12);
  final savedActivities = [
    activity(
      'FIXTURE-ALICE',
      'Saved navigation fix',
      DeveloperActivityType.pullRequestOpened,
    ),
    sampleActivity(
      id: 'saved-review-details',
      title: savedReviewTitle,
      type: DeveloperActivityType.pullRequestReviewed,
      repository: 'fixture-alice/demo-workload',
      identifier: '#274',
      timestamp: savedReviewAt,
    ),
    sampleActivity(
      id: 'saved-archive-event',
      title: 'Saved archive documentation',
      type: DeveloperActivityType.commitPushed,
      repository: 'FIXTURE-ALICE/ARCHIVE-30',
    ),
    sampleActivity(
      id: 'similar-name-event',
      title: 'Similar repository event',
      repository: 'fixture-alice/demo-workload-mirror',
    ),
  ];
  await cache.write(
    accountId: 'github:fixture-alice',
    namespace: 'activity',
    payload: {'items': ProviderSnapshotCodec.encodeActivities(savedActivities)},
    schemaVersion: 1,
  );
  final github = _FixtureGitHub(
    profile: profile('fixture-alice'),
    contributions: calendar(23),
    repositories: aliceRepositories(12),
    activities: [
      activity(
        'fixture-alice',
        'Synced navigation fix',
        DeveloperActivityType.pullRequestOpened,
      ),
    ],
  )..dataFailure = const NetworkUnavailable();

  Future<void> until(bool Function() ready, String description) async {
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Timed out waiting for $description');
  }

  Future<void> launch() async {
    await tester.pumpWidget(
      App(
        authService: _FixtureAuth(),
        developerProvider: github,
        progressionStore: progression,
      ),
    );
    await until(
      () => find.byType(MainShell).evaluate().isNotEmpty,
      'main shell',
    );
  }

  Future<void> openTab(String path) async {
    // Rail tabs precede the page in the tree; matching the visible label can
    // accidentally select the page title instead of a navigation control.
    final tab = find.byKey(ValueKey('navigation-$path'));
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    expect(tab.hitTestable(), findsOneWidget);
    await tester.tap(tab);
    await tester.pumpAndSettle();
  }

  bool visible(String text) => find.text(text).evaluate().isNotEmpty;
  Finder syncOn(Type screen, {bool busy = false}) => find.descendant(
    of: find.byType(screen),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is IconButton &&
          widget.tooltip ==
              (busy ? 'Refreshing GitHub data' : 'Refresh GitHub data'),
    ),
  );

  String? total() {
    final view = find.byType(ContributionsOverview);
    return view.evaluate().isEmpty
        ? null
        : tester.widget<ContributionsOverview>(view).stats?.first.value;
  }

  Future<void> revealControl(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  final homeViewport = find.descendant(
    of: find.byKey(const ValueKey('dashboard-viewport')),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  Future<void> revealOnHome(Finder target) async {
    if (target.evaluate().isEmpty) {
      final position = tester.state<ScrollableState>(homeViewport).position;
      position.jumpTo(position.minScrollExtent);
      await tester.pump();
      await tester.scrollUntilVisible(
        target,
        270,
        maxScrolls: 60,
        scrollable: homeViewport,
      );
    }
    await revealControl(target);
  }

  Future<void> checkPeriod(String label, int expected) async {
    final chip = find.widgetWithText(ChoiceChip, label);
    await revealControl(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
    expect(total(), '$expected');
  }

  IntegrationState currentIntegration() =>
      tester.element(find.byType(MainShell)).read<IntegrationBloc>().state;

  List<int> requests() => [
    github.fetchProfileCalls,
    github.fetchRepositoriesCalls,
    github.fetchActivityCalls,
    github.fetchContributionsCalls,
  ];

  Finder onProfile(Finder finder) =>
      find.descendant(of: find.byType(GithubConnectionCard), matching: finder);
  final syncIncomplete = onProfile(find.text('Latest GitHub sync incomplete'));
  final syncPending = onProfile(find.text('Checking GitHub for updates…'));
  final syncComplete = onProfile(find.text('GitHub data synced'));
  final lastFullSync = onProfile(find.textContaining('Last complete sync '));

  Future<void> checkIncompleteProfile({required bool hadFullSync}) async {
    expect(syncIncomplete, findsOneWidget);
    await revealControl(syncIncomplete);
    expectReadableText(tester, syncIncomplete);
    expect(onProfile(find.text('Connected')), findsOneWidget);
    expect(onProfile(find.text('@fixture-alice')), findsOneWidget);
    expect(onProfile(find.text('LIVE')), findsNothing);
    expect(onProfile(find.text('Syncing…')), findsNothing);
    expect(syncComplete, findsNothing);
    expect(lastFullSync, hadFullSync ? findsOneWidget : findsNothing);
    expect(
      onProfile(find.text('No complete sync yet')),
      hadFullSync ? findsNothing : findsOneWidget,
    );
  }

  await launch();
  await until(
    () =>
        currentIntegration().isRepositorySaved &&
        currentIntegration().activityFailure != null &&
        !currentIntegration().isBusy,
    'saved workload and settled offline Activity restore',
  );
  expect(find.text('No complete sync yet'), findsOneWidget);
  expect(find.text('Syncing GitHub data…'), findsNothing);
  final failedRestoreRequests = github.fetchProfileCalls;
  await openTab('/profile');
  await checkIncompleteProfile(hadFullSync: false);
  expect(github.fetchProfileCalls, failedRestoreRequests);

  final achievements = find.widgetWithText(ProfileSectionCard, 'Achievements');
  final earnedDialog = find.widgetWithText(AlertDialog, 'Earned achievements');
  IntelligenceState displayedProgress() =>
      tester.element(find.byType(MainShell)).read<IntelligenceBloc>().state;

  Future<void> openEarnedAchievements(String accountId) async {
    await until(
      () =>
          displayedProgress().accountId == accountId &&
          displayedProgress().hasData &&
          !displayedProgress().busy,
      'account-scoped achievements available in Progress',
    );
    final current = displayedProgress();
    final count = current.intelligence.unlockedAchievementCount;
    expect(count, greaterThan(0));
    await revealControl(achievements);
    expect(tester.getSize(achievements).height, greaterThanOrEqualTo(48));
    final summary = tester.widget<ProfileSectionCard>(achievements);
    expect(
      summary.subtitle,
      contains('$count unlocked'),
      reason: 'Profile must agree with the actual saved unlock count.',
    );
    expect(summary.onTap, isNotNull);
    await tester.tap(achievements);
    await tester.pumpAndSettle();
    expect(earnedDialog, findsOneWidget);
    final countLabel =
        '$count earned ${count == 1 ? 'achievement' : 'achievements'}';
    expect(
      find.descendant(of: earnedDialog, matching: find.text(countLabel)),
      findsOneWidget,
    );
    final cards = find.descendant(
      of: earnedDialog,
      matching: find.byType(ProgressAchievementCard),
    );
    expect(cards, findsNWidgets(count));
    for (final card in tester.widgetList<ProgressAchievementCard>(cards)) {
      final meter = find.descendant(
        of: earnedDialog,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is LinearProgressIndicator &&
              widget.semanticsLabel ==
                  '${card.status.definition.title} progress ${card.status.cappedProgress} of ${card.status.target}',
        ),
      );
      expect(meter, findsOneWidget);
    }
    expect(
      tester
          .widgetList<ProgressAchievementCard>(cards)
          .every((card) => card.status.unlocked),
      isTrue,
    );
  }

  Future<void> closeEarnedAchievements() async {
    final close = find.descendant(
      of: earnedDialog,
      matching: find.widgetWithText(TextButton, 'Close'),
    );
    await revealControl(close);
    expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(earnedDialog, findsNothing);
  }

  Future<void> checkAchievementText(Finder card, List<Pattern> labels) async {
    final initialTheme = ThemePreference.notifier.value;
    try {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        ThemePreference.notifier.value = mode;
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(card)).brightness,
          mode == ThemeMode.light ? Brightness.light : Brightness.dark,
        );
        for (final label in labels) {
          final text = find.descendant(
            of: card,
            matching: find.textContaining(label),
          );
          await revealControl(text);
          expectReadableText(tester, text);
        }
        expect(tester.takeException(), isNull);
      }
    } finally {
      ThemePreference.notifier.value = initialTheme;
      await tester.pumpAndSettle();
    }
  }

  final beforeBadges = requests();
  await openEarnedAchievements(aliceProgression);
  final priorBadge = find.descendant(
    of: earnedDialog,
    matching: find.text('Release Engineer'),
  );
  await revealControl(priorBadge);
  expect(
    find.descendant(of: earnedDialog, matching: find.text('Saved progress')),
    findsOneWidget,
  );
  expect(requests(), beforeBadges);
  final earnedBadge = find.descendant(
    of: earnedDialog,
    matching: find.widgetWithText(ProgressAchievementCard, 'Release Engineer'),
  );
  await checkAchievementText(earnedBadge, [
    RegExp(r'^\+\d+ XP$'),
    RegExp(r'^UNLOCKED$'),
    RegExp(r'^unlocked '),
  ]);
  final firstCloseAction = find.descendant(
    of: earnedDialog,
    matching: find.widgetWithText(TextButton, 'Close'),
  );
  final queuedClose = tester.widget<TextButton>(firstCloseAction).onPressed!;
  await closeEarnedAchievements();
  await openEarnedAchievements(aliceProgression);
  queuedClose();
  await tester.pumpAndSettle();
  expect(earnedDialog, findsOneWidget);
  await closeEarnedAchievements();
  await openTab('/progress');
  final lockedBadge = find
      .byWidgetPredicate(
        (widget) =>
            widget is ProgressAchievementCard && !widget.status.unlocked,
      )
      .first;
  await checkAchievementText(lockedBadge, [
    RegExp(r'^\+\d+ XP$'),
    RegExp(r'^LOCKED$'),
  ]);
  await openTab('/profile');
  expect(requests(), beforeBadges);

  final shareProfile = find.widgetWithText(
    OutlinedButton,
    'Share GitHub profile',
  );
  final copyProfile = find.widgetWithText(FilledButton, 'Copy public link');

  Future<void> showPublicProfile(String login) async {
    final link = 'https://github.com/$login';
    expect(
      shareProfile,
      findsOneWidget,
      reason:
          'Profile should let a stored account share its public link offline.',
    );
    await revealControl(shareProfile);
    expect(tester.getSize(shareProfile).height, greaterThanOrEqualTo(48));
    await tester.tap(shareProfile);
    await tester.pumpAndSettle();
    expect(find.text('Share public GitHub profile'), findsOneWidget);
    final preview = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(SelectableText),
    );
    expect(tester.widget<SelectableText>(preview).data, link);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('example.invalid'),
      ),
      findsNothing,
    );
    await revealControl(copyProfile);
    expect(tester.getSize(copyProfile).height, greaterThanOrEqualTo(48));
  }

  Future<void> closePublicProfile() async {
    final close = find.widgetWithText(TextButton, 'Close');
    await revealControl(close);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('Share public GitHub profile'), findsNothing);
  }

  final beforeSharing = requests();
  const preserved = 'Existing unrelated clipboard value';
  await Clipboard.setData(const ClipboardData(text: preserved));
  await showPublicProfile('fixture-alice');
  await expectClipboardText(tester, preserved);
  final closePublicLink = find.widgetWithText(TextButton, 'Close');
  expect(
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<TextButton>(),
    same(tester.widget<TextButton>(closePublicLink)),
    reason: 'The non-copying action has initial keyboard focus.',
  );
  final oldClose = tester.widget<TextButton>(closePublicLink).onPressed!;
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(find.text('Share public GitHub profile'), findsNothing);
  await expectClipboardText(tester, preserved);
  await showPublicProfile('fixture-alice');
  oldClose();
  await tester.pumpAndSettle();
  expect(find.text('Share public GitHub profile'), findsOneWidget);
  await expectClipboardText(tester, preserved);
  final releaseProfileCopy = holdNextClipboardCopy?.call();
  try {
    await tester.tap(copyProfile);
    if (releaseProfileCopy != null) {
      await tester.pumpAndSettle();
      expect(find.text('Copying public link…'), findsOneWidget);
      expect(tester.widget<FilledButton>(copyProfile).onPressed, isNull);
      expect(find.text('Public GitHub link copied.'), findsNothing);
    }
  } finally {
    releaseProfileCopy?.call();
  }
  await tester.pumpAndSettle();
  expect(find.text('Public GitHub link copied.'), findsOneWidget);
  await expectClipboardText(tester, 'https://github.com/fixture-alice');
  await closePublicProfile();
  expect(requests(), beforeSharing);
  await openTab('/');
  final dashboardSnapshot = find.byType(DashboardActivitySummary);
  await revealOnHome(find.text('YOUR ACTIVITY SNAPSHOT'));
  final recentHomeEvents = find.byKey(
    const ValueKey('home-recent-activity-preview'),
  );
  expect(
    recentHomeEvents,
    findsOneWidget,
    reason:
        'Home should show the actual loaded events, not only aggregate counts.',
  );
  Finder withinHomeActivity(Finder finder) =>
      find.descendant(of: dashboardSnapshot, matching: finder);
  for (final title in [
    'Saved navigation fix',
    savedReviewTitle,
    'Saved archive documentation',
  ]) {
    expect(
      find.descendant(of: recentHomeEvents, matching: find.text(title)),
      findsOneWidget,
    );
  }
  final reviewPreview = find.descendant(
    of: recentHomeEvents,
    matching: find.text(savedReviewTitle),
  );
  await revealOnHome(reviewPreview);
  final previewSemantics = tester.ensureSemantics();
  try {
    await tester.pump();
    final reviewSummary = find.bySemanticsLabel(
      '$savedReviewTitle, PR Reviewed, fixture-alice/demo-workload',
    );
    expect(reviewSummary, findsOneWidget);
    expect(
      tester.getSemantics(reviewSummary).flagsCollection.isLiveRegion,
      isFalse,
    );
  } finally {
    previewSemantics.dispose();
  }
  expect(
    withinHomeActivity(find.text('Similar repository event')),
    findsNothing,
  );
  expect(
    withinHomeActivity(find.text('Saved activity on this device')),
    findsOneWidget,
  );
  final metricsSemantics = tester.ensureSemantics();
  try {
    for (final (label, value) in [
      ('Pull requests', '1'),
      ('Issues closed', '0'),
      ('Events in snapshot', '4'),
    ]) {
      final caption = withinHomeActivity(find.text(label));
      await revealOnHome(caption);
      final number = homeActivityMetricValue(tester, caption, value);
      await revealOnHome(number);
      expectReadableText(tester, number);
      final combined = find.bySemanticsLabel('$label: $value');
      expect(combined, findsOneWidget);
      expect(
        tester.getSemantics(combined).flagsCollection.isLiveRegion,
        isFalse,
      );
    }
  } finally {
    metricsSemantics.dispose();
  }
  expect(withinHomeActivity(find.text('Synced activity')), findsNothing);
  expect(
    withinHomeActivity(find.text('Counts use 4 loaded public events.')),
    findsOneWidget,
  );
  expect(
    withinHomeActivity(find.text('Showing 3 of 4 loaded public events.')),
    findsOneWidget,
  );
  List<int> homeActivityRequests() => [
    github.fetchActivityCalls,
    github.fetchProfileCalls,
    github.fetchRepositoriesCalls,
    github.fetchContributionsCalls,
  ];
  final beforeHomeFeed = homeActivityRequests();
  final openHomeFeed = withinHomeActivity(
    find.widgetWithText(TextButton, 'View loaded activity'),
  );
  await revealOnHome(openHomeFeed);
  expect(tester.getSize(openHomeFeed).height, greaterThanOrEqualTo(48));
  await tester.tap(openHomeFeed);
  await tester.pumpAndSettle();
  expect(find.byType(ActivityPage), findsOneWidget);
  expect(
    GoRouterState.of(tester.element(find.byType(ActivityPage))).uri.toString(),
    '/activity',
  );
  expect(find.text('Saved feed'), findsOneWidget);
  expect(find.text('Clear repository filter'), findsNothing);
  expect(loadedActivityTitles(), contains('Similar repository event'));
  expect(homeActivityRequests(), beforeHomeFeed);
  await openTab('/');
  expect(homeActivityRequests(), beforeHomeFeed);
  await revealOnHome(find.text('8 open issues and pull requests'));
  expect(find.text('Saved repository data'), findsOneWidget);
  expect(currentIntegration().repositories, hasLength(30));
  final beforeRepositories = github.fetchRepositoriesCalls;
  final explore = find.widgetWithText(
    TextButton,
    'Explore 30 loaded repositories',
  );
  await revealOnHome(find.text('REPOSITORIES'));
  final homeSavedRepositoryWarning = find.byTooltip(
    'Repository refresh failed. Showing saved repositories.',
  );
  expect(currentIntegration().repositoryFailure, isNotNull);
  expect(homeSavedRepositoryWarning, findsOneWidget);
  expect(
    find.descendant(
      of: homeSavedRepositoryWarning,
      matching: find.text('SAVED'),
    ),
    findsOneWidget,
  );
  expect(currentIntegration().isRepositorySaved, isTrue);
  await revealOnHome(explore);
  expect(
    find.descendant(
      of: find.byType(RepositoryList),
      matching: find.text('View activity'),
    ),
    findsNothing,
  );
  expect(tester.getSize(explore).height, greaterThanOrEqualTo(48));
  await tester.tap(explore);
  await tester.pumpAndSettle();
  final repositorySearch = find.byType(TextField);
  await revealOnHome(repositorySearch);
  final lastRepository = find.widgetWithText(
    RepositoryCard,
    'Archive project 30',
    skipOffstage: false,
  );
  expect(lastRepository, findsNothing);
  expect(homeViewport, findsOneWidget);
  await tester.scrollUntilVisible(
    lastRepository,
    270,
    maxScrolls: 60,
    scrollable: homeViewport,
  );
  await tester.pumpAndSettle();
  expect(lastRepository.hitTestable(), findsOneWidget);
  expect(
    find.widgetWithText(
      RepositoryCard,
      'Archive project 02',
      skipOffstage: false,
    ),
    findsNothing,
  );
  await revealOnHome(find.text('Repository workload'));

  final mostStars = find.widgetWithText(ChoiceChip, 'Most stars');
  await revealOnHome(mostStars);
  await tester.tap(mostStars);
  await tester.pumpAndSettle();
  expect(tester.widget<ChoiceChip>(mostStars).selected, isTrue);
  await revealOnHome(lastRepository);
  expect(
    tester
        .widget<RepositoryCard>(find.byType(RepositoryCard).first)
        .repository
        .name,
    'Archive project 30',
  );

  final filterRepositories = find.widgetWithText(
    OutlinedButton,
    'Filter repositories',
  );
  Future<void> applyRepositoryFilters(String visibility) async {
    expect(
      filterRepositories,
      findsOneWidget,
      reason: 'The offline explorer should filter loaded visibility and forks.',
    );
    await revealOnHome(filterRepositories);
    expect(tester.getSize(filterRepositories).height, greaterThanOrEqualTo(48));
    await tester.tap(filterRepositories);
    await tester.pumpAndSettle();
    expect(find.text('Filter loaded repositories'), findsOneWidget);
    for (final name in [visibility, 'Forks only']) {
      final choice = find.widgetWithText(ChoiceChip, name);
      await revealControl(choice);
      expect(tester.getSize(choice).height, greaterThanOrEqualTo(48));
      await tester.tap(choice);
      await tester.pumpAndSettle();
    }
    final apply = find.widgetWithText(FilledButton, 'Apply filters');
    await revealControl(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
  }

  final beforeRepositoryFilters = requests();
  await revealOnHome(repositorySearch);
  await applyRepositoryFilters('Private only');
  final count = find.text('1 of 30 loaded repositories');
  await revealOnHome(count);
  final onlyPrivateFork = find.widgetWithText(
    RepositoryCard,
    'Archive project 15',
  );
  await revealOnHome(onlyPrivateFork);
  final filteredRepository = tester
      .widget<RepositoryCard>(onlyPrivateFork)
      .repository;
  expect(filteredRepository.isPrivate, isTrue);
  expect(filteredRepository.isFork, isTrue);

  await revealOnHome(repositorySearch);
  await tester.enterText(repositorySearch, ' DART ARCHIVE 30 ');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
  final emptyFilters = find.text(
    'No matches in the loaded list. Change the search or clear filters.',
  );
  await revealOnHome(emptyFilters);
  final clearFilters = find.widgetWithText(
    TextButton,
    'Clear repository filters',
  );
  await revealOnHome(clearFilters);
  await tester.tap(clearFilters);
  await tester.pumpAndSettle();
  await revealOnHome(count);
  expect(
    tester.widget<TextField>(repositorySearch).controller!.text,
    ' DART ARCHIVE 30 ',
  );
  expect(tester.widget<ChoiceChip>(mostStars).selected, isTrue);
  await applyRepositoryFilters('Public only');
  expect(requests(), beforeRepositoryFilters);

  await revealOnHome(repositorySearch);
  expect(
    tester.widget<TextField>(repositorySearch).controller!.text,
    ' DART ARCHIVE 30 ',
  );
  await revealOnHome(count);
  await revealControl(lastRepository);
  expect(
    tester.widget<RepositoryCard>(lastRepository).repository.openIssues,
    isNull,
  );
  final openArchiveActivity = find.descendant(
    of: lastRepository,
    matching: find.widgetWithText(TextButton, 'View activity'),
  );
  expect(
    openArchiveActivity,
    findsOneWidget,
    reason: 'A repository with unavailable workload totals still has local activity.',
  );
  await revealControl(openArchiveActivity);
  expect(tester.getSize(openArchiveActivity).height, greaterThanOrEqualTo(48));
  final beforeArchiveProfile = github.fetchProfileCalls;
  final beforeArchiveActivity = github.fetchActivityCalls;
  final beforeArchiveCalendar = github.fetchContributionsCalls;
  final archiveTap = tester.getCenter(openArchiveActivity);
  await tester.tapAt(archiveTap);
  await tester.tapAt(archiveTap);
  await until(
    () => visible('Showing loaded activity for fixture-alice/archive-30.'),
    'scoped saved Activity from the explorer result',
  );
  expect(
    GoRouterState.of(tester.element(find.byType(ActivityPage))).uri.toString(),
    '/activity',
  );
  expect(loadedActivityTitles(), ['Saved archive documentation']);
  expect(find.text('1 of 1 loaded activity'), findsOneWidget);
  expect(find.byType(ActivityMilestonesCard), findsNothing);
  await revealActivityText(tester, 'Saved archive documentation');
  expect(
    find.text('Saved archive documentation').hitTestable(),
    findsOneWidget,
  );
  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(lastRepository, findsOneWidget);
  // On the compact profile, preserved scroll can leave the sliver holding
  // the search controls unmounted. Reveal it before reading the saved query.
  await revealOnHome(repositorySearch);
  expect(find.text('1 of 30 loaded repositories'), findsOneWidget);
  expect(
    tester.widget<TextField>(repositorySearch).controller!.text,
    ' DART ARCHIVE 30 ',
  );
  expect(tester.widget<ChoiceChip>(mostStars).selected, isTrue);
  await revealOnHome(find.text('Filters: Public only, Forks only'));
  expect(github.fetchProfileCalls, beforeArchiveProfile);
  expect(github.fetchActivityCalls, beforeArchiveActivity);
  expect(github.fetchContributionsCalls, beforeArchiveCalendar);

  final backToRecent = find.widgetWithText(
    TextButton,
    'Back to recent repositories',
  );
  final recentLabel = find.text('Back to recent repositories');
  final exploreLabel = find.text('Explore 30 loaded repositories');
  Future<void> focusHomeToggle(Finder label) async {
    await revealOnHome(label);
    final focus = Focus.of(tester.element(label));
    focus.requestFocus();
    await tester.pumpAndSettle();
    expect(focus.hasPrimaryFocus, isTrue);
  }

  await focusHomeToggle(recentLabel);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(lastRepository, findsNothing);
  expect(repositorySearch, findsNothing);
  expect(exploreLabel.hitTestable(), findsOneWidget);
  expect(Focus.of(tester.element(exploreLabel)).hasPrimaryFocus, isTrue);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(recentLabel.hitTestable(), findsOneWidget);
  expect(Focus.of(tester.element(recentLabel)).hasPrimaryFocus, isTrue);
  await revealOnHome(find.text('30 of 30 loaded repositories'));
  expect(find.text('Filters: Public only, Forks only'), findsNothing);
  expect(tester.widget<TextField>(repositorySearch).controller!.text, isEmpty);
  expect(tester.widget<ChoiceChip>(mostStars).selected, isTrue);
  await revealOnHome(backToRecent);
  await tester.tap(backToRecent);
  await tester.pumpAndSettle();
  await prefs.reload();
  expect(prefs.getString('repository_explorer_sort_v1'), 'stars');
  expect(
    prefs
        .getKeys()
        .map(prefs.get)
        .whereType<String>()
        .any((stored) => stored.contains('DART ARCHIVE 30')),
    isFalse,
  );
  expect(github.fetchRepositoriesCalls, beforeRepositories);
  final beforeShortcut = github.fetchActivityCalls;
  final shortcut = find.byTooltip(
    'View activity for fixture-alice/demo-workload',
  );
  await revealOnHome(shortcut);
  expect(tester.getSize(shortcut).height, greaterThanOrEqualTo(48));
  await tester.tap(shortcut);
  await until(
    () => visible('Showing loaded activity for fixture-alice/demo-workload.'),
    'repository scope from the dashboard',
  );
  final activityRoute = GoRouterState.of(
    tester.element(find.byType(ActivityPage)),
  ).uri;
  expect(activityRoute.toString(), '/activity');
  await revealActivityText(tester, 'Saved feed');
  expectReadableActivityText(tester, 'Saved feed');
  expect(find.text('2 of 2 loaded activities'), findsOneWidget);
  expect(loadedActivityTitles(), ['Saved navigation fix', savedReviewTitle]);
  await revealActivityText(tester, 'Saved navigation fix');
  expect(find.text('Saved navigation fix').hitTestable(), findsOneWidget);
  expect(find.byType(ActivityMilestonesCard), findsNothing);

  await returnToActivityControls(tester);
  final reviews = find.widgetWithText(ChoiceChip, 'Reviews');
  await revealControl(reviews);
  await tester.tap(reviews);
  await tester.pumpAndSettle();
  expect(find.text('1 of 2 loaded activities'), findsOneWidget);
  expect(loadedActivityTitles(), [savedReviewTitle]);

  final detailSearch = find.byType(TextField);
  await revealControl(detailSearch);
  await tester.enterText(detailSearch, '#274');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
  await revealActivityText(tester, savedReviewTitle);
  final activityCard = find.widgetWithText(ActivityItem, savedReviewTitle);
  final detailsAction = find.descendant(
    of: activityCard,
    matching: find.byTooltip('View activity details'),
  );
  expect(
    detailsAction,
    findsOneWidget,
    reason: 'Saved events need an offline way to read the full title and time.',
  );
  await revealControl(detailsAction);
  expect(tester.getSize(detailsAction).height, greaterThanOrEqualTo(48));
  final point = tester.getCenter(detailsAction);
  await tester.tapAt(point);
  await tester.tapAt(point);
  await tester.pumpAndSettle();
  final detailSheet = find.byKey(const ValueKey('activity-details-sheet'));
  expect(detailSheet, findsOneWidget);
  Finder inDetails(Finder finder) =>
      find.descendant(of: detailSheet, matching: finder);
  final fullDetailTitle = inDetails(find.text(savedReviewTitle));
  expect(fullDetailTitle, findsOneWidget);
  expect(tester.widget<Text>(fullDetailTitle).maxLines, isNull);
  expect(inDetails(find.text('Saved activity')), findsOneWidget);
  expect(inDetails(find.text('fixture-alice/demo-workload')), findsOneWidget);
  expect(inDetails(find.text('#274')), findsOneWidget);
  final sheetContext = tester.element(detailSheet);
  final localizations = MaterialLocalizations.of(sheetContext);
  final time = localizations.formatTimeOfDay(
    TimeOfDay.fromDateTime(savedReviewAt),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(sheetContext),
  );
  final localizedDate = localizations.formatFullDate(savedReviewAt);
  expect(inDetails(find.text('$localizedDate • $time')), findsOneWidget);
  final closeDetails = inDetails(find.byTooltip('Close activity details'));
  expect(tester.getSize(closeDetails).height, greaterThanOrEqualTo(48));
  await tester.tap(closeDetails);
  await tester.pumpAndSettle();
  expect(detailSheet, findsNothing);
  expect(detailsAction.hitTestable(), findsOneWidget);
  expect(loadedActivityTitles(), [savedReviewTitle]);
  expect(
    find.text('Showing loaded activity for fixture-alice/demo-workload.'),
    findsOneWidget,
  );
  await returnToActivityControls(tester);
  expect(tester.widget<ChoiceChip>(reviews).selected, isTrue);
  expect(tester.widget<TextField>(detailSearch).controller!.text, '#274');
  expect(github.fetchActivityCalls, beforeShortcut);
  final clearDetailSearch = find.byTooltip('Clear activity search');
  await revealControl(clearDetailSearch);
  await tester.tap(clearDetailSearch);
  await tester.pumpAndSettle();
  expect(tester.widget<TextField>(detailSearch).controller!.text, isEmpty);
  expect(clearDetailSearch, findsNothing);
  expect(tester.widget<ChoiceChip>(reviews).selected, isTrue);

  final clearRepo = find.text('Clear repository filter');
  await revealControl(clearRepo);
  await tester.tap(clearRepo);
  await tester.pumpAndSettle();
  expect(find.text('4 of 4 loaded activities'), findsOneWidget);
  expect(clearRepo, findsNothing);
  expect(find.byType(ActivityMilestonesCard), findsOneWidget);
  final all = find.widgetWithText(ChoiceChip, 'All');
  await revealControl(all);
  expect(tester.widget<ChoiceChip>(all).selected, isTrue);
  expect(loadedActivityTitles(), contains('Similar repository event'));
  expect(github.fetchActivityCalls, beforeShortcut);

  await openTab('/contributions');
  await until(
    () => visible('SAVED') && visible('Retry calendar refresh'),
    'saved calendar while offline',
  );
  expect(total(), '23');
  expect(find.text('LIVE'), findsNothing);
  expect(find.text('SAMPLE DATA'), findsNothing);

  final monthChip = find.widgetWithText(ChoiceChip, 'This Month');
  final requestsBeforeSwitch = github.fetchContributionsCalls;
  await checkPeriod('This Month', 21);
  await openTab('/');
  await openTab('/contributions');
  expect(
    tester.widget<ChoiceChip>(monthChip).selected,
    isTrue,
    reason: 'The preferred calendar period should survive a tab revisit.',
  );
  expect(total(), '21');
  expect(github.fetchContributionsCalls, requestsBeforeSwitch);
  await prefs.reload();
  expect(prefs.getString('contribution_display_period_v1'), 'thisMonth');

  // Recreate the whole application while the provider still fails.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await launch();
  await until(
    () =>
        currentIntegration().isRepositorySaved && !currentIntegration().isBusy,
    'saved repositories after the offline relaunch',
  );
  final requestsAfterRelaunch = github.fetchRepositoriesCalls;
  await revealOnHome(explore);
  expect(
    lastRepository,
    findsNothing,
    reason: 'Compact Home still shows recent repositories',
  );
  await tester.tap(explore);
  await tester.pumpAndSettle();
  await revealOnHome(mostStars);
  await until(
    () => tester.widget<ChoiceChip>(mostStars).selected,
    'the saved Most stars preference on the reopened explorer',
  );
  expect(tester.widget<TextField>(repositorySearch).controller!.text, isEmpty);
  expect(find.text('30 of 30 loaded repositories'), findsOneWidget);
  await revealOnHome(lastRepository);
  expect(
    tester
        .widget<RepositoryCard>(find.byType(RepositoryCard).first)
        .repository
        .name,
    'Archive project 30',
  );
  await revealOnHome(backToRecent);
  await tester.tap(backToRecent);
  await tester.pumpAndSettle();
  expect(github.fetchRepositoriesCalls, requestsAfterRelaunch);
  expect(lastRepository, findsNothing);

  final requestsAfterRestore = github.fetchContributionsCalls;
  await openTab('/contributions');
  await until(
    () => visible('SAVED') && visible('Retry calendar refresh'),
    'same snapshot after offline relaunch',
  );
  expect(
    tester.widget<ChoiceChip>(monthChip).selected,
    isTrue,
    reason: 'The Month preference should survive offline app recreation.',
  );
  expect(total(), '21');
  expect(github.fetchContributionsCalls, requestsAfterRestore);

  await openTab('/activity');
  await until(
    () => visible('Saved feed'),
    'saved activity after offline relaunch',
  );
  expect(find.text('Synced feed'), findsNothing);
  final activityRequests = github.fetchActivityCalls;
  final search = find.byType(TextField);
  await revealControl(search);
  await tester.enterText(search, '  NAVIGATION    fixture-alice  ');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
  expect(find.text('1 of 4 loaded activities'), findsOneWidget);
  expect(loadedActivityTitles(), ['Saved navigation fix']);
  expect(github.fetchActivityCalls, activityRequests);

  await openTab('/contributions');
  final requestsBeforeFilter = github.fetchContributionsCalls;
  await checkPeriod('This Week', 17);
  await checkPeriod('This Month', 21);
  final calendarWidget = find.byType(ContributionsCalendar);
  List<List<ContributionDayData>> shownWeeks() =>
      tester.widget<ContributionsCalendar>(calendarWidget).weeks!;
  // Exercise the actual peak key in the installed offline route. The
  // selected period, saved labels and cached counts stay unchanged.
  final peakKey = find.byKey(const ValueKey('heatmap-key-level-4'));
  final peakLabel = find.descendant(of: peakKey, matching: find.text('10+'));
  await revealControl(peakLabel);
  expectReadableText(tester, peakLabel);
  expect(
    find.descendant(of: peakKey, matching: find.byIcon(Icons.diamond_rounded)),
    findsOneWidget,
  );
  final cachedMonth = shownWeeks();
  await checkPeriod('This Week', 17);
  await checkPeriod('This Month', 21);
  expect(shownWeeks(), same(cachedMonth));
  final countsButton = find.byKey(const ValueKey('view-daily-counts'));
  expect(countsButton, findsOneWidget);
  await revealControl(countsButton);
  expect(tester.getSize(countsButton).height, greaterThanOrEqualTo(48));
  await tester.tap(countsButton);
  await tester.pumpAndSettle();
  final sheet = find.byKey(const ValueKey('daily-contribution-counts-sheet'));
  expect(sheet, findsOneWidget);
  expect(find.text('Saved calendar'), findsOneWidget);
  final days = find.descendant(of: sheet, matching: find.byType(Scrollable));
  Future<void> checkDay(int offset, String label) async {
    final date = ContributionWindow.shiftDay(now, offset);
    final row = find.byKey(
      ValueKey('daily-contributions-${contributionDateKey(date)}'),
    );
    await tester.scrollUntilVisible(row, 180, scrollable: days);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: row, matching: find.text(label)).hitTestable(),
      findsOneWidget,
    );
  }

  await checkDay(-2, 'No data for this day');
  await checkDay(-1, '0 contributions');
  await checkDay(0, '17 contributions');
  final closeCounts = find.byTooltip('Close daily counts');
  expect(tester.getSize(closeCounts).height, greaterThanOrEqualTo(48));
  await tester.tap(closeCounts);
  await tester.pumpAndSettle();
  expect(sheet, findsNothing);
  expect(
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'This Month'))
        .selected,
    isTrue,
  );
  await checkPeriod('Last 12 Months', 23);
  final recentPage = shownWeeks();
  final recentFirst = recentPage.first.first.date;
  final earlier = find.text('Earlier weeks');
  await revealControl(earlier);
  await tester.tap(earlier);
  await tester.pumpAndSettle();
  final olderPage = shownWeeks();
  expect(olderPage.last.last.date.isBefore(recentFirst), isTrue);

  await revealControl(countsButton);
  await tester.tap(countsButton);
  await tester.pumpAndSettle();
  final oldest = olderPage.first.first.date;
  final oldestRow = find.byKey(
    ValueKey('daily-contributions-${contributionDateKey(oldest)}'),
  );
  await tester.scrollUntilVisible(oldestRow, 180, scrollable: days);
  await tester.pumpAndSettle();
  final oldestLabel = MaterialLocalizations.of(tester.element(sheet))
      .formatFullDate(oldest);
  expect(
    find
        .descendant(of: oldestRow, matching: find.text(oldestLabel))
        .hitTestable(),
    findsOneWidget,
  );
  await tester.tap(closeCounts);
  await tester.pumpAndSettle();
  expect(sheet, findsNothing);
  expect(shownWeeks().first.first.date, oldest);
  final later = find.text('Later weeks');
  await revealControl(later);
  await tester.tap(later);
  await tester.pumpAndSettle();
  expect(shownWeeks(), same(recentPage));
  await revealControl(earlier);
  await tester.tap(earlier);
  await tester.pumpAndSettle();
  expect(shownWeeks(), same(olderPage));
  expect(github.fetchContributionsCalls, requestsBeforeFilter);

  // Hold a retry at the transport boundary. The grid and its selected history
  // stay usable, but the old failure/no-longer-actionable button must not.
  final retry = find.text('Retry calendar refresh');
  final holdCalendarRetry = Completer<void>();
  addTearDown(() {
    if (!holdCalendarRetry.isCompleted) holdCalendarRetry.complete();
  });
  github.onFetch = () => holdCalendarRetry.future;
  final requestsBeforeRetry = github.fetchContributionsCalls;
  await revealControl(retry);
  await tester.tap(retry);
  await until(() => currentIntegration().isBusy, 'saved calendar retry begins');
  final pending = find.text(
    'Checking GitHub for updates. Showing saved calendar.',
  );
  expect(pending, findsOneWidget);
  expect(
    find.ancestor(
      of: pending,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    ),
    findsWidgets,
  );
  expect(find.textContaining('No network connection'), findsNothing);
  expect(retry, findsNothing);
  expect(find.text('Refresh calendar'), findsNothing);
  expect(
    find.descendant(
      of: find.byType(ContributionsHeader),
      matching: find.text('SAVED'),
    ),
    findsOneWidget,
  );
  await revealControl(pending);
  expectReadableText(tester, pending);
  expect(total(), '23');
  expect(shownWeeks(), same(olderPage));
  await revealControl(later);
  await tester.tap(later);
  await tester.pumpAndSettle();
  expect(shownWeeks(), same(recentPage));
  await revealControl(earlier);
  await tester.tap(earlier);
  await tester.pumpAndSettle();
  expect(shownWeeks(), same(olderPage));
  expect(github.fetchContributionsCalls, requestsBeforeRetry + 1);

  holdCalendarRetry.complete();
  await until(
    () =>
        visible('Retry calendar refresh') &&
        !currentIntegration().isBusy &&
        github.fetchActivityCalls > activityRequests,
    'saved calendar after retry fails',
  );
  github.onFetch = null;
  expect(pending, findsNothing);
  expect(find.textContaining('No network connection'), findsOneWidget);
  expect(shownWeeks(), same(olderPage));

  github
    ..dataFailure = null
    // One failed panel must not label a newly fetched heatmap as saved.
    ..failActivity = true;
  await revealControl(retry);
  await tester.tap(retry);
  await until(
    () => visible('LIVE') && total() == '29',
    'fresh calendar after reconnect',
  );
  expect(find.text('SAVED'), findsNothing);
  expect(shownWeeks(), isNot(same(olderPage)));

  // For a live calendar, the start of a background provider sync (no visible
  // contribution state changed) must not rebuild the Contributions subtree.
  final currentCalendar = tester.widget<ContributionsCalendar>(calendarWidget);
  final pendingCalendarRefresh = Completer<void>();
  addTearDown(() {
    if (!pendingCalendarRefresh.isCompleted) pendingCalendarRefresh.complete();
  });
  github.onFetch = () => pendingCalendarRefresh.future;
  tester
      .element(find.byType(MainShell))
      .read<IntegrationBloc>()
      .add(const IntegrationDataRefreshRequested());
  await until(
    () => currentIntegration().isRefreshing,
    'unrelated provider refresh begins',
  );
  expect(
    tester.widget<ContributionsCalendar>(calendarWidget),
    same(currentCalendar),
  );
  pendingCalendarRefresh.complete();
  github.onFetch = null;
  await until(() => !currentIntegration().isBusy, 'unrelated refresh ends');
  expect(shownWeeks(), same(currentCalendar.weeks));

  await openTab('/');
  await revealOnHome(find.text('12 open issues and pull requests'));
  expect(find.text('Saved repository data'), findsNothing);
  expect(syncOn(DashboardPage), findsOneWidget);

  final homeRetry = withinHomeActivity(
    find.widgetWithText(OutlinedButton, 'Retry activity refresh'),
  );
  final homeRetryError = withinHomeActivity(
    find.text('No network connection. Check your internet and try again.'),
  );
  final homeRetryPending = withinHomeActivity(
    find.text('Checking GitHub for activity updates…'),
  );
  await revealOnHome(homeRetry);
  await Scrollable.ensureVisible(tester.element(homeRetry), alignment: .45);
  await tester.pumpAndSettle();
  expect(homeRetry.hitTestable(), findsOneWidget);
  expect(tester.getSize(homeRetry).height, greaterThanOrEqualTo(48));
  expect(homeRetryError, findsOneWidget);
  final beforeHomeRetry = homeActivityRequests();
  final homeRetryGate = Completer<void>();
  addTearDown(() {
    if (!homeRetryGate.isCompleted) homeRetryGate.complete();
  });
  github.onFetch = () => homeRetryGate.future;
  await tester.tap(homeRetry);
  await tester.tap(homeRetry);
  await until(
    () => currentIntegration().isBusy,
    'inline Home activity retry starts',
  );
  expect(find.byType(DashboardPage), findsOneWidget);
  expect(homeRetryPending, findsOneWidget);
  expect(homeRetry, findsNothing);
  expect(homeRetryError, findsNothing);
  expect(recentHomeEvents, findsOneWidget);
  expect(
    withinHomeActivity(find.text('Saved activity on this device')),
    findsOneWidget,
  );
  github.onFetch = null;
  homeRetryGate.complete();
  await until(
    () => !currentIntegration().isBusy && homeRetryError.evaluate().isNotEmpty,
    'inline Home activity retry settles after a failed activity response',
  );
  expect(homeRetry, findsOneWidget);
  expect(homeRetryPending, findsNothing);
  expect(recentHomeEvents, findsOneWidget);
  expect(homeActivityRequests(), [for (final n in beforeHomeRetry) n + 1]);

  // Some provider sections refreshed, but Profile must not claim a full sync.
  expect(currentIntegration().isStale, isTrue);
  expect(currentIntegration().isRepositorySaved, isFalse);
  await openTab('/profile');
  await checkIncompleteProfile(hadFullSync: false);

  // Retry Activity even while the contribution endpoint now fails instead.
  github
    ..failActivity = false
    ..failContributions = true;
  await openTab('/activity');
  final activityRetry = find.text('Retry');
  await revealControl(activityRetry);
  await tester.tap(activityRetry);
  await until(
    () => visible('Synced feed'),
    'fresh Activity despite calendar failure',
  );
  expect(find.text('Saved feed'), findsNothing);
  expect(loadedActivityTitles(), contains('Synced navigation fix'));

  // The explicit manual action is available while fresh, including when
  // reached through the repository scope. Two taps before the first frame
  // must not multiply any provider request.
  await openTab('/');
  await revealOnHome(find.text('REPOSITORIES'));
  expect(homeSavedRepositoryWarning, findsNothing);
  await revealOnHome(shortcut);
  await tester.tap(shortcut);
  await until(
    () =>
        visible('Showing loaded activity for fixture-alice/demo-workload.') &&
        visible('Synced feed'),
    'fresh scoped Activity',
  );
  final previousRequests = requests();
  final gated = Completer<void>();
  addTearDown(() {
    if (!gated.isCompleted) gated.complete();
  });
  github
    ..failContributions = false
    ..dataFailure = const NetworkUnavailable()
    ..onFetch = () => gated.future;
  final refresh = syncOn(ActivityPage);
  expect(tester.getSize(refresh).height, greaterThanOrEqualTo(48));
  final tapTarget = tester.getCenter(refresh);
  await tester.tapAt(tapTarget);
  await tester.tapAt(tapTarget);
  final inProgress = syncOn(ActivityPage, busy: true);
  await until(
    () =>
        inProgress.evaluate().isNotEmpty && requests()[2] > previousRequests[2],
    'manual refresh in flight',
  );
  expect(tester.widget<IconButton>(inProgress).onPressed, isNull);
  await simulateForegroundReturn(tester);
  expect(requests(), [for (final count in previousRequests) count + 1]);
  expect(loadedActivityTitles(), contains('Synced navigation fix'));
  expect(find.text('Clear repository filter'), findsOneWidget);

  gated.complete();
  github.onFetch = null;
  await until(
    () => visible('Saved feed') && refresh.evaluate().isNotEmpty,
    'manual refresh failure retains old Activity',
  );
  expect(loadedActivityTitles(), contains('Synced navigation fix'));
  expect(find.text('Clear repository filter'), findsOneWidget);

  final oldActivityError = find.text(
    'No network connection. Check your internet and try again. '
    'Showing saved activity.',
  );
  expect(oldActivityError, findsOneWidget);
  final heldActivityRetry = Completer<void>();
  addTearDown(() {
    if (!heldActivityRetry.isCompleted) heldActivityRetry.complete();
  });
  github.onFetch = () => heldActivityRetry.future;
  final beforeSavedActivityRetry = requests();
  await revealControl(activityRetry);
  await tester.tap(activityRetry);
  await until(
    () => inProgress.evaluate().isNotEmpty && currentIntegration().isBusy,
    'pending retry of scoped saved Activity',
  );
  expect(
    oldActivityError,
    findsNothing,
    reason: 'The previous failure is not the status of an in-flight check.',
  );
  final savedActivityPending = find.text(
    'Checking GitHub for updates. Showing saved activity.',
  );
  Future<void> revealWhileActivityIsBusy(Finder control) async {
    // The toolbar has an indeterminate spinner; it must not be settled while
    // the test intentionally holds the provider response open.
    await tester.ensureVisible(control);
    await tester.pump(const Duration(milliseconds: 300));
    expect(control.hitTestable(), findsOneWidget);
  }

  await revealWhileActivityIsBusy(savedActivityPending);
  expectReadableText(tester, savedActivityPending);
  expect(
    find.ancestor(
      of: savedActivityPending,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    ),
    findsWidgets,
  );
  expect(inProgress, findsOneWidget);
  expect(tester.widget<IconButton>(inProgress).onPressed, isNull);
  expect(activityRetry, findsNothing);
  expect(find.text('Refresh'), findsNothing);
  expect(find.text('Saved feed'), findsOneWidget);
  expect(find.text('Clear repository filter'), findsOneWidget);

  // A refresh does not block filtering the snapshot, reset its repository
  // scope, or issue a new request when the user edits or clears their query.
  await revealWhileActivityIsBusy(search);
  await tester.enterText(search, 'not-a-fixture-event');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pump(const Duration(milliseconds: 300));
  expect(
    find.text('No loaded activities match your search and filters.'),
    findsOneWidget,
  );
  final clearSearchDuringRetry = find.byTooltip('Clear activity search');
  await revealWhileActivityIsBusy(clearSearchDuringRetry);
  await tester.tap(clearSearchDuringRetry);
  await tester.pump(const Duration(milliseconds: 300));
  expect(loadedActivityTitles(), contains('Synced navigation fix'));
  final savedCard = find.text('Synced navigation fix');
  if (savedCard.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      savedCard,
      260,
      scrollable: activityFeedScrollable(),
    );
  }
  await revealWhileActivityIsBusy(savedCard);
  expect(find.text('Clear repository filter'), findsOneWidget);
  expect(requests(), [for (final count in beforeSavedActivityRetry) count + 1]);

  github.onFetch = null;
  heldActivityRetry.complete();
  await until(
    () =>
        oldActivityError.evaluate().isNotEmpty && !currentIntegration().isBusy,
    'typed offline failure returns after the held Activity retry',
  );
  expect(savedActivityPending, findsNothing);
  expect(activityRetry, findsOneWidget);
  expect(loadedActivityTitles(), contains('Synced navigation fix'));

  // An overlay may briefly report inactive. Only a full background return
  // gets one automatic attempt, and it may fail without replacing the feed.
  expect(currentIntegration().canRetryNetworkOnResume, isTrue);
  final beforeForeground = requests();
  await simulateForegroundReturn(tester, backgrounded: false);
  expect(requests(), beforeForeground);
  await simulateForegroundReturn(tester);
  await until(
    () =>
        requests()[2] == beforeForeground[2] + 1 &&
        !currentIntegration().isBusy &&
        visible('Saved feed'),
    'one foreground retry while still offline',
  );
  expect(requests(), [for (final count in beforeForeground) count + 1]);
  expect(loadedActivityTitles(), contains('Synced navigation fix'));
  expect(find.text('Clear repository filter'), findsOneWidget);
  final afterForeground = requests();
  await simulateForegroundReturn(tester);
  expect(requests(), afterForeground);

  github
    ..dataFailure = null
    ..activities = [
      activity(
        'fixture-alice',
        'Recovered scoped event',
        DeveloperActivityType.issueOpened,
      ),
      sampleActivity(
        id: 'unrelated-after-sync',
        title: 'Another repository refreshed',
        repository: 'fixture-alice/other-workload',
      ),
    ];
  await tester.tap(refresh);
  await until(
    () =>
        visible('Synced feed') &&
        loadedActivityTitles().contains('Recovered scoped event'),
    'manual sync success without leaving Activity',
  );
  expect(requests(), [for (final count in afterForeground) count + 1]);
  expect(loadedActivityTitles(), isNot(contains('Synced navigation fix')));
  expect(
    loadedActivityTitles(),
    isNot(contains('Another repository refreshed')),
  );
  expect(find.text('Clear repository filter'), findsOneWidget);

  // A complete sync re-arms the budget, but returning while fresh is a no-op.
  expect(currentIntegration().isStale, isFalse);
  final afterManualRecovery = requests();
  await simulateForegroundReturn(tester);
  expect(requests(), afterManualRecovery);

  github.failActivity = true;
  await tester.tap(refresh);
  await until(
    () =>
        currentIntegration().canRetryNetworkOnResume &&
        !currentIntegration().isBusy &&
        visible('Saved feed'),
    'network-only failure in a new outage',
  );
  final beforeRecovery = requests();
  github
    ..failActivity = false
    ..activities = [
      activity(
        'fixture-alice',
        'Foreground recovery event',
        DeveloperActivityType.issueOpened,
      ),
    ];
  await simulateForegroundReturn(tester);
  await until(
    () =>
        visible('Synced feed') &&
        loadedActivityTitles().contains('Foreground recovery event'),
    'successful foreground retry in the same scoped route',
  );
  expect(requests(), [for (final count in beforeRecovery) count + 1]);
  expect(find.text('Clear repository filter'), findsOneWidget);
  expect(loadedActivityTitles(), isNot(contains('Recovered scoped event')));

  // Activity supplies the primary NetworkUnavailable error, but the rate
  // limit from the later contribution endpoint must veto automatic retry.
  github
    ..failActivity = true
    ..contributionFailure = RateLimited(
      resetAt: DateTime(clock.year, clock.month, clock.day, 13, 7),
    );
  await tester.tap(refresh);
  await until(
    () => visible('Saved feed') && !currentIntegration().isBusy,
    'mixed network and rate-limit failure',
  );
  expect(currentIntegration().failure, isA<NetworkUnavailable>());
  expect(currentIntegration().canRetryNetworkOnResume, isFalse);
  final beforeMixed = requests();
  await simulateForegroundReturn(tester);
  expect(requests(), beforeMixed);
  expect(loadedActivityTitles(), contains('Foreground recovery event'));
  expect(find.text('Clear repository filter'), findsOneWidget);
  final mixedNetwork = find.textContaining('No network connection');
  final calendarLimit = find.textContaining(
    'GitHub rate limit reached. Try again after 13:07.',
  );
  expect(mixedNetwork, findsOneWidget);
  expect(calendarLimit, findsNothing);
  await openTab('/contributions');
  expect(
    calendarLimit,
    findsOneWidget,
    reason: 'Contributions must name its own failure, not the first one.',
  );
  await revealControl(calendarLimit);
  expectReadableText(tester, calendarLimit);
  expect(mixedNetwork, findsNothing);
  expect(total(), '29');
  expect(find.text('Retry calendar refresh'), findsOneWidget);
  expect(requests(), beforeMixed);
  github
    ..failActivity = false
    ..contributionFailure = null;

  await openTab('/');
  expect(syncOn(DashboardPage), findsOneWidget);
  await openTab('/profile');
  await checkIncompleteProfile(hadFullSync: true);
  final previousFullSync = connection.load()!.lastSyncedAt;
  expect(previousFullSync, isNotNull);
  final profileRefresh = onProfile(
    find.widgetWithText(OutlinedButton, 'Refresh'),
  );
  final allowProfileRefresh = Completer<void>();
  addTearDown(() {
    if (!allowProfileRefresh.isCompleted) allowProfileRefresh.complete();
  });
  github.onFetch = () => allowProfileRefresh.future;
  final beforeProfileRefresh = requests();
  await revealControl(profileRefresh);
  await tester.tap(profileRefresh);
  await until(
    () => syncPending.evaluate().isNotEmpty && currentIntegration().isBusy,
    'visible Profile refresh progress',
  );
  expect(lastFullSync, findsOneWidget);
  expect(connection.load()!.lastSyncedAt, previousFullSync);
  expect(syncComplete, findsNothing);
  final pendingRefresh = onProfile(
    find.widgetWithText(OutlinedButton, 'Syncing…'),
  );
  expect(tester.widget<OutlinedButton>(pendingRefresh).onPressed, isNull);
  allowProfileRefresh.complete();
  github.onFetch = null;
  await until(
    () => syncComplete.evaluate().isNotEmpty && !currentIntegration().isBusy,
    'completed full sync in Profile',
  );
  await revealControl(syncComplete);
  expectReadableText(tester, syncComplete);
  expect(lastFullSync, findsOneWidget);
  expect(syncIncomplete, findsNothing);
  expect(syncPending, findsNothing);
  final afterProfileRefresh = requests();
  expect(afterProfileRefresh, [
    for (final count in beforeProfileRefresh) count + 1,
  ]);
  await openTab('/contributions');
  expect(calendarLimit, findsNothing);
  expect(find.text('Retry'), findsNothing);
  expect(
    find.descendant(
      of: find.byType(ContributionsHeader),
      matching: find.text('LIVE'),
    ),
    findsOneWidget,
  );
  expect(total(), '29');
  expect(requests(), afterProfileRefresh);
  await openTab('/profile');

  // Exercise actual Settings and storage. Only this fixture's persistence
  // callback fails or waits; successful clears use Android's preferences.
  final settings = find.text('Settings');
  await revealControl(settings);
  await tester.tap(settings);
  await tester.pumpAndSettle();
  final resetHistory = find.widgetWithText(
    OutlinedButton,
    'Reset progression history',
  );
  final clearingHistory = find.widgetWithText(
    OutlinedButton,
    'Clearing history…',
  );
  final clearedHistory = find.text('Progression history cleared.');
  final failedHistory = find.text(
    'Could not confirm that progression history was cleared. Try again.',
  );
  IntelligenceState currentProgress() => tester
      .element(resetHistory.evaluate().isEmpty ? clearingHistory : resetHistory)
      .read<IntelligenceBloc>()
      .state;
  Future<void> confirmHistoryReset({required bool confirmed}) async {
    await revealControl(resetHistory);
    await tester.tap(resetHistory);
    await tester.pumpAndSettle();
    expect(find.text('Reset progression history?'), findsOneWidget);
    await tester.tap(find.text(confirmed ? 'Reset' : 'Cancel'));
    await tester.pumpAndSettle();
  }

  final providerBeforeReset = requests();
  expect(
    currentProgress().progression.isQuestCompleted(historicalQuest),
    isTrue,
  );
  final activityXpBefore = currentProgress().intelligence.xp.activityXp;
  await confirmHistoryReset(confirmed: false);
  expect(progression.clearedAccounts, isEmpty);
  final failClear = Completer<void>();
  final allowClear = Completer<void>();
  addTearDown(() {
    if (!failClear.isCompleted) failClear.complete();
    if (!allowClear.isCompleted) allowClear.complete();
  });
  progression.beforeClear = () async {
    await failClear.future;
    throw StateError('Synthetic local progression storage error');
  };
  await confirmHistoryReset(confirmed: true);
  expect(progression.clearedAccounts, [aliceProgression]);
  expect(clearedHistory, findsNothing);
  expect(clearingHistory, findsOneWidget);
  expect(tester.widget<OutlinedButton>(clearingHistory).onPressed, isNull);
  expect(
    progression.load(aliceProgression).isQuestCompleted(historicalQuest),
    isTrue,
  );
  failClear.complete();
  await until(
    () => failedHistory.evaluate().isNotEmpty,
    'failed history reset',
  );
  await revealControl(failedHistory);
  expectReadableText(tester, failedHistory);
  expect(clearedHistory, findsNothing);
  expect(
    find.textContaining('Synthetic local progression storage error'),
    findsNothing,
  );
  expect(
    currentProgress().progression.isQuestCompleted(historicalQuest),
    isTrue,
  );
  expect(
    progression.load(aliceProgression).isQuestCompleted(historicalQuest),
    isTrue,
  );

  progression.beforeClear = () => allowClear.future;
  await confirmHistoryReset(confirmed: true);
  expect(progression.clearedAccounts, [aliceProgression, aliceProgression]);
  expect(clearingHistory, findsOneWidget);
  expect(clearedHistory, findsNothing);
  progression.beforeClear = null;
  allowClear.complete();
  await until(
    () =>
        clearedHistory.evaluate().isNotEmpty &&
        !currentProgress().progression.isQuestCompleted(historicalQuest),
    'confirmed history reset and re-derived metrics',
  );
  expect(failedHistory, findsNothing);
  expect(currentProgress().intelligence.xp.activityXp, activityXpBefore);
  expect(
    progression.load(aliceProgression).isQuestCompleted(historicalQuest),
    isFalse,
  );
  expect(
    progression.load(otherProgression).isQuestCompleted(historicalQuest),
    isTrue,
  );
  expect(requests(), providerBeforeReset);
  await tester.pageBack();
  await tester.pumpAndSettle();

  // Leave the calendar saved before disconnecting: the failed credential
  // removal must not also render its otherwise-available refresh card.
  github.contributionFailure = const RateLimited();
  await revealControl(profileRefresh);
  await tester.tap(profileRefresh);
  await until(
    () =>
        !currentIntegration().isBusy &&
        currentIntegration().isContributionSaved,
    'saved calendar before disconnect',
  );
  github.contributionFailure = null;
  final disconnect = find.text('Disconnect');
  await revealControl(disconnect);
  await tester.tap(disconnect);
  await tester.pumpAndSettle();
  expect(find.text('Disconnect GitHub?'), findsOneWidget);
  final removal = Completer<void>();
  addTearDown(() {
    if (!removal.isCompleted) removal.complete();
  });
  github
    ..onDisconnect = (() => removal.future)
    ..disconnectFailure = const UnknownProviderError(
      detail: 'Synthetic local credential-store failure',
    );
  final removalsBefore = github.disconnectCalls;
  final requestsBeforeRemoval = requests();
  await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
  await until(
    () => visible('Disconnecting GitHub…'),
    'visible disconnect progress',
  );
  final pendingRemoval = find.text('Disconnecting GitHub…');
  await revealControl(pendingRemoval);
  expect(
    find.ancestor(
      of: pendingRemoval,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    ),
    findsOneWidget,
  );
  expect(find.text('Disconnect'), findsNothing);
  expect(find.text('Refresh'), findsNothing);
  await openTab('/');
  expect(syncOn(DashboardPage), findsNothing);
  expect(recentHomeEvents, findsNothing);
  expect(withinHomeActivity(find.text('View loaded activity')), findsNothing);
  await openTab('/profile');
  expect(pendingRemoval, findsOneWidget);
  expect(shareProfile, findsNothing);
  expect(tester.widget<ProfileSectionCard>(achievements).onTap, isNull);
  expect(find.text('0 unlocked'), findsNothing);

  final integration = tester
      .element(find.byType(MainShell))
      .read<IntegrationBloc>();
  integration
    ..add(const IntegrationDisconnectRequested())
    ..add(const IntegrationDataRefreshRequested());
  await simulateForegroundReturn(tester);
  expect(github.disconnectCalls, removalsBefore + 1);
  expect(requests(), requestsBeforeRemoval);
  expect(connection.load()?.account?.username, 'fixture-alice');
  Future<void> expectAliceSnapshots({required bool retained}) async {
    for (final namespace in ['contributions', 'repositories', 'activity']) {
      expect(
        await cache.read(
          accountId: 'github:fixture-alice',
          namespace: namespace,
          schemaVersion: 1,
        ),
        retained ? isNotNull : isNull,
        reason: namespace,
      );
    }
  }

  await expectAliceSnapshots(retained: true);
  github.onDisconnect = null;
  removal.complete();
  final retryRemoval = find.widgetWithText(FilledButton, 'Retry disconnect');
  await until(
    () => retryRemoval.evaluate().isNotEmpty,
    'retryable disconnect failure',
  );
  expect(
    find.text(
      'Could not confirm removal of GitHub access from this device. Try disconnecting again.',
    ),
    findsOneWidget,
  );
  expect(
    find.textContaining('Synthetic local credential-store failure'),
    findsNothing,
  );
  expect(connection.load()?.account?.username, 'fixture-alice');
  expect(github.connected, isTrue);
  await expectAliceSnapshots(retained: true);

  await revealControl(retryRemoval);
  expect(tester.getSize(retryRemoval).height, greaterThanOrEqualTo(48));

  final checksBeforeNavigation = github.isConnectedCalls;
  final connectsBeforeNavigation = github.connectCalls;
  await openTab('/activity');
  expect(
    currentIntegration().failure,
    isA<CredentialRemovalFailed>(),
    reason: 'Opening Activity must not replace the disconnect retry.',
  );
  expect(github.isConnectedCalls, checksBeforeNavigation);
  expect(requests(), requestsBeforeRemoval);
  expect(find.text('Try Again'), findsNothing);
  await revealControl(retryRemoval);

  // The shared error action is available in other provider views too.
  await openTab('/contributions');
  await revealControl(retryRemoval);
  expect(currentIntegration().isContributionSaved, isTrue);
  expect(find.text('Retry calendar refresh'), findsNothing);
  expect(find.text('Refresh calendar'), findsNothing);
  expect(github.isConnectedCalls, checksBeforeNavigation);
  await openTab('/profile');
  await revealControl(retryRemoval);
  expect(github.connectCalls, connectsBeforeNavigation);
  await expectAliceSnapshots(retained: true);

  // An already-enqueued generic connect/restore action must not get around
  // the failed disconnect state either. The explicit retry is still usable.
  integration
    ..add(const IntegrationConnectRequested())
    ..add(const IntegrationStarted());
  await tester.pumpAndSettle();
  expect(currentIntegration().failure, isA<CredentialRemovalFailed>());
  expect(github.isConnectedCalls, checksBeforeNavigation);
  expect(github.connectCalls, connectsBeforeNavigation);
  expect(requests(), requestsBeforeRemoval);

  await openTab('/activity');
  final retryGate = Completer<void>();
  addTearDown(() {
    if (!retryGate.isCompleted) retryGate.complete();
  });
  github
    ..disconnectFailure = null
    ..onDisconnect = () => retryGate.future;
  await revealControl(retryRemoval);
  expect(tester.getSize(retryRemoval).height, greaterThanOrEqualTo(48));
  await tester.tap(retryRemoval);
  await until(
    () =>
        visible('Disconnecting GitHub…') &&
        currentIntegration().isDisconnecting,
    'visible disconnect retry from Activity',
  );
  expect(retryRemoval, findsNothing);
  expect(find.text('Try Again'), findsNothing);
  final retryPendingAction = find.widgetWithText(
    FilledButton,
    'Disconnecting GitHub…',
  );
  await revealControl(retryPendingAction);
  expect(tester.widget<FilledButton>(retryPendingAction).onPressed, isNull);
  expect(github.connectCalls, connectsBeforeNavigation);
  github.onDisconnect = null;
  retryGate.complete();
  await until(
    () => currentIntegration().phase == IntegrationPhase.disconnected,
    'account disconnect after Activity retry',
  );
  expect(github.disconnectCalls, removalsBefore + 2);
  expect(requests(), requestsBeforeRemoval);
  expect(connection.load(), isNull);
  expect(github.connected, isFalse);
  await expectAliceSnapshots(retained: false);
  await openTab('/profile');
  expect(shareProfile, findsNothing);
  expect(tester.widget<ProfileSectionCard>(achievements).onTap, isNull);

  const replacementArchive = Repository(
    id: 'fixture-bob-archive',
    name: 'Replacement archive',
    fullName: 'fixture-bob/archive',
    owner: 'fixture-bob',
    url: '',
  );
  github
    ..profile = profile('fixture-bob')
    ..contributions = calendar(31)
    ..repositories = [repo('fixture-bob', 3), replacementArchive]
    ..activities = [
      sampleActivity(
        id: 'replacement-archive-commit',
        title: 'Replacement account commit',
        type: DeveloperActivityType.commitPushed,
        repository: 'FIXTURE-BOB/ARCHIVE',
      ),
      for (var index = 2; index <= 30; index++)
        activity(
          'fixture-bob',
          'Replacement activity $index',
          DeveloperActivityType.commitPushed,
        ),
    ]
    ..failActivity = true
    ..failContributions = true;
  final connect = find.widgetWithText(FilledButton, 'Connect GitHub');
  await revealControl(connect);
  await tester.tap(connect);
  await until(
    () => connection.load()?.account?.username == 'fixture-bob',
    'replacement account',
  );
  await until(() => !currentIntegration().isBusy, 'replacement profile data');
  await openTab('/activity');
  final firstFeedFailure = find.text(
    'No network connection. Check your internet and try again.',
  );
  final firstFeedPending = find.text('Loading recent GitHub activity…');
  Finder liveRegionFor(Finder target) => find.ancestor(
    of: target,
    matching: find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.liveRegion == true,
    ),
  );
  final firstFeedRetry = find.text('Retry');
  await revealControl(firstFeedRetry);
  expect(firstFeedFailure, findsOneWidget);
  expect(liveRegionFor(firstFeedFailure), findsWidgets);
  expect(firstFeedPending, findsNothing);
  expect(find.byType(ActivityItem), findsNothing);
  final activityRetryGate = Completer<void>();
  addTearDown(() {
    if (!activityRetryGate.isCompleted) activityRetryGate.complete();
  });
  github.onFetch = () => activityRetryGate.future;
  final beforeFirstFeedRetry = github.fetchActivityCalls;
  final firstFeedRetryPosition = tester.getCenter(firstFeedRetry);
  await tester.tapAt(firstFeedRetryPosition);
  await tester.tapAt(firstFeedRetryPosition);
  await until(() => currentIntegration().isRefreshing, 'first Activity retry');
  expect(firstFeedRetry, findsNothing);
  expect(firstFeedFailure, findsNothing);
  expect(firstFeedPending, findsOneWidget);
  expect(liveRegionFor(firstFeedPending), findsWidgets);
  expect(find.byType(ActivityItem), findsNothing);
  github.onFetch = null;
  activityRetryGate.complete();
  await until(
    () => !currentIntegration().isBusy && visible('Retry'),
    'Activity stays unavailable after the failed retry',
  );
  expect(currentIntegration().hasActivitySnapshot, isFalse);
  expect(firstFeedPending, findsNothing);
  expect(liveRegionFor(firstFeedFailure), findsWidgets);
  expect(github.fetchActivityCalls, beforeFirstFeedRetry + 1);

  await openTab('/');
  await revealOnHome(homeRetry);
  await Scrollable.ensureVisible(tester.element(homeRetry), alignment: .45);
  await tester.pumpAndSettle();
  expect(homeRetry.hitTestable(), findsOneWidget);
  expect(homeRetryError, findsOneWidget);
  expect(
    tester.getTopLeft(homeRetryError).dy,
    lessThan(tester.getTopLeft(homeRetry).dy),
    reason: 'Explain the first failure before offering its retry.',
  );
  expect(currentIntegration().hasActivitySnapshot, isFalse);
  expect(recentHomeEvents, findsNothing);
  expect(
    withinHomeActivity(find.textContaining('no public events')),
    findsNothing,
  );

  final allowFirstHomeActivity = Completer<void>();
  addTearDown(() {
    if (!allowFirstHomeActivity.isCompleted) allowFirstHomeActivity.complete();
  });
  github
    ..failActivity = false
    ..onFetch = () => allowFirstHomeActivity.future;
  final firstActivityRequests = github.fetchActivityCalls;
  await tester.tap(homeRetry);
  await until(() => currentIntegration().isRefreshing, 'first Home feed retry');
  final firstHomePending = withinHomeActivity(
    find.text('Loading your recent activity…'),
  );
  expect(firstHomePending, findsOneWidget);
  expect(
    find.ancestor(
      of: firstHomePending,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    ),
    findsWidgets,
  );
  expect(homeRetryError, findsNothing);
  expect(homeRetry, findsNothing);
  expect(recentHomeEvents, findsNothing);
  github.onFetch = null;
  allowFirstHomeActivity.complete();
  await until(
    () =>
        !currentIntegration().isBusy &&
        currentIntegration().hasActivitySnapshot,
    'first synced Home activity feed',
  );
  expect(github.fetchActivityCalls, firstActivityRequests + 1);
  expect(firstHomePending, findsNothing);
  expect(
    withinHomeActivity(find.text('Replacement account commit')),
    findsOneWidget,
  );
  expect(withinHomeActivity(find.text(savedReviewTitle)), findsNothing);

  await openTab('/profile');
  final beforeReplacementShare = requests();
  await openEarnedAchievements('github:fixture-bob');
  expect(priorBadge, findsNothing);
  final replacementBadge = find.descendant(
    of: earnedDialog,
    matching: find.text('First Steps'),
  );
  await revealControl(replacementBadge);
  await closeEarnedAchievements();
  expect(requests(), beforeReplacementShare);
  await showPublicProfile('fixture-bob');
  expect(find.text('https://github.com/fixture-alice'), findsNothing);
  await tester.tap(copyProfile);
  await tester.pumpAndSettle();
  await expectClipboardText(tester, 'https://github.com/fixture-bob');
  await closePublicProfile();
  expect(requests(), beforeReplacementShare);
  await openTab('/contributions');
  final firstCalendarError = find.text(
    'No network connection. Check your internet and try again.',
  );
  await until(
    () =>
        firstCalendarError.evaluate().isNotEmpty &&
        !currentIntegration().isBusy,
    'replacement account without a contribution snapshot',
  );
  expect(currentIntegration().hasActivitySnapshot, isTrue);
  expect(currentIntegration().repositories, hasLength(2));
  expect(currentIntegration().contributions, isNull);
  expect(calendarWidget, findsNothing);
  expect(total(), isNull);

  final allowFirstCalendar = Completer<void>();
  addTearDown(() {
    if (!allowFirstCalendar.isCompleted) allowFirstCalendar.complete();
  });
  github
    ..failContributions = false
    ..onFetch = () => allowFirstCalendar.future;
  final beforeFirstCalendar = requests();
  await revealControl(retry);
  await tester.tap(retry);
  await until(
    () => currentIntegration().isRefreshing,
    'first calendar retry while other account data is already loaded',
  );
  expect(currentIntegration().isLoadingData, isFalse);
  final firstCalendarLoading = find.text('Loading your contribution calendar…');
  expect(
    firstCalendarLoading,
    findsOneWidget,
    reason: 'A pending first calendar is not an empty contribution history.',
  );
  await revealControl(firstCalendarLoading);
  expectReadableText(tester, firstCalendarLoading);
  expect(
    find.ancestor(
      of: firstCalendarLoading,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    ),
    findsWidgets,
  );
  expect(find.textContaining('No contributions recorded'), findsNothing);
  expect(firstCalendarError, findsNothing);
  expect(retry, findsNothing);
  expect(calendarWidget, findsNothing);
  expect(requests(), [for (final count in beforeFirstCalendar) count + 1]);

  github.onFetch = null;
  allowFirstCalendar.complete();
  await until(
    () => visible('LIVE') && total() == '37',
    'replacement account calendar',
  );
  expect(firstCalendarLoading, findsNothing);
  expect(requests(), [for (final count in beforeFirstCalendar) count + 1]);
  expect(total(), '37');
  expect(shownWeeks(), isNot(same(olderPage)));
  expect(shownWeeks().first.first.date, recentFirst);
  expect(
    tester
        .element(find.byType(MainShell))
        .read<IntegrationBloc>()
        .state
        .connection
        ?.account
        ?.username,
    'fixture-bob',
  );
  await openTab('/');
  await revealOnHome(find.text('3 open issues and pull requests'));
  expect(find.text('8 open issues and pull requests'), findsNothing);
  expect(find.text('12 open issues and pull requests'), findsNothing);
  expect(find.text('fixture-alice/demo-workload'), findsNothing);
  expect(find.text('Explore 30 loaded repositories'), findsNothing);
  expect(find.text('Archive project 30'), findsNothing);
  expect(find.text('Explore 2 loaded repositories'), findsNothing);
  expect(find.byTooltip('View activity for fixture-bob/archive'), findsNothing);
  await revealOnHome(withinHomeActivity(find.text('Synced activity')));
  expect(
    withinHomeActivity(find.text('Replacement account commit')),
    findsOneWidget,
  );
  expect(withinHomeActivity(find.text(savedReviewTitle)), findsNothing);

  // Fail a refresh to prove the compact row works with saved data, with no
  // expanded explorer and no workload shortcut for the unreported count.
  github.dataFailure = const NetworkUnavailable();
  final dashboardRefresh = syncOn(DashboardPage);
  await revealOnHome(dashboardRefresh);
  await tester.tap(dashboardRefresh);
  await until(
    () =>
        currentIntegration().isRepositorySaved &&
        currentIntegration().activityFailure != null &&
        !currentIntegration().isBusy,
    'saved repositories and Activity for the small account',
  );
  final smallArchiveCard = find.widgetWithText(
    RepositoryCard,
    'Replacement archive',
  );
  await revealOnHome(smallArchiveCard);
  final smallArchiveShortcut = find.descendant(
    of: smallArchiveCard,
    matching: find.widgetWithText(TextButton, 'View activity'),
  );
  expect(
    smallArchiveShortcut,
    findsOneWidget,
    reason: 'A small loaded list has no alternative explorer for the archive.',
  );
  await revealControl(smallArchiveShortcut);
  expect(tester.getSize(smallArchiveShortcut).height, greaterThanOrEqualTo(48));
  final requestsBeforeSmallList = requests();
  final smallArchiveTap = tester.getCenter(smallArchiveShortcut);
  await tester.tapAt(smallArchiveTap);
  await tester.tapAt(smallArchiveTap);
  await until(
    () => visible('Showing loaded activity for fixture-bob/archive.'),
    'scoped saved Activity from the compact recent repository row',
  );
  expect(loadedActivityTitles(), ['Replacement account commit']);
  expect(find.text('1 of 1 loaded activity'), findsOneWidget);
  expect(find.byType(ActivityMilestonesCard), findsNothing);
  await revealActivityText(tester, 'Replacement account commit');
  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(smallArchiveShortcut.hitTestable(), findsOneWidget);
  expect(requests(), requestsBeforeSmallList);

  await openTab('/activity');
  await until(
    () => loadedActivityTitles().contains('Replacement account commit'),
    'replacement activity',
  );
  expect(
    tester.widget<TextField>(find.byType(TextField)).controller!.text,
    isEmpty,
  );
  expect(loadedActivityTitles(), isNot(contains('Synced navigation fix')));
  expect(find.text('Clear repository filter'), findsNothing);

  // Exercise a full provider page on the routed UI and installed emulator.
  // Count mounted widgets explicitly, not just those hit-testable on screen.
  expect(loadedActivityTitles().length, 30);
  expect(
    find.byType(ActivityItem, skipOffstage: false).evaluate().length,
    lessThan(30),
  );
  const lastActivity = 'Replacement activity 30';
  const footer = 'End of loaded activities';
  expect(find.text(lastActivity, skipOffstage: false), findsNothing);
  expect(find.text(footer, skipOffstage: false), findsNothing);
  final requestsBeforeScroll = requests();
  await revealActivityText(tester, 'Replacement account commit');
  expect(find.text('Replacement account commit').hitTestable(), findsOneWidget);
  await revealActivityText(tester, lastActivity);
  expect(find.text(lastActivity).hitTestable(), findsOneWidget);
  final lastCard = find.ancestor(
    of: find.text(lastActivity),
    matching: find.byType(ActivityItem),
  );
  expect(tester.widget<ActivityItem>(lastCard).isLast, isTrue);
  await revealActivityText(tester, footer);
  expectReadableActivityText(tester, footer);
  const limitNote = 'Scrolling does not load more events from GitHub.';
  await revealActivityText(tester, limitNote);
  expectReadableActivityText(tester, limitNote);
  expect(find.text('End of sample feed'), findsNothing);
  expect(requests(), requestsBeforeScroll);
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}
