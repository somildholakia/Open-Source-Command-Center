import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/auth/presentation/bloc/auth.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/progress_level_card.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/progress_stat_row.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/progress_quest_card.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_lifecycle_cycle.dart';
import 'fake_developer_provider.dart';

const _username = 'fixture-share';
const _accountId = 'github:fixture-share';

class _ProgressAuth extends AuthService {
  final signOutGate = Completer<void>();

  @override
  Future<void> signOut() async {
    await signOutGate.future;
    throw StateError('Synthetic sign-out failure');
  }

  @override
  UserModel get currentUser => const UserModel(
    uid: 'fixture-progress-clipboard',
    email: 'fixture@example.invalid',
    displayName: 'Progress Fixture',
  );
}

/// Drives the real Progress route. Only identity and provider transport are
/// synthetic; installed Android uses its usual clipboard and preference plugin.
Future<void> exerciseProgressShare(
  WidgetTester tester, {
  VoidCallback? rejectNextCopy,
  ({VoidCallback release, int Function() writes})? gatedCopy,
}) async {
  final prefs = await SharedPreferences.getInstance();
  // Cross a local Sunday/Monday boundary without touching the device clock.
  final clock = DateTime(2026, 11, 29, 23, 59);
  var progressClock = clock;
  final history = SharedPrefsProgressionStore(prefs);
  ContributionSummary calendar(int count) => ContributionSummary(
    dailyCounts: {contributionDateKey(clock): count},
    fetchedAt: clock,
  );
  final lastSaved = clock.toUtc().subtract(const Duration(hours: 4));
  await SharedPrefsConnectionStore(prefs).save(
    ProviderConnectionRecord.connected(
      providerId: 'github',
      account: const ConnectedAccount(
        providerId: 'github',
        username: _username,
        avatarUrl: '',
        profileUrl: '',
      ),
    ).copyWith(lastSyncedAt: lastSaved),
  );
  await LocalSnapshotStore(prefs).write(
    accountId: _accountId,
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(calendar(4)),
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    dataFailure: const RateLimited(),
    contributions: calendar(29),
    profile: const DeveloperProfile(
      id: _username,
      username: _username,
      displayName: 'Progress Fixture',
      avatarUrl: '',
      profileUrl: '',
    ),
  );
  final copy = find.byWidgetPredicate(
    (widget) =>
        widget is IconButton && widget.tooltip == 'Copy progress summary',
  );
  final shell = find.byType(MainShell);
  final authService = _ProgressAuth();
  final removal = Completer<void>();
  final allowRefresh = Completer<void>();

  Future<void> until(bool Function() ready, String description) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Timed out waiting for $description');
  }

  Future<String> copyWithCount(int count) async {
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    expect(copy.hitTestable(), findsOneWidget);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    final expected = 'Contributions: $count across ';
    var received = '';
    for (var i = 0; i < 30; i++) {
      received = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (received.contains(expected)) return received;
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(received, contains(expected), reason: 'Share the displayed count');
    return received;
  }

  try {
    await tester.pumpWidget(
      App(
        authService: authService,
        developerProvider: provider,
        progressionStore: history,
        progressionClock: () => progressClock,
      ),
    );
    await tester.pumpAndSettle();
    final auth = tester.element(shell).read<AuthBloc>();
    final integration = tester.element(shell).read<IntegrationBloc>();
    final progress = tester.element(shell).read<IntelligenceBloc>();
    await until(
      () =>
          progress.state.intelligence.metrics.totalContributions == 4 &&
          progress.state.isStale &&
          !progress.state.busy,
      'four saved contributions after the offline restore',
    );
    await tester.tap(find.byKey(const ValueKey('navigation-/progress')));
    await tester.pumpAndSettle();

    final rateLimited = find.text(
      'GitHub rate limit reached. Try again in a little while. Showing saved progress.',
    );
    expect(
      rateLimited,
      findsOneWidget,
      reason: 'Show the actual provider failure',
    );
    final requestsBeforeRefresh = provider.fetchContributionsCalls;
    if (rejectNextCopy != null) {
      rejectNextCopy();
      await tester.ensureVisible(copy);
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(
        find.text('Could not copy the progress summary. Try again.'),
        findsOneWidget,
      );
      expect(await Clipboard.getData(Clipboard.kTextPlain), isNull);
      expect(tester.widget<IconButton>(copy).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    }
    if (gatedCopy != null) {
      try {
        await tester.ensureVisible(copy);
        final focus = Focus.of(
          tester.element(
            find.descendant(
              of: copy,
              matching: find.byIcon(Icons.ios_share_rounded),
            ),
          ),
        );
        focus.requestFocus();
        await tester.pump();
        final press = tester.widget<IconButton>(copy).onPressed!;
        final before = gatedCopy.writes();
        press();
        press();
        await tester.pump(const Duration(milliseconds: 100));
        expect(gatedCopy.writes(), before + 1);
        expect(focus.hasPrimaryFocus, isTrue);
        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          final pending = tester.getSemantics(copy).getSemanticsData();
          expect(pending.value, 'Copying progress summary…');
          expect(pending.flagsCollection.isLiveRegion, isTrue);
        } finally {
          semantics.dispose();
        }
      } finally {
        gatedCopy.release();
      }
      await tester.pumpAndSettle();
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(tester.getSemantics(copy).getSemanticsData().value, isEmpty);
      } finally {
        semantics.dispose();
      }
    }
    final writesBeforeNextCopy = gatedCopy?.writes();
    final saved = await copyWithCount(4);
    if (writesBeforeNextCopy != null) {
      expect(gatedCopy!.writes(), writesBeforeNextCopy + 1);
    }
    expect(saved, contains('Current streak: 1 day'));
    expect(provider.fetchContributionsCalls, requestsBeforeRefresh);

    final dailyCard = find.widgetWithText(
      ProgressQuestCard,
      'Daily Contribution',
    );
    Finder questText(String text) =>
        find.descendant(of: dailyCard, matching: find.text(text));
    QuestProgress evaluated(String id) => progress.state.intelligence.quests
        .firstWhere((quest) => quest.id == id);
    List<int> requests() => [
      provider.fetchProfileCalls,
      provider.fetchRepositoriesCalls,
      provider.fetchActivityCalls,
      provider.fetchContributionsCalls,
    ];

    await tester.ensureVisible(dailyCard);
    await tester.pumpAndSettle();
    expect(questText('COMPLETED').hitTestable(), findsOneWidget);
    expect(questText('1 / 1'), findsOneWidget);
    final sundayDaily = evaluated('daily_contribution');
    final sundayWeekly = evaluated('weekly_contributions');
    expect(sundayWeekly.progress, 4);
    expect(progress.state.intelligence.streak.activeToday, isTrue);
    expect(
      history.load(_accountId).isQuestCompleted(sundayDaily.periodKey),
      isTrue,
    );
    final priorQuestXp = progress.state.intelligence.xp.questXp;
    final beforeRollover = requests();
    final sourceBefore = progress.state.lastSyncedAt;
    final pendingBeforeRollover = progress.state.intelligence;

    progressClock = DateTime(2026, 11, 30, 0, 1);
    await simulateForegroundReturn(tester, backgrounded: false);
    expect(progress.state.intelligence, same(pendingBeforeRollover));
    expect(requests(), beforeRollover);

    await simulateForegroundReturn(tester);
    await until(
      () => evaluated('daily_contribution').periodKey != sundayDaily.periodKey,
      'daily quest rollover from saved data on genuine foreground return',
    );
    expect(questText('COMPLETED'), findsNothing);
    expect(questText('Waiting for today’s contribution data.'), findsOneWidget);
    expect(questText('0 / 1'), findsNothing);
    expect(
      evaluated('weekly_contributions').periodKey,
      isNot(sundayWeekly.periodKey),
    );
    expect(evaluated('weekly_contributions').progress, 0);
    expect(progress.state.intelligence.streak.activeToday, isFalse);
    expect(progress.state.intelligence.xp.questXp, priorQuestXp);
    expect(progress.state.intelligence.metrics.totalContributions, 4);
    expect(
      history.load(_accountId).isQuestCompleted(sundayDaily.periodKey),
      isTrue,
    );
    expect(progress.state.isStale, isTrue);
    expect(progress.state.lastSyncedAt, sourceBefore);
    expect(requests(), beforeRollover);
    final afterRollover = progress.state.intelligence;
    await simulateForegroundReturn(tester);
    expect(progress.state.intelligence, same(afterRollover));
    expect(requests(), beforeRollover);

    final retry = find.text('Retry');
    final retryButton = find.widgetWithText(TextButton, 'Retry');
    final savedRetry = tester.widget<TextButton>(retryButton).onPressed!;
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    provider
      ..dataFailure = null
      ..onFetch = (() => allowRefresh.future);
    await tester.tap(retry);
    final pending = find.text(
      'Checking GitHub for updates. Showing saved progress.',
    );
    await until(
      () => integration.state.isBusy && pending.evaluate().isNotEmpty,
      'visible refresh progress without losing saved metrics',
    );
    expect(progress.state.intelligence.metrics.totalContributions, 4);
    expect(find.byType(ProgressLevelCard), findsOneWidget);
    expect(
      find.ancestor(
        of: pending,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );
    expect(rateLimited, findsNothing);
    expect(retry, findsNothing);
    final refreshing = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && widget.tooltip == 'Refreshing GitHub data',
    );
    expect(tester.widget<IconButton>(refreshing).onPressed, isNull);
    integration.add(const IntegrationDataRefreshRequested());
    await tester.pump(const Duration(milliseconds: 100));
    expect(provider.fetchContributionsCalls, requestsBeforeRefresh + 1);
    provider.onFetch = null;
    allowRefresh.complete();
    await until(
      () =>
          progress.state.intelligence.metrics.totalContributions == 29 &&
          !progress.state.isStale &&
          !progress.state.busy,
      '29 synced contributions on the same Progress screen',
    );
    final synced = await copyWithCount(29);
    expect(provider.fetchContributionsCalls, requestsBeforeRefresh + 1);
    expect(saved, contains('refresh incomplete'));
    expect(saved, contains(lastSaved.toIso8601String()));
    expect(synced, isNot(contains('refresh incomplete')));
    expect(
      synced,
      contains(progress.state.lastSyncedAt!.toUtc().toIso8601String()),
    );
    expect(saved, isNot(contains(_username)));
    expect(synced, isNot(contains(_username)));
    expect(pending, findsNothing);
    expect(rateLimited, findsNothing);
    final afterSuccessfulRefresh = requests();
    savedRetry();
    await tester.pumpAndSettle();
    expect(requests(), afterSuccessfulRefresh);
    expect(progress.state.intelligence.metrics.totalContributions, 29);

    // A fresh Progress screen can also refresh directly. A real network
    // failure is distinct from the first rate limit and keeps the new data.
    final toolbarRefresh = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && widget.tooltip == 'Refresh GitHub data',
    );
    expect(toolbarRefresh.hitTestable(), findsOneWidget);
    expect(tester.getSize(toolbarRefresh).height, greaterThanOrEqualTo(48));
    provider.dataFailure = const NetworkUnavailable();
    await tester.tap(toolbarRefresh);
    await until(
      () => progress.state.isStale && !progress.state.busy,
      'network failure from the Progress toolbar refresh',
    );
    expect(
      find.text(
        'No network connection. Check your internet and try again. Showing saved progress.',
      ),
      findsOneWidget,
    );
    expect(progress.state.intelligence.metrics.totalContributions, 29);
    expect(provider.fetchContributionsCalls, requestsBeforeRefresh + 2);

    // An unrelated repository is enough to keep other progress shareable,
    // but it is not a calendar or dated event and cannot prove zero streak.
    provider
      ..dataFailure = null
      ..repositories = [
        const Repository(
          id: 'known-repository',
          name: 'visible',
          fullName: '$_username/visible',
          owner: _username,
          url: '',
        ),
      ]
      ..contributions = const ContributionSummary(dailyCounts: {});
    await tester.tap(toolbarRefresh);
    await until(
      () =>
          !progress.state.busy &&
          !progress.state.isStale &&
          progress.state.hasData &&
          !progress.state.intelligence.hasStreakEvidence,
      'fresh metadata-only progress with no dated streak',
    );
    final streak = tester.widget<ProgressStatCard>(
      find.byKey(const ValueKey('progress-current-streak')),
    );
    expect(streak.value, '—');
    expect(streak.subtext, 'No dated data');
    final beforeCopy = requests();
    final noStreak = await copyWithCount(0);
    expect(noStreak, contains('Current streak: unavailable (no dated data)'));
    expect(noStreak, isNot(contains('Current streak: 0 days')));
    expect(requests(), beforeCopy);

    auth.add(const AuthSignOutRequested());
    await until(() => auth.state is AuthSigningOut, 'sign-out pending');
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(copy).onPressed, isNull);
    authService.signOutGate.complete();
    await until(() => auth.state is AuthSignOutFailed, 'sign-out failed');
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(copy).onPressed, isNull);
    expect((await Clipboard.getData(Clipboard.kTextPlain))?.text, noStreak);
    // The auth snackbar is covered separately. Recheck the authenticated
    // account without depending on when a queued snackbar becomes tappable.
    auth.add(const AuthCheckRequested());
    await until(
      () =>
          auth.state is AuthAuthenticated &&
          !integration.state.isBusy &&
          tester.widget<IconButton>(copy).onPressed != null,
      'authenticated account can copy again',
    );

    provider.onDisconnect = () => removal.future;
    integration.add(const IntegrationDisconnectRequested());
    await until(() => integration.state.isDisconnecting, 'disconnect pending');
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(copy).onPressed, isNull);
    provider.disconnectFailure = const CredentialRemovalFailed();
    removal.complete();
    await until(
      () => integration.state.needsDisconnectRetry,
      'disconnect is waiting for a retry',
    );
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(copy).onPressed, isNull);
    expect((await Clipboard.getData(Clipboard.kTextPlain))?.text, noStreak);
    expect(retry, findsNothing);
    final whileRemoving = requests();
    savedRetry();
    await tester.pumpAndSettle();
    expect(requests(), whileRemoving);
    provider.disconnectFailure = null;
    integration.add(const IntegrationDisconnectRequested());
    await until(
      () => !progress.state.hasData,
      'previous summary removed from Progress',
    );
    expect(tester.widget<IconButton>(copy).onPressed, isNull);
    expect(tester.takeException(), isNull);
  } finally {
    if (!authService.signOutGate.isCompleted) {
      authService.signOutGate.complete();
    }
    if (!allowRefresh.isCompleted) allowRefresh.complete();
    if (!removal.isCompleted) removal.complete();
    await tester.pumpWidget(const SizedBox.shrink());
  }
}
