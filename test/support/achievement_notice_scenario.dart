import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/core/preferences/achievement_notice_preference.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/pages/progress_page.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/in_app_achievement_notice.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _NoticeAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'achievement-notice-fixture',
    displayName: 'Fixture',
  );
}

class _NoticeProvider extends FakeDeveloperProvider {
  _NoticeProvider({
    required super.profile,
    required super.activities,
    required super.contributions,
  }) : super(connected: true);

  bool failProfile = false;

  @override
  Future<DeveloperProfile> fetchProfile() async {
    if (!failProfile) return super.fetchProfile();
    fetchProfileCalls++;
    throw const RateLimited();
  }
}

/// Holds a real native-preferences write (except for the explicit fail
/// fixture) so the test can put lifecycle changes before save acknowledgement.
class _ControlledHistory implements PersistentProgressionStore {
  _ControlledHistory(this.delegate);

  final SharedPrefsProgressionStore delegate;
  Completer<bool>? finishingSave;
  bool waiting = false;

  @override
  ProgressionRecord load(String accountId) => delegate.load(accountId);

  @override
  Future<void> save(String accountId, ProgressionRecord record) async {
    final gate = finishingSave;
    if (gate != null) {
      waiting = true;
      try {
        if (!await gate.future) throw StateError('Fixture rejected this write');
      } finally {
        if (identical(finishingSave, gate)) finishingSave = null;
        waiting = false;
      }
    }
    await delegate.save(accountId, record);
  }

  @override
  Future<void> clear(String accountId) => delegate.clear(accountId);
}

/// Pauses one preference write in the widget fixture. Installed checks keep
/// the native preferences plugin and exercise the same keyboard entry point.
class NoticePreferenceWriteGate {
  final _acknowledge = Completer<void>();
  int attempts = 0;

  Future<void> beforeWrite() async {
    attempts++;
    await _acknowledge.future;
  }

  void release() => _acknowledge.complete();
}

