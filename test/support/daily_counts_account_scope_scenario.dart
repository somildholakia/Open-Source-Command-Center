import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _CountsAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'daily-counts-fixture', displayName: 'Fixture');
}

/// Uses the real App and modal with synthetic provider/account data only.
Future<void> exerciseDailyCountsAccountScope(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-daily-counts';
  final fetched = DateTime(2026, 3, 18, 12);
  final snapshot = ContributionSummary(
    fetchedAt: fetched,
    dailyCounts: const {'2026-03-16': 37, '2026-03-17': 0},
  );
  await prefs.setString('contribution_display_period_v1', 'lastWeek');
  final connection = SharedPrefsConnectionStore(prefs);
  await connection.save(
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
    accountId: 'github:$username',
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(snapshot),
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    profile: sampleProfile(username: username),
    dataFailure: const NetworkUnavailable(),
  );
  final shell = find.byType(MainShell);
  final sheet = find.byKey(const ValueKey('daily-contribution-counts-sheet'));
  final open = find.byKey(const ValueKey('view-daily-counts'));
  final close = find.byTooltip('Close daily counts');
  Finder inSheet(Finder target) => find.descendant(of: sheet, matching: target);
  final oldRow = inSheet(
    find.byKey(const ValueKey('daily-contributions-2026-03-16')),
  );
  final oldCount = inSheet(find.text('37 contributions'));
  final savedCoverage = inSheet(
    find.text('2 of 3 dates reported on this page.'),
  );
  final newCoverage = inSheet(find.text('1 of 3 dates reported on this page.'));
  final reportedOnly = inSheet(
    find.widgetWithText(SwitchListTile, 'Reported dates only'),
  );
  final missingCount = inSheet(find.text('No data for this day'));
  final observedZero = inSheet(find.text('0 contributions'));
  final unavailable = inSheet(
    find.text('Calendar counts are no longer available.'),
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
    fail('Daily counts fixture did not reach $stage');
  }

  Future<void> tap(Finder finder) async {
    expect(finder, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(finder), alignment: .28);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> exhibitCount(Finder value) async {
    final scroll = inSheet(find.byType(Scrollable));
    await tester.scrollUntilVisible(value, 88, scrollable: scroll);
    await Scrollable.ensureVisible(tester.element(value), alignment: .35);
    await tester.pumpAndSettle();
    expect(tester.getRect(scroll).contains(tester.getCenter(value)), isTrue);
  }

  Future<void> toggleReportedOnly() async {
    final scroll = inSheet(find.byType(Scrollable));
    final position = tester.state<ScrollableState>(scroll).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tap(reportedOnly);
  }

  Future<void> expectLiveMode(String label) async {
    final result = inSheet(find.text(label));
    expect(result, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(result));
    await tester.pumpAndSettle();
    final data = tester.getSemantics(result).getSemanticsData();
    expect(data.label, label);
    expect(data.flagsCollection.isLiveRegion, isTrue);
  }

  Future<void> openSavedCounts({bool queueTwoOpens = false}) async {
    if (queueTwoOpens) {
      await Scrollable.ensureVisible(tester.element(open));
      await tester.pumpAndSettle();
      expect(open.hitTestable(), findsOneWidget);
      final openPressed = tester.widget<TextButton>(open).onPressed!;
      openPressed();
      openPressed();
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          const ValueKey('daily-contribution-counts-sheet'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
    } else {
      await tap(open);
    }
    expect(inSheet(find.text('Saved calendar')), findsOneWidget);
    expect(savedCoverage, findsOneWidget);
    final date = MaterialLocalizations.of(tester.element(sheet))
        .formatMediumDate;
    expect(
      inSheet(
        find.text(
          'Eligible dates: ${date(DateTime(2026, 3, 16))} to ${date(fetched)}',
        ),
      ),
      findsOneWidget,
    );
    expect(tester.widget<SwitchListTile>(reportedOnly).value, isFalse);
    await exhibitCount(oldCount);
  }

  final semantics = tester.ensureSemantics();
  try {
    await tester.pumpWidget(
      App(
        authService: _CountsAuth(),
        developerProvider: provider,
        progressionClock: () => fetched,
      ),
    );
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    final integration = tester.element(shell).read<IntegrationBloc>();
    await waitUntil(
      () => integration.state.isContributionSaved && !integration.state.isBusy,
      'saved calendar',
    );
    await tap(find.byKey(const ValueKey('navigation-/contributions')));
    // Set the display explicitly so the scenario is independent of native
    // preference reads from earlier installed scenarios.
    await tap(find.widgetWithText(ChoiceChip, 'This Week'));
    final before = requests();

    await tap(find.widgetWithText(ChoiceChip, 'Last 12 Months'));
    await tap(find.widgetWithText(TextButton, 'Oldest weeks'));
    final oldestMissing = find.descendant(
      of: find.byKey(const ValueKey('daily-contributions-2025-03-18')),
      matching: missingCount,
    );
    await tap(open);
    await exhibitCount(oldestMissing);
    await toggleReportedOnly();
    await expectLiveMode(
      'No reported dates on this page. Turn off Reported dates only to see all dates.',
    );
    expect(missingCount, findsNothing);
    await toggleReportedOnly();
    await exhibitCount(oldestMissing);
    await tap(close);
    await tap(find.widgetWithText(ChoiceChip, 'This Week'));
    expect(requests(), before);

    await openSavedCounts(queueTwoOpens: true);
    await exhibitCount(observedZero);
    await exhibitCount(missingCount);
    await toggleReportedOnly();
    expect(tester.widget<SwitchListTile>(reportedOnly).value, isTrue);
    expect(savedCoverage, findsOneWidget);
    await expectLiveMode('Showing 2 reported dates.');
    await exhibitCount(oldCount);
    await exhibitCount(observedZero);
    expect(missingCount, findsNothing);
    expect(requests(), before);
    await toggleReportedOnly();
    await expectLiveMode('Showing all dates on this page.');
    await exhibitCount(missingCount);
    await toggleReportedOnly();
    expect(tester.widget<SwitchListTile>(reportedOnly).value, isTrue);
    await tap(close);
    expect(sheet, findsNothing);
    expect(open, findsOneWidget);
    await openSavedCounts();
    final oldClose = tester
        .widget<IconButton>(
          find.ancestor(of: close, matching: find.byType(IconButton)),
        )
        .onPressed!;
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(open, findsOneWidget);
    await openSavedCounts();
    expect(oldClose, returnsNormally);
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    final reopenedScroll = tester
        .state<ScrollableState>(inSheet(find.byType(Scrollable)))
        .position;
    reopenedScroll.jumpTo(reopenedScroll.minScrollExtent);
    await tester.pumpAndSettle();
    expect(savedCoverage, findsOneWidget);
    expect(requests(), before);

    await toggleReportedOnly();
    expect(tester.widget<SwitchListTile>(reportedOnly).value, isTrue);

    // Model the asynchronous account lifecycle while this root modal is
    // still open; dismissing it first would not test the privacy issue.
    final holdDisconnect = Completer<void>();
    provider
      ..onDisconnect = (() => holdDisconnect.future)
      ..disconnectFailure = const CredentialRemovalFailed();
    integration.add(const IntegrationDisconnectRequested());
    await waitUntil(
      () => integration.state.isDisconnecting && provider.disconnectCalls == 1,
      'pending credential removal',
    );
    await tester.pumpAndSettle();
    final stagesWithStaleCount = <String>[
      if (oldCount.evaluate().isNotEmpty) 'pending disconnect',
    ];
    holdDisconnect.complete();
    await waitUntil(
      () => integration.state.needsDisconnectRetry,
      'failed removal requiring retry',
    );
    await tester.pumpAndSettle();
    if (oldCount.evaluate().isNotEmpty) {
      stagesWithStaleCount.add('cleanup retry required');
    }
    provider
      ..onDisconnect = null
      ..disconnectFailure = null;
    integration.add(const IntegrationDisconnectRequested());
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'confirmed disconnect',
    );
    await tester.pumpAndSettle();
    if (oldCount.evaluate().isNotEmpty) {
      stagesWithStaleCount.add('confirmed disconnect');
    }
    expect(stagesWithStaleCount, isEmpty);
    expect(oldRow, findsNothing);
    expect(reportedOnly, findsNothing);
    expect(savedCoverage, findsNothing);
    expect(newCoverage, findsNothing);
    expect(inSheet(find.text('Saved calendar')), findsNothing);
    expect(unavailable, findsOneWidget);
    expect(provider.disconnectCalls, 2);
    expect(provider.connectCalls, 0);
    expect(requests(), before);

    // Even reconnecting the same login must start with a fresh sheet. The
    // old route may not redisplay its dates or adopt the new snapshot.
    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        fetchedAt: fetched,
        dailyCounts: const {'2026-03-16': 61},
      );
    integration.add(const IntegrationConnectRequested());
    await waitUntil(
      () =>
          integration.state.isConnected &&
          !integration.state.isBusy &&
          integration.state.contributions?.dailyCounts['2026-03-16'] == 61,
      'new synthetic connection',
    );
    await tester.pumpAndSettle();
    final newCount = inSheet(find.text('61 contributions'));
    expect(unavailable, findsOneWidget);
    expect(oldRow, findsNothing);
    expect(reportedOnly, findsNothing);
    expect(savedCoverage, findsNothing);
    expect(newCoverage, findsNothing);
    expect(oldCount, findsNothing);
    expect(newCount, findsNothing);
    final after = requests();
    expect(after, [for (final count in before) count + 1]);
    expect(provider.connectCalls, 1);
    await tap(close);
    expect(sheet, findsNothing);
    expect(find.text('Contributions'), findsWidgets);
    await tap(open);
    expect(inSheet(find.text('Synced calendar')), findsOneWidget);
    expect(newCoverage, findsOneWidget);
    expect(tester.widget<SwitchListTile>(reportedOnly).value, isFalse);
    await exhibitCount(newCount);
    expect(oldCount, findsNothing);
    expect(unavailable, findsNothing);
    await tap(close);
    expect(requests(), after);
    expect(tester.takeException(), isNull);
  } finally {
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
