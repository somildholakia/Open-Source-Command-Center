import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mocktail/mocktail.dart';
import 'package:opensource_command_center/core/theme/app_theme.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/auth/presentation/bloc/auth.dart';
import 'package:opensource_command_center/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/dashboard_activity_summary.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/repository_workload_section.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/dashboard_header.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/github_connect_hero_card.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/stats_overview_grid.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/streak_and_quest_cards.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/features/repositories/presentation/widgets/repository_list.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';

import '../../../../support/activity_contrast_test_helpers.dart';
import '../../../../support/fake_developer_provider.dart';
import '../../../../support/text_contrast_test_helpers.dart';
import '../../../../support/in_memory_connection_store.dart';

class MockAuthService extends Mock implements AuthService {}

void main() {
  late MockAuthService mockAuthService;

  final testUser = UserModel(
    uid: 'dev_123',
    email: 'alex@example.com',
    displayName: 'Alex Rivers',
    createdAt: DateTime(2026, 1, 1),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockAuthService = MockAuthService();
    when(() => mockAuthService.currentUser).thenReturn(null);
  });

  Widget createTestWidget({
    UserModel? user,
    FakeDeveloperProvider? provider,
    InMemoryConnectionStore? store,
    Future<void> Function()? holdConnect,
    ThemeData? theme,
  }) {
    when(() => mockAuthService.currentUser).thenReturn(user);

    final fakeProvider = provider ?? FakeDeveloperProvider();
    if (holdConnect != null) {
      fakeProvider.onConnect = holdConnect;
    }

    return MaterialApp(
      theme: theme ?? AppTheme.darkTheme,
      home: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>(
            create: (context) {
              final bloc = AuthBloc(authService: mockAuthService);
              if (user != null) {
                bloc.emit(AuthAuthenticated(user: user));
              }
              return bloc;
            },
          ),
          BlocProvider<IntegrationBloc>(
            create: (context) {
              final bloc = IntegrationBloc(
                provider: fakeProvider,
                storeFactory: () async => store ?? InMemoryConnectionStore(),
              );
              bloc.add(const IntegrationStarted());
              return bloc;
            },
          ),
          BlocProvider<IntelligenceBloc>(
            create: (_) => IntelligenceBloc(InMemoryProgressionStore()),
          ),
        ],
        child: const DashboardPage(),
      ),
    );
  }

  /// Pumps enough frames for the integration bloc's async work to settle.
  Future<void> settleIntegration(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> revealHomeControl(WidgetTester tester, Finder target) async {
    if (target.evaluate().isEmpty) {
      final viewport = find.descendant(
        of: find.byKey(const ValueKey('dashboard-viewport')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      await tester.scrollUntilVisible(target, 220, scrollable: viewport);
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  group('DashboardPage', () {
    testWidgets('renders all major sections and components', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget());
      await settleIntegration(tester);

      // Header & Navigation title
      expect(find.text('Home'), findsOneWidget);
      expect(find.byType(DashboardHeader), findsOneWidget);
      expect(find.text('COMMAND CENTER v0.1'), findsOneWidget);
      expect(find.text('LVL 1 • NOVICE'), findsOneWidget);
      expect(find.text('Hello, Developer!'), findsOneWidget);

      // Connection hero (disconnected -> connect CTA). 'CONNECT GITHUB'
      // appears on the hero title and as the stats caption.
      expect(find.byType(GithubConnectHeroCard), findsOneWidget);
      expect(find.text('CONNECT GITHUB'), findsNWidgets(2));
      expect(find.text('Connect GitHub Account'), findsOneWidget);

      // Streaks & Quests
      expect(find.byType(StreakAndQuestCards), findsOneWidget);
      expect(find.text('CURRENT STREAK'), findsOneWidget);
      expect(find.text('Daily quest'), findsOneWidget);
      expect(
        find.text('Connect GitHub to track today’s quests.'),
        findsOneWidget,
      );
      expect(find.text('Daily Contribution'), findsNothing);
      expect(find.text('+25 XP'), findsNothing);

      // Stats Grid (placeholder values while disconnected)
      expect(find.byType(StatsOverviewGrid), findsOneWidget);
      expect(find.text('TELEMETRY SNAPSHOT'), findsOneWidget);
      expect(find.text('Pull Requests'), findsOneWidget);
      expect(find.text('Issues Solved'), findsOneWidget);
      expect(find.text('Commits'), findsOneWidget);
      expect(find.text('Code Reviews'), findsOneWidget);
      expect(find.text('CONNECT GITHUB'), findsWidgets);

      // Repositories section stays hidden while disconnected
      expect(find.text('REPOSITORIES'), findsNothing);

      // No fake attention status is shown before GitHub is connected.
      expect(
        find.byType(RepositoryWorkloadSection, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.text('Repository workload'), findsNothing);
      expect(find.text('All queues clear'), findsNothing);
    });

    testWidgets('displays dynamic authenticated user displayName in header', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(user: testUser));
      await settleIntegration(tester);

      expect(find.text('Hello, Alex Rivers!'), findsOneWidget);
    });

    testWidgets('tapping the CTA starts GitHub authorization and shows the '
        'device-flow prompt', (WidgetTester tester) async {
      final gate = Completer<void>();
      final provider = FakeDeveloperProvider();
      await tester.pumpWidget(
        createTestWidget(provider: provider, holdConnect: () => gate.future),
      );
      await settleIntegration(tester);

      final button = find.text('Connect GitHub Account');
      expect(button, findsOneWidget);

      await revealHomeControl(tester, button);
      await tester.tap(button);
      await settleIntegration(tester);

      // Device-flow user code + cancel action are visible; no API calls were
      // made from the UI layer.
      expect(provider.connectCalls, 1);
      expect(find.text('ABCD-1234'), findsOneWidget);
      expect(find.text('Open GitHub'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      // Finishing authorization completes the connection.
      gate.complete();
      await settleIntegration(tester);
      expect(find.text('@octocat'), findsOneWidget);
    });

    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      testWidgets('readable Home activity metrics in ${theme.brightness}', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final provider = FakeDeveloperProvider(
          connected: true,
          profile: sampleProfile(),
          activities: [
            sampleActivity(
              id: 'a',
              type: DeveloperActivityType.pullRequestOpened,
            ),
            sampleActivity(id: 'b', type: DeveloperActivityType.issueClosed),
          ],
        );
        await tester.pumpWidget(
          createTestWidget(
            theme: theme,
            provider: provider,
            store: InMemoryConnectionStore(
              ProviderConnectionRecord.connected(
                providerId: 'github',
                account: const ConnectedAccount(
                  providerId: 'github',
                  username: 'octocat',
                  avatarUrl: '',
                  profileUrl: '',
                ),
              ),
            ),
          ),
        );
        await settleIntegration(tester);
        await settleIntegration(tester);
        for (final (label, value) in [
          ('Pull requests', '1'),
          ('Issues closed', '1'),
          ('Events in snapshot', '2'),
        ]) {
          final caption = find.descendant(
            of: find.byType(DashboardActivitySummary),
            matching: find.text(label),
          );
          await revealHomeControl(tester, caption);
          final number = homeActivityMetricValue(tester, caption, value);
          await revealHomeControl(tester, number);
          expectReadableText(tester, number);
        }
      });
    }

    testWidgets('shows live telemetry and repositories when connected', (
      WidgetTester tester,
    ) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        repositories: [sampleRepository()],
        activities: [
          sampleActivity(id: '1'),
          sampleActivity(
            id: '2',
            type: DeveloperActivityType.pullRequestOpened,
          ),
          sampleActivity(
            id: '3',
            type: DeveloperActivityType.pullRequestMerged,
          ),
          sampleActivity(id: '4', type: DeveloperActivityType.issueClosed),
          sampleActivity(
            id: '5',
            type: DeveloperActivityType.pullRequestReviewed,
          ),
        ],
      );

      await tester.pumpWidget(
        createTestWidget(
          provider: provider,
          store: InMemoryConnectionStore(
            ProviderConnectionRecord.connected(
              providerId: 'github',
              account: const ConnectedAccount(
                providerId: 'github',
                username: 'octocat',
                avatarUrl: '',
                profileUrl: '',
              ),
            ),
          ),
        ),
      );
      await settleIntegration(tester);
      await settleIntegration(tester);

      // Connected banner replaces the connect CTA.
      expect(find.text('@octocat'), findsOneWidget);
      expect(find.text('Connect GitHub Account'), findsNothing);
      expect(find.text('All queues clear'), findsNothing);

      // Live telemetry counted from normalized activity.
      expect(find.text('LAST 5 EVENTS'), findsOneWidget);
      expect(find.text('2'), findsWidgets); // pull requests opened + merged
      expect(find.text('1'), findsWidgets); // issues solved / reviews

      // The heading and the recent card may occupy different viewport
      // positions once the small-list action is present.
      await revealHomeControl(tester, find.text('REPOSITORIES'));
      expect(find.text('MOST RECENT'), findsOneWidget);
      await revealHomeControl(tester, find.text('command-center'));
      expect(find.text('Dart'), findsOneWidget);
      await revealHomeControl(
        tester,
        find.descendant(
          of: find.widgetWithText(RepositoryCard, 'command-center'),
          matching: find.text('View activity'),
        ),
      );
      await revealHomeControl(tester, find.text('Repository workload'));
      expect(
        find.textContaining('review requests and CI checks are not synced'),
        findsOneWidget,
      );

      // Integration fetched through the provider (not the UI).
      expect(provider.fetchProfileCalls, greaterThan(0));
      expect(provider.fetchRepositoriesCalls, greaterThan(0));
      expect(provider.fetchActivityCalls, greaterThan(0));
    });

    testWidgets(
      'Home distinguishes a known empty feed from a failed first fetch',
      (tester) async {
        final provider = FakeDeveloperProvider(connected: true);
        await tester.pumpWidget(
          createTestWidget(
            provider: provider,
            store: InMemoryConnectionStore(
              ProviderConnectionRecord.connected(
                providerId: 'github',
                account: const ConnectedAccount(
                  providerId: 'github',
                  username: 'octocat',
                  avatarUrl: '',
                  profileUrl: '',
                ),
              ),
            ),
          ),
        );
        await settleIntegration(tester);
        final summary = find.byType(DashboardActivitySummary);
        Finder within(Finder item) =>
            find.descendant(of: summary, matching: item);
        final knownEmpty = within(
          find.text('No recent public events were reported.'),
        );
        await revealHomeControl(tester, knownEmpty);
        expect(within(find.text('Synced activity')), findsOneWidget);
        expect(within(find.text('View loaded activity')), findsNothing);

        provider.dataFailure = const NetworkUnavailable();
        tester
            .element(summary)
            .read<IntegrationBloc>()
            .add(const IntegrationDataRefreshRequested());
        await settleIntegration(tester);
        final emptySaved = within(
          find.text('The saved feed contains no public events.'),
        );
        await revealHomeControl(tester, emptySaved);
        expect(
          within(find.text('Saved activity on this device')),
          findsOneWidget,
        );
        expect(knownEmpty, findsNothing);
        expect(within(find.text('View loaded activity')), findsNothing);
      },
    );

    testWidgets('shows typed failure copy when a connected sync fails', (
      WidgetTester tester,
    ) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        dataFailure: const NetworkUnavailable(),
      );

      await tester.pumpWidget(
        createTestWidget(
          provider: provider,
          store: InMemoryConnectionStore(
            ProviderConnectionRecord.connected(
              providerId: 'github',
              account: const ConnectedAccount(
                providerId: 'github',
                username: 'octocat',
                avatarUrl: '',
                profileUrl: '',
              ),
            ),
          ),
        ),
      );
      await settleIntegration(tester);
      await settleIntegration(tester);

      expect(
        find.text('No network connection. Check your internet and try again.'),
        findsWidgets,
      );
      await revealHomeControl(tester, find.text('Retry repository refresh'));
      await revealHomeControl(
        tester,
        find.text(
          'Repository list unavailable. '
          'No network connection. Check your internet and try again.',
        ),
      );
      final activityStatus = find.descendant(
        of: find.byType(DashboardActivitySummary),
        matching: find.text(
          'No network connection. Check your internet and try again.',
        ),
      );
      await revealHomeControl(tester, activityStatus);
      expect(
        find.text('The saved feed contains no public events.'),
        findsNothing,
      );
      expect(find.text('No recent public events were reported.'), findsNothing);
    });

    testWidgets('renders without layout exceptions at compact phone width', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(createTestWidget());
      await settleIntegration(tester);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('COMMAND CENTER v0.1'), findsOneWidget);
      expect(find.byType(GithubConnectHeroCard), findsOneWidget);
    });

    testWidgets('renders properly on tablet resolution', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(2048, 1536);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(createTestWidget());
      await settleIntegration(tester);

      expect(find.text('COMMAND CENTER v0.1'), findsOneWidget);
      expect(find.text('TELEMETRY SNAPSHOT'), findsOneWidget);
    });
  });
}