/// Real Settings and Progress on phone/tablet. Provider snapshots and
/// lifecycle events are synthetic; persistent preference writes are real
/// platform preferences in the installed Android test.
Future<void> exerciseAchievementNotices(
  WidgetTester tester, {
  NoticePreferenceWriteGate? preferenceWriteGate,
}) async {
  final binding = tester.binding;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(AchievementNoticePreference.storageKey);
  const username = 'fixture-achievement-notices';
  const account = 'github:$username';
  final now = DateTime(2026, 7, 8, 12);
  final time = DateTime(2026, 7, 8, 10);

  DeveloperActivity event(String id, DeveloperActivityType type) =>
      sampleActivity(
        id: id,
        type: type,
        title: 'Fixture activity $id',
        repository: '$username/project',
        timestamp: time,
        commitCount: 1,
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
  final initialStore = SharedPrefsProgressionStore(prefs);
  await initialStore.clear(account);
  var history = _ControlledHistory(initialStore);
  final provider = _NoticeProvider(
    profile: sampleProfile(username: username),
    activities: [event('push', DeveloperActivityType.commitPushed)],
    contributions: ContributionSummary(
      dailyCounts: const {'2026-07-08': 1},
      fetchedAt: now,
    ),
  );
  final shell = find.byType(MainShell);
  final notice = find.byType(InAppAchievementNotice);
  final settingsToggle = find.byKey(
    const ValueKey('in-app-achievement-notices'),
  );
  final homeTab = find.byKey(const ValueKey('navigation-/'));
  final progressTab = find.byKey(const ValueKey('navigation-/progress'));
  final profileTab = find.byKey(const ValueKey('navigation-/profile'));
  final refresh = find.byTooltip('Refresh GitHub data');
  late IntegrationBloc integration;
  late IntelligenceBloc intelligence;
  int fetches() => provider.fetchActivityCalls;

  Future<void> waitUntil(bool Function() ready, String stage) async {
    for (var i = 0; i < 65; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Achievement notice fixture did not reach $stage');
  }

  Future<void> tap(Finder target) async {
    await Scrollable.ensureVisible(tester.element(target), alignment: .25);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> boot() async {
    await tester.pumpWidget(
      App(
        authService: _NoticeAuth(),
        developerProvider: provider,
        progressionStore: history,
        progressionClock: () => now,
      ),
    );
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    integration = tester.element(shell).read<IntegrationBloc>();
    intelligence = tester.element(shell).read<IntelligenceBloc>();
    await waitUntil(
      () =>
          integration.state.connection?.lastSyncedAt != null &&
          !integration.state.isBusy &&
          intelligence.state.accountId == account &&
          intelligence.state.progression.unlockedAt('first_contribution') !=
              null,
      'first complete sync and quiet baseline',
    );
    expect(notice, findsNothing);
  }

  Future<void> openSettings() async {
    await tap(profileTab);
    await tap(find.text('Settings'));
    await waitUntil(
      () =>
          settingsToggle.evaluate().isNotEmpty &&
          tester.widget<SwitchListTile>(settingsToggle).onChanged != null,
      'Settings preference is readable',
    );
  }

  void expectNoticePreferenceStatus(String status) {
    final semantics = tester.ensureSemantics();
    try {
      final announcement = find.bySemanticsLabel(status);
      expect(announcement, findsOneWidget);
      final node = tester.getSemantics(announcement);
      expect(node.flagsCollection.isLiveRegion, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    } finally {
      semantics.dispose();
    }
  }

  void addEvent(String id, DeveloperActivityType type) {
    provider.activities = [...provider.activities, event(id, type)];
  }

  bool unlocked(String id) =>
      intelligence.state.progression.unlockedAt(id) != null;

  Future<void> refreshAndObserve(String id) async {
    await tap(refresh);
    await waitUntil(() => !integration.state.isBusy && unlocked(id), id);
  }

  try {
    await boot();
    final baselineCalls = fetches();
    expect(baselineCalls, 1);
    await openSettings();
    expect(tester.widget<SwitchListTile>(settingsToggle).value, isFalse);
    expectNoticePreferenceStatus(
      'Achievement notices disabled on this device.',
    );
    expect(
      find.text('GitHub alerts and push notifications aren’t available.'),
      findsOneWidget,
    );
    await Scrollable.ensureVisible(tester.element(settingsToggle));
    final toggleFocus = Focus.of(
      tester.element(find.text('Achievement unlocked')),
    );
    toggleFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(toggleFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    if (preferenceWriteGate != null) {
      try {
        await waitUntil(
          () => preferenceWriteGate.attempts > 0,
          'local preference write pending',
        );
        expectNoticePreferenceStatus('Saving preference…');
        expect(toggleFocus.hasPrimaryFocus, isTrue);
        expect(tester.widget<SwitchListTile>(settingsToggle).value, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(preferenceWriteGate.attempts, 1);
        expect(fetches(), baselineCalls);
      } finally {
        preferenceWriteGate.release();
      }
    }
    await waitUntil(
      () => tester.widget<SwitchListTile>(settingsToggle).value,
      'opt-in accepted',
    );
    expect(toggleFocus.hasPrimaryFocus, isTrue);
    await prefs.reload();
    expect(prefs.getBool(AchievementNoticePreference.storageKey), isTrue);
    expectNoticePreferenceStatus('Achievement notices enabled on this device.');
    expect(fetches(), baselineCalls);
    await tap(homeTab);
    expect(find.byType(ProgressPage), findsNothing);

    final firstSave = Completer<bool>();
    history.finishingSave = firstSave;
    addEvent('pull-open', DeveloperActivityType.pullRequestOpened);
    await tap(refresh);
    await waitUntil(
      () => history.waiting,
      'first new badge pending disk write',
    );
    expect(notice, findsNothing);
    firstSave.complete(true);
    await waitUntil(
      () => notice.evaluate().isNotEmpty,
      'acknowledged foreground badge',
    );
    expect(find.text('Achievement unlocked: First PR'), findsOneWidget);
    expect(notice, findsOneWidget);
    await prefs.reload();
    expect(
      SharedPrefsProgressionStore(prefs)
          .load(account)
          .unlockedAt('first_pull_request'),
      isNotNull,
    );
    final dismiss = find.byKey(const ValueKey('dismiss-achievement-notice'));
    expect(tester.getSize(dismiss).height, greaterThanOrEqualTo(48));
    final oldDismiss = tester.widget<IconButton>(dismiss).onPressed!;
    final open = find.byKey(const ValueKey('open-achievement-progress'));
    expect(tester.getSize(open).height, greaterThanOrEqualTo(48));
    final beforeOpening = fetches();
    await tap(open);
    expect(find.byType(ProgressPage), findsOneWidget);
    expect(notice, findsNothing);
    expect(fetches(), beforeOpening);

    await refreshAndObserve('first_pull_request');
    expect(notice, findsNothing);
    expect(fetches(), baselineCalls + 2);

    for (var i = 0; i < 5; i++) {
      addEvent('review-$i', DeveloperActivityType.pullRequestReviewed);
    }
    await refreshAndObserve('trusted_reviewer');
    await waitUntil(() => notice.evaluate().isNotEmpty, 'new reviewer notice');
    expect(find.text('Achievement unlocked: Trusted Reviewer'), findsOneWidget);
    oldDismiss();
    await tester.pump();
    expect(find.text('Achievement unlocked: Trusted Reviewer'), findsOneWidget);
    await tap(dismiss);
    expect(notice, findsNothing);
    expect(fetches(), baselineCalls + 3);

    final backgroundSave = Completer<bool>();
    history.finishingSave = backgroundSave;
    addEvent('pull-merge', DeveloperActivityType.pullRequestMerged);
    await tap(refresh);
    await waitUntil(() => history.waiting, 'new award held before background');
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    backgroundSave.complete(true);
    // Queue a foreground return before advancing any frames. The previously
    // eligible recipient must still be invalidated across that boundary.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await waitUntil(
      () => unlocked('first_merge'),
      'background-crossing saved badge',
    );
    expect(notice, findsNothing);
    expect(fetches(), baselineCalls + 4);

    addEvent('issue-open', DeveloperActivityType.issueOpened);
    provider.failProfile = true;
    await refreshAndObserve('first_issue');
    expect(integration.state.failure, isA<RateLimited>());
    expect(notice, findsNothing);
    expect(fetches(), baselineCalls + 5);
    provider.failProfile = false;

    final rejectedSave = Completer<bool>();
    history.finishingSave = rejectedSave;
    addEvent('repo-create', DeveloperActivityType.repositoryCreated);
    await tap(refresh);
    await waitUntil(() => history.waiting, 'persistence failure fixture');
    rejectedSave.complete(false);
    await waitUntil(
      () => unlocked('first_repository'),
      'session retained progress',
    );
    expect(notice, findsNothing);
    await prefs.reload();
    expect(
      SharedPrefsProgressionStore(prefs)
          .load(account)
          .unlockedAt('first_repository'),
      isNull,
    );
    expect(fetches(), baselineCalls + 6);

    // Rebuilding the actual App restores the setting from platform
    // preferences. Data after a failed write can legitimately be rediscovered
    // but is still part of the new app's silent baseline.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    history = _ControlledHistory(SharedPrefsProgressionStore(prefs));
    await boot();
    await waitUntil(
      () => unlocked('first_repository'),
      'startup restores the received badge',
    );
    expect(notice, findsNothing);
    expect(fetches(), baselineCalls + 7);
    await openSettings();
    expect(tester.widget<SwitchListTile>(settingsToggle).value, isTrue);
    await tap(settingsToggle);
    await waitUntil(
      () => !tester.widget<SwitchListTile>(settingsToggle).value,
      'opt-out accepted',
    );
    await prefs.reload();
    expect(prefs.getBool(AchievementNoticePreference.storageKey), isFalse);
    expectNoticePreferenceStatus(
      'Achievement notices disabled on this device.',
    );
    await tap(progressTab);
    addEvent('release', DeveloperActivityType.releasePublished);
    await refreshAndObserve('release_engineer');
    expect(notice, findsNothing);

    // Reenabling a setting and re-deriving achievements during a confirmed
    // reset must not be mistaken for newly earned work.
    await openSettings();
    await tap(settingsToggle);
    await waitUntil(
      () => tester.widget<SwitchListTile>(settingsToggle).value,
      'second opt-in',
    );
    await tap(find.text('Reset progression history'));
    await tap(find.widgetWithText(FilledButton, 'Reset'));
    await waitUntil(
      () =>
          intelligence.state.resetStatus == ProgressionResetStatus.succeeded &&
          unlocked('release_engineer'),
      'existing badge rederived after reset',
    );
    expect(notice, findsNothing);
    expect(fetches(), baselineCalls + 8);
    expect(tester.takeException(), isNull);
  } finally {
    final gate = history.finishingSave;
    if (gate != null && !gate.isCompleted) gate.complete(false);
    if (binding.lifecycleState != AppLifecycleState.resumed) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
