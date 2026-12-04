import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mocktail/mocktail.dart';
import 'package:go_router/go_router.dart';
import 'package:opensource_command_center/core/theme/app_theme.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/auth/presentation/bloc/auth.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/features/profile/presentation/pages/profile_page.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_empty_state.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_header.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_loading_state.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_stats_row.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_sign_out_button.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_section_card.dart';
import 'package:opensource_command_center/features/progress/presentation/widgets/progress_achievement_card.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';

import '../../../../support/fake_developer_provider.dart';
import '../../../../support/in_memory_connection_store.dart';

class MockAuthService extends Mock implements AuthService {}

class MockAuthBloc extends Mock implements AuthBloc {}

/// Pumps [ProfilePage] inside a real [GoRouter] so sign-out navigation
/// (`context.go('/login')`) resolves exactly like it does in the app.
///
/// Profile now also renders the GitHub connection card, so a real
/// [IntegrationBloc] (fake provider, in-memory store) is provided too.
GoRouter _testRouter(
  AuthBloc bloc, {
  FakeDeveloperProvider? integrationProvider,
  InMemoryConnectionStore? connectionStore,
}) => GoRouter(
  initialLocation: '/profile',
  routes: [
    GoRoute(
      path: '/profile',
      builder: (_, _) => MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: bloc),
          BlocProvider<IntegrationBloc>(
            create: (_) {
              final integrationBloc = IntegrationBloc(
                provider: integrationProvider ?? FakeDeveloperProvider(),
                storeFactory: () async =>
                    connectionStore ?? InMemoryConnectionStore(),
              );
              integrationBloc.add(const IntegrationStarted());
              return integrationBloc;
            },
          ),
          BlocProvider<IntelligenceBloc>(
            create: (_) => IntelligenceBloc(InMemoryProgressionStore()),
          ),
        ],
        child: const ProfilePage(),
      ),
    ),
    GoRoute(
      path: '/login',
      builder: (_, _) => const Scaffold(body: Center(child: Text('Login'))),
    ),
  ],
);

