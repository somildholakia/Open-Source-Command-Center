import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/firebase/firebase_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_lifecycle_cycle.dart';
import 'support/fake_developer_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'missing Firebase native setup does not emit an unhandled error',
    () async {
      final service = FirebaseService.instance;
      expect(await service.initialize(), isNull);
      expect(service.isInitialized, isFalse);
      expect(service.initializationError, isNotNull);
      // Late consumers still receive the original initialization error.
      await expectLater(
        service.appFuture,
        throwsA(same(service.initializationError)),
      );
    },
  );

  testWidgets(
    'unconfigured Firebase startup preserves a saved GitHub connection',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
      );

      await tester.pumpWidget(
        App(
          authService: AuthService(),
          developerProvider: provider,
          progressionStore: InMemoryProgressionStore(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(provider.disconnectCalls, 0);
      expect(find.text('Preview app (local demo)'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('local preview never loads or wipes an existing GitHub account', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final record = ProviderConnectionRecord.connected(
      providerId: 'github',
      account: const ConnectedAccount(
        providerId: 'github',
        username: 'private-user',
        avatarUrl: '',
        profileUrl: '',
      ),
    );
    final store = SharedPrefsConnectionStore(prefs);
    await store.save(record);
    final snapshots = LocalSnapshotStore(prefs);
    await snapshots.write(
      accountId: 'github:private-user',
      namespace: 'profile',
      schemaVersion: 1,
      payload: {'username': 'private-user'},
    );

    final provider = FakeDeveloperProvider(
      connected: true,
      profile: sampleProfile(username: 'private-user'),
    );
    await tester.pumpWidget(
      App(authService: AuthService(), developerProvider: provider),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    final preview = find.text('Preview app (local demo)');
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    final shell = tester.element(find.byType(MainShell));
    final integration = shell.read<IntegrationBloc>();
    expect(integration.state.phase, IntegrationPhase.preview);
    expect(find.text('LOCAL PREVIEW'), findsOneWidget);
    expect(find.text('Checking GitHub connection…'), findsNothing);

    for (final route in ['Activity', 'Contributions', 'Profile']) {
      await tester.tap(
        find
            .descendant(of: find.byType(MainShell), matching: find.text(route))
            .last,
      );
      await tester.pumpAndSettle();
      expect(find.text('GitHub is disabled in local preview.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Connect GitHub'), findsNothing);
    }

    await simulateForegroundReturn(tester);
    expect(provider.fetchProfileCalls, 0);

    // Simulate accidental requests from a stale widget without allowing the
    // production GitHub provider (or its persisted record) to be touched.
    integration
      ..add(const IntegrationStarted())
      ..add(const IntegrationConnectRequested())
      ..add(const IntegrationAuthorizationResumeRequested())
      ..add(const IntegrationCancelConnectRequested())
      ..add(const IntegrationDataRefreshRequested())
      ..add(const IntegrationForegroundResumeRequested())
      ..add(const IntegrationDisconnectRequested())
      ..add(const IntegrationResetRequested());
    await tester.pumpAndSettle();
    expect(integration.state.phase, IntegrationPhase.preview);
    expect(integration.state.connection, isNull);
    expect(provider.connectCalls, 0);
    expect(provider.disconnectCalls, 0);
    expect(provider.fetchProfileCalls, 0);
    expect(provider.cancelAuthorizationCalls, 0);
    expect(find.textContaining('private-user'), findsNothing);

    final signOut = find.text('Sign Out');
    await tester.ensureVisible(signOut);
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(find.text('Preview app (local demo)'), findsOneWidget);
    expect(integration.state.phase, IntegrationPhase.unknown);
    await simulateForegroundReturn(tester);
    expect(provider.fetchProfileCalls, 0);
    expect(store.load()?.account?.username, 'private-user');
    final saved = await snapshots.read(
      accountId: 'github:private-user',
      namespace: 'profile',
      schemaVersion: 1,
    );
    expect(saved?.payload['username'], 'private-user');
    expect(provider.disconnectCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
