import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/integrations/presentation/widgets/github_connection_card.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _ScopeAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'disconnect-scope-fixture', displayName: 'Fixture');
}

/// Drives the real Profile confirmation with fake provider credentials only.
Future<void> exerciseDisconnectConfirmationScope(WidgetTester tester) async {
  const first = 'fixture-first';
  const second = 'fixture-second';
  final prefs = await SharedPreferences.getInstance();
  final connection = SharedPrefsConnectionStore(prefs);
  await connection.save(
    ProviderConnectionRecord.connected(
      providerId: 'github',
      account: const ConnectedAccount(
        providerId: 'github',
        username: first,
        avatarUrl: '',
        profileUrl: '',
      ),
    ),
  );
  DeveloperProfile accountProfile(String username) => DeveloperProfile(
    id: username,
    username: username,
    displayName: 'Fixture',
    avatarUrl: '',
    profileUrl: '',
    bio: '',
    publicRepositoryCount: 0,
    followersCount: 0,
    followingCount: 0,
    createdAt: DateTime(2020),
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    profile: accountProfile(first),
    dataFailure: const NetworkUnavailable(),
  );
  final shell = find.byType(MainShell);
  final card = find.byType(GithubConnectionCard);
  final open = find.descendant(
    of: card,
    matching: find.widgetWithText(TextButton, 'Disconnect'),
  );
  final dialog = find.byType(AlertDialog);
  final confirm = find.descendant(
    of: dialog,
    matching: find.widgetWithText(FilledButton, 'Disconnect'),
  );
  final cancel = find.descendant(
    of: dialog,
    matching: find.widgetWithText(TextButton, 'Cancel'),
  );
  final close = find.descendant(
    of: dialog,
    matching: find.widgetWithText(TextButton, 'Close'),
  );

  Future<void> waitUntil(bool Function() ready, String stage) async {
    for (var i = 0; i < 65; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Disconnect confirmation fixture did not reach $stage');
  }

  Future<void> tap(Finder finder) async {
    expect(finder, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(finder), alignment: .38);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  try {
    await tester.pumpWidget(
      App(authService: _ScopeAuth(), developerProvider: provider),
    );
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    final integration = tester.element(shell).read<IntegrationBloc>();
    await waitUntil(
      () => integration.state.isConnected && !integration.state.isBusy,
      'initial offline account',
    );
    await tap(find.byKey(const ValueKey('navigation-/profile')));
    expect(find.text('@$first'), findsOneWidget);
    await Scrollable.ensureVisible(tester.element(open), alignment: .38);
    await tester.pumpAndSettle();
    final queuedOpen = tester.widget<TextButton>(open).onPressed!;
    await tester.tap(open);
    queuedOpen();
    await tester.pumpAndSettle();
    expect(
      find.text('Disconnect GitHub?', skipOffstage: false),
      findsOneWidget,
      reason: 'Rapid activations must not stack destructive confirmations.',
    );
    await tap(cancel);
    expect(dialog, findsNothing);
    expect(provider.disconnectCalls, 0);

    await tap(open);
    final oldConfirm = tester.widget<FilledButton>(confirm).onPressed!;
    final obsoleteCommand = IntegrationDisconnectRequested(
      confirmation: integration.disconnectConfirmationFor(
        integration.state.connection!.account,
      )!,
    );
    // A provider lifecycle transition can settle while a root modal is up.
    integration.add(const IntegrationDisconnectRequested());
    await waitUntil(
      () =>
          integration.state.phase == IntegrationPhase.disconnected &&
          provider.disconnectCalls == 1,
      'prior synthetic account detached',
    );
    provider.profile = accountProfile(second);
    integration.add(const IntegrationConnectRequested());
    await waitUntil(
      () =>
          integration.state.isConnected &&
          !integration.state.isBusy &&
          integration.state.connection?.account?.username == second,
      'replacement synthetic provider account',
    );
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);

    // Exercise both an already-queued UI activation and a command that
    // was already constructed before the connection changed.
    expect(confirm, findsNothing);
    oldConfirm();
    integration.add(obsoleteCommand);
    await tester.pumpAndSettle();
    expect(provider.disconnectCalls, 1);
    expect(integration.state.connection?.account?.username, second);
    expect(integration.state.isConnected, isTrue);
    await prefs.reload();
    expect(connection.load()?.account?.username, second);
    expect(
      find.text('This disconnect confirmation is no longer valid.'),
      findsOneWidget,
    );
    expect(find.text('@$first'), findsNothing);
    expect(confirm, findsNothing);
    await tap(close);
    expect(dialog, findsNothing);
    expect(find.text('@$second'), findsOneWidget);

    // Restoring a saved session also expires the earlier confirmation,
    // even when it reconstructs an equal account record.
    await tap(open);
    final restoringAccount = integration.state.connection!.account;
    final beforeRestore = integration.disconnectConfirmationFor(
      restoringAccount,
    )!;
    integration.add(const IntegrationStarted());
    await waitUntil(
      () =>
          provider.fetchContributionsCalls == 3 &&
          integration.state.isConnected &&
          !integration.state.isBusy,
      'same provider record restored',
    );
    await tester.pumpAndSettle();
    expect(integration.state.connection?.account, restoringAccount);
    expect(confirm, findsNothing);
    integration.add(
      IntegrationDisconnectRequested(confirmation: beforeRestore),
    );
    await tester.pumpAndSettle();
    expect(provider.disconnectCalls, 1);
    await tap(close);

    // A new confirmation is still usable for the correct account.
    await tap(open);
    expect(find.textContaining('Remove access for @$second'), findsOneWidget);
    integration.add(const IntegrationDataRefreshRequested());
    await waitUntil(
      () => provider.fetchContributionsCalls == 4 && !integration.state.isBusy,
      'refresh while confirming the same connection',
    );
    await tap(confirm);
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'newly confirmed account detached',
    );
    expect(provider.disconnectCalls, 2);
    expect(provider.connectCalls, 1);
    expect(find.text('Profile'), findsWidgets);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
