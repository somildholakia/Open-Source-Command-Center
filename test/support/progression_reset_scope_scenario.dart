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
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _ResetScopeAuth extends AuthService {
  final finishingSignOut = Completer<void>();

  @override
  Future<void> signOut() async {
    await finishingSignOut.future;
    throw StateError('Synthetic sign-out remained signed in');
  }

  @override
  UserModel get currentUser =>
      const UserModel(uid: 'reset-scope-fixture', displayName: 'Fixture');
}

class _ResetHistory extends SharedPrefsProgressionStore {
  _ResetHistory(super.prefs);

  final clears = <String>[];

  @override
  Future<void> clear(String accountId) async {
    clears.add(accountId);
    await super.clear(accountId);
  }
}

/// Uses the real Settings dialog with synthetic account history and provider.
Future<void> exerciseProgressionResetScope(WidgetTester tester) async {
  const username = 'fixture-reset-scope';
  const accountId = 'github:$username';
  const historicalQuest = 'daily_commit@daily:2020-01-01';
  final now = DateTime(2026, 3, 18, 12);
  final prefs = await SharedPreferences.getInstance();
  final history = _ResetHistory(prefs);
  await history.save(
    accountId,
    ProgressionRecord.empty.withQuestCompleted(historicalQuest),
  );
  final connection = SharedPrefsConnectionStore(prefs);
  const account = ConnectedAccount(
    providerId: 'github',
    username: username,
    avatarUrl: '',
    profileUrl: '',
  );
  await connection.save(
    ProviderConnectionRecord.connected(providerId: 'github', account: account),
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    profile: DeveloperProfile(
      id: 'fixture',
      username: username,
      displayName: 'Fixture',
      avatarUrl: '',
      profileUrl: '',
      bio: '',
      publicRepositoryCount: 0,
      followersCount: 0,
      followingCount: 0,
      createdAt: now,
    ),
    contributions: ContributionSummary(
      fetchedAt: now,
      dailyCounts: const {'2026-03-18': 1},
    ),
  );
  final shell = find.byType(MainShell);
  final reset = find.widgetWithText(
    OutlinedButton,
    'Reset progression history',
  );
  final dialog = find.byType(AlertDialog);
  Finder inDialog(Finder target) =>
      find.descendant(of: dialog, matching: target);
  final confirm = inDialog(find.widgetWithText(FilledButton, 'Reset'));
  final cancel = inDialog(find.widgetWithText(TextButton, 'Cancel'));
  final close = inDialog(find.widgetWithText(TextButton, 'Close'));
  final disconnectedAction = find.text(
    'This progression reset confirmation is no longer valid.',
  );
  final gate = Completer<void>();
  final authService = _ResetScopeAuth();

  Future<void> waitUntil(bool Function() ready, String stage) async {
    for (var i = 0; i < 65; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Progression reset fixture did not reach $stage');
  }

  Future<void> tap(Finder finder) async {
    expect(finder, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(finder), alignment: .37);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  try {
    await tester.pumpWidget(
      App(
        authService: authService,
        developerProvider: provider,
        progressionStore: history,
        progressionClock: () => now,
      ),
    );
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    final integration = tester.element(shell).read<IntegrationBloc>();
    final progress = tester.element(shell).read<IntelligenceBloc>();
    final auth = tester.element(shell).read<AuthBloc>();
    await waitUntil(
      () =>
          progress.state.hasData &&
          progress.state.accountId == accountId &&
          !integration.state.isBusy,
      'loaded progression',
    );
    expect(
      progress.state.progression.isQuestCompleted(historicalQuest),
      isTrue,
    );
    await tap(find.byKey(const ValueKey('navigation-/profile')));
    await tap(find.text('Settings'));
    await Scrollable.ensureVisible(tester.element(reset), alignment: .37);
    await tester.pumpAndSettle();
    expect(reset.hitTestable(), findsOneWidget);
    final openReset = tester.widget<OutlinedButton>(reset).onPressed!;
    openReset();
    openReset();
    await tester.pumpAndSettle();
    expect(
      find.text('Reset progression history?', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<TextButton>(),
      same(tester.widget<TextButton>(cancel)),
      reason: 'The safe action receives initial keyboard focus.',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(history.clears, isEmpty);

    await tap(reset);
    final duringSignOut = tester.widget<FilledButton>(confirm).onPressed!;
    auth.add(const AuthSignOutRequested());
    await waitUntil(() => auth.state is AuthSigningOut, 'pending app sign-out');
    await tester.pumpAndSettle();
    expect(confirm, findsNothing);
    duringSignOut();
    await tester.pumpAndSettle();
    expect(history.clears, isEmpty);
    authService.finishingSignOut.complete();
    await waitUntil(
      () => auth.state is AuthSignOutFailed,
      'failed synthetic sign-out',
    );
    expect(disconnectedAction, findsOneWidget);
    expect(confirm, findsNothing);
    expect(history.clears, isEmpty);
    await tap(close);
    expect(find.text('Retry sign-out').hitTestable(), findsOneWidget);
    await tap(find.widgetWithText(TextButton, 'Dismiss'));
    expect(find.text('Retry sign-out'), findsNothing);

    await tap(reset);
    final obsoleteTap = tester.widget<FilledButton>(confirm).onPressed!;
    provider
      ..onDisconnect = (() => gate.future)
      ..disconnectFailure = const CredentialRemovalFailed();
    integration.add(const IntegrationDisconnectRequested());
    await waitUntil(
      () => integration.state.isDisconnecting && provider.disconnectCalls == 1,
      'pending credential removal',
    );
    await tester.pumpAndSettle();
    expect(progress.state.accountId, accountId);
    expect(confirm, findsNothing);
    obsoleteTap();
    await tester.pumpAndSettle();
    expect(history.clears, isEmpty);
    expect(history.load(accountId).isQuestCompleted(historicalQuest), isTrue);
    expect(disconnectedAction, findsOneWidget);
    expect(confirm, findsNothing);

    gate.complete();
    await waitUntil(
      () => integration.state.needsDisconnectRetry,
      'failed synthetic credential removal',
    );
    expect(provider.connected, isTrue);
    expect(history.clears, isEmpty);
    expect(history.load(accountId).isQuestCompleted(historicalQuest), isTrue);
    await tap(close);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Progression history cleared.'), findsNothing);
    expect(tester.widget<OutlinedButton>(reset).onPressed, isNull);
    expect(provider.fetchContributionsCalls, 1);
    expect(tester.takeException(), isNull);
  } finally {
    if (!gate.isCompleted) gate.complete();
    if (!authService.finishingSignOut.isCompleted) {
      authService.finishingSignOut.complete();
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