void main() {
  late MockAuthService mockAuthService;
  late MockAuthBloc mockAuthBloc;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockAuthService = MockAuthService();
    mockAuthBloc = MockAuthBloc();
  });

  group('ProfilePage', () {
    testWidgets('renders ProfileLoadingState when AuthLoading', (
      WidgetTester tester,
    ) async {
      when(() => mockAuthBloc.state).thenReturn(const AuthLoading());
      when(() => mockAuthBloc.stream).thenAnswer((_) => const Stream.empty());
      when(() => mockAuthBloc.isClosed).thenReturn(false);

      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(mockAuthBloc),
        ),
      );

      expect(find.byType(ProfileLoadingState), findsOneWidget);
    });

    testWidgets('renders ProfileHeader with user data when authenticated', (
      WidgetTester tester,
    ) async {
      // Need to handle image loading for tests.
      await tester.runAsync(() async {
        // Run as async to allow image loading attempts to not interfere.
      });

      final testUser = UserModel(
        uid: 'test_uid',
        email: 'tester@example.com',
        displayName: 'Code Master',
        createdAt: DateTime(2026, 1, 1),
      );
      when(() => mockAuthService.currentUser).thenReturn(testUser);

      final authBloc = AuthBloc(authService: mockAuthService);
      authBloc.add(const AuthCheckRequested());
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(authBloc),
        ),
      );

      // Wait for the async AuthCheckRequested completion to reach AuthAuthenticated.
      await tester.pumpAndSettle();

      expect(find.text('Code Master'), findsOneWidget);
      expect(find.text('tester@example.com'), findsOneWidget);
      expect(find.text('Member since 01/2026'), findsOneWidget);
      expect(find.byType(ProfileHeader), findsOneWidget);
      expect(find.byType(ProfileStatsRow), findsOneWidget);

      authBloc.close();
    });

    testWidgets('renders ProfileEmptyState when unauthenticated', (
      WidgetTester tester,
    ) async {
      when(() => mockAuthService.currentUser).thenReturn(null);

      final authBloc = AuthBloc(authService: mockAuthService);
      authBloc.add(const AuthCheckRequested());
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(authBloc),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Profile Data'), findsOneWidget);
      expect(find.byType(ProfileEmptyState), findsOneWidget);

      authBloc.close();
    });

    testWidgets('dispatches AuthSignOutRequested on sign out tap', (
      WidgetTester tester,
    ) async {
      final testUser = UserModel(
        uid: 'test_uid',
        email: 'tester@example.com',
        displayName: 'Code Master',
      );

      when(() => mockAuthService.currentUser).thenReturn(testUser);
      when(() => mockAuthService.signOut()).thenAnswer((_) async {});

      final authBloc = AuthBloc(authService: mockAuthService);
      authBloc.add(const AuthCheckRequested());
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(authBloc),
        ),
      );
      await tester.pumpAndSettle();

      final signOutButton = find.byType(ProfileSignOutButton);
      await tester.ensureVisible(signOutButton);
      await tester.pumpAndSettle();

      await tester.tap(signOutButton);
      await tester.pump();
      // The app root owns navigation; this isolated Profile verifies its
      // action and rendering once the underlying session has ended.
      await tester.pumpAndSettle();

      verify(() => mockAuthService.signOut()).called(1);
      expect(authBloc.state, isA<AuthUnauthenticated>());
      expect(find.byType(ProfileEmptyState), findsOneWidget);

      authBloc.close();
    });
  });

  group('ProfilePage GitHub connection card', () {
    UserModel buildUser() => UserModel(
      uid: 'test_uid',
      email: 'tester@example.com',
      displayName: 'Code Master',
    );

    testWidgets('shows a real connect CTA when no GitHub account is linked', (
      WidgetTester tester,
    ) async {
      when(() => mockAuthService.currentUser).thenReturn(buildUser());

      final authBloc = AuthBloc(authService: mockAuthService);
      authBloc.add(const AuthCheckRequested());
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(authBloc),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('GitHub'), findsOneWidget);
      expect(find.text('Not connected'), findsOneWidget);
      expect(find.text('Connect GitHub'), findsOneWidget);
      expect(find.text('Share GitHub profile'), findsNothing);

      authBloc.close();
    });

    testWidgets('shows the connected GitHub account and disconnect action', (
      WidgetTester tester,
    ) async {
      when(() => mockAuthService.currentUser).thenReturn(buildUser());

      final provider = FakeDeveloperProvider(connected: true);
      final store = InMemoryConnectionStore(
        ProviderConnectionRecord.connected(
          providerId: 'github',
          account: const ConnectedAccount(
            providerId: 'github',
            username: 'octocat',
            avatarUrl: '',
            profileUrl: '',
          ),
        ),
      );

      final authBloc = AuthBloc(authService: mockAuthService);
      authBloc.add(const AuthCheckRequested());
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(
            authBloc,
            integrationProvider: provider,
            connectionStore: store,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('@octocat'), findsOneWidget);
      expect(find.text('GitHub data synced'), findsOneWidget);

      // Disconnect is confirm-gated, then clears through the provider.
      await tester.ensureVisible(find.text('Disconnect'));
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      expect(find.text('Disconnect GitHub?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
      await tester.pumpAndSettle();

      expect(provider.disconnectCalls, 1);
      expect(find.text('Not connected'), findsOneWidget);

      authBloc.close();
    });

    testWidgets(
      'previews only a canonical public link at 200%, retries clipboard failure, and invalidates on disconnect',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        when(() => mockAuthService.currentUser).thenReturn(buildUser());
        final authBloc = AuthBloc(authService: mockAuthService);
        addTearDown(authBloc.close);
        authBloc.add(const AuthCheckRequested());
        final provider = FakeDeveloperProvider(connected: true);
        final remove = Completer<void>();
        provider.onDisconnect = () => remove.future;
        addTearDown(() {
          if (!remove.isCompleted) remove.complete();
        });
        const login = 'this-is-a-long-fixture-github-login-123';
        final store = InMemoryConnectionStore(
          ProviderConnectionRecord.connected(
            providerId: 'github',
            account: const ConnectedAccount(
              providerId: 'github',
              username: login,
              avatarUrl: '',
              profileUrl: 'https://example.invalid/another-link?private=value',
            ),
          ),
        );
        String? clipboard;
        var failed = true;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            if (failed) throw PlatformException(code: 'unavailable');
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await tester.pumpWidget(
          MaterialApp.router(
            theme: AppTheme.darkTheme,
            routerConfig: _testRouter(
              authBloc,
              integrationProvider: provider,
              connectionStore: store,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final share = find.widgetWithText(
          OutlinedButton,
          'Share GitHub profile',
        );
        await tester.ensureVisible(share);
        await tester.pumpAndSettle();
        expect(share.hitTestable(), findsOneWidget);
        final bloc = tester.element(share).read<IntegrationBloc>();
        await tester.tap(share);
        await tester.pumpAndSettle();
        final preview = find.byType(SelectableText);
        expect(
          tester.widget<SelectableText>(preview).data,
          'https://github.com/$login',
        );
        expect(clipboard, isNull);
        final copy = find.widgetWithText(FilledButton, 'Copy public link');
        expect(copy.hitTestable(), findsOneWidget);
        expect(tester.getSize(copy).height, greaterThanOrEqualTo(48));
        await tester.tap(copy);
        await tester.pumpAndSettle();
        expect(
          find.text('Could not copy. Select the link to copy it.'),
          findsOneWidget,
        );
        expect(clipboard, isNull);
        failed = false;
        await tester.tap(copy);
        await tester.pumpAndSettle();
        expect(clipboard, 'https://github.com/$login');
        expect(find.text('Public GitHub link copied.'), findsOneWidget);
        expect(tester.takeException(), isNull);

        final previousCopyAction = tester.widget<FilledButton>(copy).onPressed;
        clipboard = 'unchanged after disconnect';
        bloc.add(const IntegrationDisconnectRequested());
        await tester.pumpAndSettle();
        expect(bloc.state.isDisconnecting, isTrue);
        expect(
          find.text('This public GitHub link is no longer available.'),
          findsOneWidget,
        );
        expect(preview, findsNothing);
        expect(copy, findsNothing);
        // An earlier frame's callback cannot write after invalidation.
        previousCopyAction?.call();
        await tester.pump();
        expect(clipboard, 'unchanged after disconnect');
        remove.complete();
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Close'));
        await tester.pumpAndSettle();
        expect(share, findsNothing);
      },
    );

    testWidgets('does not infer a public link from a malformed account login', (
      tester,
    ) async {
      when(() => mockAuthService.currentUser).thenReturn(buildUser());
      final authBloc = AuthBloc(authService: mockAuthService);
      addTearDown(authBloc.close);
      authBloc.add(const AuthCheckRequested());
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: _testRouter(
            authBloc,
            integrationProvider: FakeDeveloperProvider(connected: true),
            connectionStore: InMemoryConnectionStore(
              ProviderConnectionRecord.connected(
                providerId: 'github',
                account: const ConnectedAccount(
                  providerId: 'github',
                  username: 'fixture/user',
                  avatarUrl: '',
                  profileUrl: 'https://github.com/octocat',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Share GitHub profile'), findsNothing);
    });
  });

  testWidgets(
    'only loaded achievements are actionable and an open dialog hides stale account data at 200%',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      when(() => mockAuthService.currentUser).thenReturn(
        const UserModel(uid: 'achievement-fixture', displayName: 'Developer'),
      );
      final authBloc = AuthBloc(authService: mockAuthService);
      addTearDown(authBloc.close);
      authBloc.add(const AuthCheckRequested());
      final provider = FakeDeveloperProvider(connected: true);
      final allowRemoval = Completer<void>();
      provider.onDisconnect = () => allowRemoval.future;
      addTearDown(() {
        if (!allowRemoval.isCompleted) allowRemoval.complete();
      });
      final store = InMemoryConnectionStore(
        ProviderConnectionRecord.connected(
          providerId: 'github',
          account: const ConnectedAccount(
            providerId: 'github',
            username: 'octocat',
            avatarUrl: '',
            profileUrl: '',
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(
            authBloc,
            integrationProvider: provider,
            connectionStore: store,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final card = find.widgetWithText(ProfileSectionCard, 'Achievements');
      ProfileSectionCard section() => tester.widget<ProfileSectionCard>(card);
      expect(section().subtitle, 'No achievements loaded');
      expect(section().onTap, isNull);
      final integration = tester.element(card).read<IntegrationBloc>();
      final progress = tester.element(card).read<IntelligenceBloc>();
      progress.add(
        const IntelligenceSourceChanged(
          accountId: 'github:octocat',
          status: IntelligenceSourceStatus.connected,
          repositories: [
            Repository(
              id: 'zero-fixture',
              owner: 'octocat',
              name: 'no-badges',
              fullName: 'octocat/no-badges',
              url: '',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(section().subtitle, '0 unlocked');
      expect(section().onTap, isNotNull);
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('No achievements unlocked yet.'), findsOneWidget);
      final close = find.widgetWithText(TextButton, 'Close');
      await tester.tap(close);
      await tester.pumpAndSettle();

      progress.add(
        const IntelligenceSourceChanged(
          accountId: 'github:octocat',
          status: IntelligenceSourceStatus.failed,
          failure: NetworkUnavailable(),
          contributions: ContributionSummary(dailyCounts: {'2026-01-05': 1}),
        ),
      );
      await tester.pumpAndSettle();
      expect(section().subtitle, '1 unlocked · Saved progress');
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      final visibleBadge = find.widgetWithText(
        ProgressAchievementCard,
        'First Steps',
      );
      final badgeTitle = find.descendant(
        of: visibleBadge,
        matching: find.text('First Steps'),
      );
      // The tall card can be partially clipped in a scrolling dialog.
      // Reach its meaningful text instead of probing its geometric center.
      await tester.ensureVisible(badgeTitle);
      await tester.pumpAndSettle();
      expect(badgeTitle.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      final oldAction = section().onTap;

      integration.add(const IntegrationDisconnectRequested());
      await tester.pumpAndSettle();
      expect(integration.state.isDisconnecting, isTrue);
      expect(
        progress.state.hasData,
        isTrue,
        reason: 'The old snapshot is intentionally still in memory.',
      );
      expect(visibleBadge, findsNothing);
      expect(
        find.text('Achievements are no longer available here.'),
        findsOneWidget,
      );
      await tester.tap(close);
      await tester.pumpAndSettle();
      oldAction?.call();
      await tester.pumpAndSettle();
      expect(find.text('Earned achievements'), findsNothing);
      expect(section().onTap, isNull);
      allowRemoval.complete();
      await tester.pumpAndSettle();
    },
  );

  group('ProfilePage responsive', () {
    testWidgets('renders correctly on mobile width', (
      WidgetTester tester,
    ) async {
      // physicalSize is in physical pixels: 1080x2400 @ 3.0 is a 360x800
      // logical phone. (The previous 375x812 @ 3.0 implied a 125px-wide
      // viewport, which is not a real phone size.)
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final testUser = UserModel(
        uid: 'test_uid',
        email: 'tester@example.com',
        displayName: 'Code Master',
      );
      when(() => mockAuthService.currentUser).thenReturn(testUser);

      final authBloc = AuthBloc(authService: mockAuthService);
      authBloc.add(const AuthCheckRequested());

      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(authBloc),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ProfilePage), findsOneWidget);
      expect(find.text('Code Master'), findsOneWidget);

      authBloc.close();
    });

    testWidgets('renders correctly on tablet width', (
      WidgetTester tester,
    ) async {
      // 1668x2224 @ 2.0 = 834x1112 logical (tablet).
      tester.view.physicalSize = const Size(1668, 2224);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final testUser = UserModel(
        uid: 'test_uid',
        email: 'tester@example.com',
        displayName: 'Code Master',
      );
      when(() => mockAuthService.currentUser).thenReturn(testUser);

      final authBloc = AuthBloc(authService: mockAuthService);
      authBloc.add(const AuthCheckRequested());

      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: _testRouter(authBloc),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ProfilePage), findsOneWidget);
      expect(find.text('Code Master'), findsOneWidget);

      authBloc.close();
    });
  });
}
