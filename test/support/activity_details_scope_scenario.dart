import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_details_sheet.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/auth/presentation/bloc/auth.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activity_feed_test_helpers.dart';
import 'clipboard_test_helpers.dart';
import 'fake_developer_provider.dart';

class _ActivityDetailsAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'activity-detail-app-fixture',
    displayName: 'Activity fixture',
  );

  @override
  Future<void> signOut() async {
    await signOutGate.future;
    throw StateError('Synthetic sign-out failure');
  }

  final signOutGate = Completer<void>();
}

Future<void> exerciseActivityDetailsScope(
  WidgetTester tester, {
  VoidCallback? finishFirstClipboardWrite,
}) async {
  final semantics = tester.ensureSemantics();
  const username = 'fixture-activity-scope';
  const accountId = 'github:$username';
  const title = 'Original saved event for the account fixture';
  const refreshed = 'Refreshed event in the same authorized feed';
  const reconnected = 'New event after reconnecting the same GitHub account';
  final authService = _ActivityDetailsAuth();
  final disconnectGate = Completer<void>();
  final refreshGate = Completer<void>();
  final prefs = await SharedPreferences.getInstance();
  final stored = SharedPrefsConnectionStore(prefs);
  final cache = LocalSnapshotStore(prefs);
  DeveloperActivity event(
    String label,
    String reference, {
    bool reported = true,
  }) => DeveloperActivity(
    id: 'synthetic-reused-id',
    type: DeveloperActivityType.pullRequestReviewed,
    repository: '$username/fixture-repo',
    title: label,
    identifier: reference,
    timestamp: DateTime(2026, 3, 18, 12),
    timestampReported: reported,
  );
  final first = event(title, '#101', reported: false);
  await stored.save(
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
    accountId: accountId,
    namespace: 'activity',
    payload: {
      'items': ProviderSnapshotCodec.encodeActivities([first]),
    },
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    profile: sampleProfile(username: username),
    activities: [first],
  )..onFetch = (() => refreshGate.future);
  final shell = find.byType(MainShell);
  final sheet = find.byKey(const ValueKey('activity-details-sheet'));
  Finder inside(Finder target) => find.descendant(of: sheet, matching: target);
  final unavailable = inside(
    find.text('This event is no longer available in this feed.'),
  );

  Future<void> waitUntil(bool Function() ready, String stage) async {
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Activity details fixture did not reach $stage');
  }

  Future<void> settleFrames() async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<FocusNode?> open(String label, {bool keyboard = false}) async {
    final target = find.text(label);
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        200,
        scrollable: activityFeedScrollable(),
      );
    } else {
      await tester.ensureVisible(target);
    }
    await settleFrames();
    final action = find.byTooltip('View activity details');
    await tester.ensureVisible(action);
    await settleFrames();
    expect(action.hitTestable(), findsOneWidget);
    FocusNode? opener;
    if (keyboard) {
      final icon = find.descendant(
        of: action,
        matching: find.byIcon(Icons.info_outline_rounded),
      );
      opener = Focus.of(tester.element(icon));
      opener.requestFocus();
      await settleFrames();
      expect(opener.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    } else {
      await tester.tap(action);
    }
    await settleFrames();
    expect(inside(find.text(label)), findsOneWidget);
    return opener;
  }

  Future<void> copyReference(
    String expected, {
    VoidCallback? finishWrite,
  }) async {
    final button = inside(find.widgetWithText(TextButton, 'Copy reference'));
    await tester.ensureVisible(button);
    await settleFrames();
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    await tester.tap(button);
    if (finishWrite != null) {
      try {
        await settleFrames();
        expect(tester.widget<TextButton>(button).onPressed, isNull);
        const copying = 'Copying reference…';
        final pending = inside(find.text(copying));
        expect(pending, findsOneWidget);
        await tester.ensureVisible(pending);
        await settleFrames();
        final status = tester.getSemantics(pending).getSemanticsData();
        expect(status.label, copying);
        expect(status.flagsCollection.isLiveRegion, isTrue);
      } finally {
        finishWrite();
      }
    }
    await expectClipboardText(tester, expected);
    await settleFrames();
    expect(inside(find.text('Copying reference…')), findsNothing);
    final copied = inside(find.text('Reference copied.'));
    await tester.ensureVisible(copied);
    await settleFrames();
    expect(
      tester
          .getSemantics(copied)
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
  }

  Future<void> close() async {
    await tester.tap(inside(find.byTooltip('Close activity details')));
    await settleFrames();
    expect(sheet, findsNothing);
  }

  try {
    await tester.pumpWidget(
      App(authService: authService, developerProvider: provider),
    );
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    final ctx = tester.element(shell);
    final auth = ctx.read<AuthBloc>();
    final github = ctx.read<IntegrationBloc>();
    await waitUntil(
      () => github.state.isActivitySaved && github.state.activities.length == 1,
      'saved activity',
    );
    await tester.tap(find.byKey(const ValueKey('navigation-/activity')));
    await settleFrames();
    final beforeOpen = provider.fetchActivityCalls;
    final opener = (await open(title, keyboard: true))!;
    final oldClose = tester
        .widget<IconButton>(
          inside(
            find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton &&
                  widget.tooltip == 'Close activity details',
            ),
          ),
        )
        .onPressed!;
    await close();
    expect(opener.hasPrimaryFocus, isTrue);
    expect(provider.fetchActivityCalls, beforeOpen);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settleFrames();
    expect(inside(find.text(title)), findsOneWidget);
    oldClose();
    await settleFrames();
    expect(inside(find.text(title)), findsOneWidget);
    expect(provider.fetchActivityCalls, beforeOpen);
    expect(inside(find.text('Saved activity')), findsOneWidget);
    expect(inside(find.text('#101')), findsOneWidget);
    expect(inside(find.text('Date and time (local)')), findsOneWidget);
    final missingTimeHelp = inside(
      find.text(
        'Refresh Activity to check whether GitHub reports the original time.',
      ),
    );
    expect(missingTimeHelp, findsOneWidget);
    await copyReference(
      '$username/fixture-repo#101',
      finishWrite: finishFirstClipboardWrite,
    );
    expect(provider.fetchActivityCalls, beforeOpen);

    provider.activities = [event(refreshed, '#102')];
    refreshGate.complete();
    await waitUntil(
      () => github.state.activities.any((e) => e.title == refreshed),
      'acknowledged refresh',
    );
    expect(inside(find.text(refreshed)), findsOneWidget);
    expect(inside(find.text('Synced activity')), findsOneWidget);
    expect(missingTimeHelp, findsNothing);
    expect(inside(find.text(title)), findsNothing);
    expect(inside(find.text('Reference copied.')), findsNothing);
    await copyReference('$username/fixture-repo#102');
    final staleCopy = tester
        .widget<ActivityDetailsSheet>(find.byType(ActivityDetailsSheet))
        .onCopyReference!;

    auth.add(const AuthSignOutRequested());
    await waitUntil(() => auth.state is AuthSigningOut, 'pending sign-out');
    expect(github.state.activities.single.title, refreshed);
    expect(unavailable, findsOneWidget);
    expect(inside(find.text(refreshed)), findsNothing);
    expect(inside(find.text('#102')), findsNothing);
    expect(inside(find.text('Copy reference')), findsNothing);
    expect(await staleCopy(), isFalse);
    await expectClipboardText(tester, '$username/fixture-repo#102');
    expect(inside(find.text('Date and time (local)')), findsNothing);
    expect(
      find.byTooltip('View activity details', skipOffstage: false),
      findsNothing,
    );
    authService.signOutGate.complete();
    await waitUntil(() => auth.state is AuthSignOutFailed, 'failed sign-out');
    expect(unavailable, findsOneWidget);
    auth.add(const AuthCheckRequested());
    await waitUntil(() => auth.state is AuthAuthenticated, 'same app account');
    expect(unavailable, findsOneWidget);
    expect(inside(find.text(refreshed)), findsNothing);
    await close();
    await tester.tap(find.widgetWithText(TextButton, 'Dismiss'));
    await settleFrames();
    await open(refreshed);

    provider.onDisconnect = () => disconnectGate.future;
    github.add(const IntegrationDisconnectRequested());
    await waitUntil(() => github.state.isDisconnecting, 'GitHub removal');
    expect(unavailable, findsOneWidget);
    disconnectGate.complete();
    await waitUntil(() => !github.state.isConnected, 'GitHub disconnected');
    provider.activities = [event(reconnected, '#103')];
    github.add(const IntegrationConnectRequested());
    await waitUntil(
      () =>
          github.state.connection?.account?.username == username &&
          github.state.activities.any((e) => e.title == reconnected) &&
          !github.state.isBusy,
      'same GitHub account reconnected',
    );
    expect(unavailable, findsOneWidget);
    expect(inside(find.text(refreshed)), findsNothing);
    expect(inside(find.text(reconnected)), findsNothing);
    expect(inside(find.text('#103')), findsNothing);
    await close();
    final fetches = provider.fetchActivityCalls;
    await open(reconnected);
    expect(inside(find.text('#103')), findsOneWidget);
    await copyReference('$username/fixture-repo#103');
    expect(await staleCopy(), isFalse);
    await expectClipboardText(tester, '$username/fixture-repo#103');
    expect(provider.fetchActivityCalls, fetches);
    expect(tester.takeException(), isNull);
    await close();
  } finally {
    semantics.dispose();
    if (!disconnectGate.isCompleted) disconnectGate.complete();
    if (!refreshGate.isCompleted) refreshGate.complete();
    if (!authService.signOutGate.isCompleted) {
      authService.signOutGate.complete();
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await settleFrames();
    await cache.clearAccount(accountId);
    await stored.clear();
  }
}
