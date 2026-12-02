import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/activity/presentation/pages/activity_page.dart';
import 'package:opensource_command_center/features/activity/presentation/repository_activity_scope.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_header.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_timeline.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_timeline_placeholder.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';

import '../../../../support/activity_feed_test_helpers.dart';
import '../../../../support/fake_developer_provider.dart';
import '../../../../support/in_memory_connection_store.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget createTestWidget({
    FakeDeveloperProvider? provider,
    InMemoryConnectionStore? store,
    Future<void> Function()? holdConnect,
    RepositoryActivityScope? repositoryScope,
  }) {
    final fakeProvider = provider ?? FakeDeveloperProvider();
    if (holdConnect != null) {
      fakeProvider.onConnect = holdConnect;
    }
    return MaterialApp(
      home: MultiBlocProvider(
        providers: [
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
        child: ActivityPage(repositoryScope: repositoryScope),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  InMemoryConnectionStore connectedStore() {
    return InMemoryConnectionStore(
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
  }

  group('ActivityPage', () {
    testWidgets('renders AppBar with Activity title', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await settle(tester);

      expect(find.text('Activity'), findsOneWidget);
    });

    testWidgets('renders ActivityHeader', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await settle(tester);

      expect(find.byType(ActivityHeader), findsOneWidget);
    });

    testWidgets('disconnected: shows connect callout and clearly-labeled '
        'sample timeline', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await settle(tester);

      expect(find.text('Connect GitHub'), findsOneWidget);
      // Sample data is explicitly disclosed, never presented as real.
      expect(
        find.text(
          'Sample data shown for preview. Connect GitHub to see your own.',
        ),
        findsOneWidget,
      );
      expect(
        find.byType(ActivityTimelinePlaceholder, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.text('Sample feed'), findsOneWidget);
      expect(find.text('Synced feed'), findsNothing);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('connected: renders real normalized activity', (tester) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        activities: [
          sampleActivity(
            id: 'e1',
            type: DeveloperActivityType.commitPushed,
            title: 'Pushed 3 commits to main',
            commitCount: 3,
          ),
          sampleActivity(
            id: 'e2',
            type: DeveloperActivityType.pullRequestOpened,
            title: 'Add provider abstraction',
            identifier: '#42',
          ),
        ],
      );

      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);
      await settle(tester);

      expect(find.byType(ActivityTimeline), findsOneWidget);
      await revealActivityText(tester, 'Pushed 3 commits to main');
      expect(
        find.text('Pushed 3 commits to main').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Commit'), findsOneWidget);
      await revealActivityText(tester, 'Add provider abstraction');
      expect(
        find.text('Add provider abstraction').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('PR Opened'), findsOneWidget);
      expect(find.text('#42'), findsOneWidget);
      expect(find.byType(ActivityTimelinePlaceholder), findsNothing);
    });

    testWidgets('filters are functional over real activity', (tester) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        activities: [
          sampleActivity(
            id: 'e1',
            type: DeveloperActivityType.commitPushed,
            title: 'Pushed 3 commits to main',
            commitCount: 3,
          ),
          sampleActivity(
            id: 'e2',
            type: DeveloperActivityType.pullRequestOpened,
            title: 'Add provider abstraction',
            identifier: '#42',
          ),
        ],
      );

      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);
      await settle(tester);

      expect(loadedActivityTitles(), contains('Add provider abstraction'));

      // Filter to commits only.
      await tester.ensureVisible(find.text('Commits'));
      await tester.tap(find.text('Commits'));
      await tester.pump();

      expect(loadedActivityTitles(), ['Pushed 3 commits to main']);

      // Filter with no matches shows an explicit empty message.
      await tester.ensureVisible(find.text('Issues'));
      await tester.tap(find.text('Issues'));
      await tester.pump();

      expect(
        find.textContaining('No Issues activity in your recent events'),
        findsOneWidget,
      );
    });

    testWidgets(
      'search matches multiple fields, composes with type and resets',
      (tester) async {
        final provider = FakeDeveloperProvider(
          connected: true,
          profile: sampleProfile(),
          activities: [
            sampleActivity(
              id: 'pr-a',
              type: DeveloperActivityType.pullRequestOpened,
              title: 'Improve reader startup',
              repository: 'org/reader',
              identifier: '#42',
            ),
            sampleActivity(
              id: 'issue-a',
              type: DeveloperActivityType.issueOpened,
              title: 'Reader startup diagnostic',
              repository: 'org/other',
              identifier: '#142',
            ),
          ],
        );
        await tester.pumpWidget(
          createTestWidget(provider: provider, store: connectedStore()),
        );
        await settle(tester);
        final requests = provider.fetchActivityCalls;
        final search = find.byType(TextField);
        await tester.ensureVisible(search);
        await tester.enterText(search, '  ORG/READER   #42  ');
        await tester.pumpAndSettle();
        expect(find.text('1 of 2 loaded activities'), findsOneWidget);
        expect(loadedActivityTitles(), ['Improve reader startup']);
        final issues = find.widgetWithText(ChoiceChip, 'Issues');
        await tester.ensureVisible(issues);
        await tester.tap(issues);
        await tester.pumpAndSettle();
        expect(
          find.text('No loaded activities match your search and filters.'),
          findsOneWidget,
        );
        final reset = find.text('Reset activity filters');
        await tester.ensureVisible(reset);
        await tester.tap(reset);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(search).controller!.text, isEmpty);
        expect(find.text('2 of 2 loaded activities'), findsOneWidget);
        expect(provider.fetchActivityCalls, requests);
      },
    );

    testWidgets(
      'saved empty feed is distinguishable from a first failed sync',
      (tester) async {
        final provider = FakeDeveloperProvider(
          connected: true,
          activities: const [],
        );
        await tester.pumpWidget(
          createTestWidget(provider: provider, store: connectedStore()),
        );
        await settle(tester);
        expect(find.text('Synced feed'), findsOneWidget);
        provider.dataFailure = const NetworkUnavailable();
        tester
            .element(find.byType(ActivityPage))
            .read<IntegrationBloc>()
            .add(const IntegrationDataRefreshRequested());
        await settle(tester);
        expect(find.text('Saved feed'), findsOneWidget);
        expect(find.text('Feed unavailable'), findsNothing);
        expect(
          find.text(
            'No public activity was present at the last successful sync.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('320dp and 200 percent text keeps filters and reset usable', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final provider = FakeDeveloperProvider(
        connected: true,
        activities: [sampleActivity(title: 'Accessible search fixture')],
      );
      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);

      final search = find.byType(TextField);
      await tester.ensureVisible(search);
      await tester.enterText(search, 'no matching activity');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      final reset = find.text('Reset activity filters');
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(find.text('1 of 1 loaded activity'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'an empty repository scope stays clearable at 320dp and 200% text',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final provider = FakeDeveloperProvider(
          connected: true,
          activities: [sampleActivity(title: 'Another loaded event')],
        );
        await tester.pumpWidget(
          createTestWidget(
            provider: provider,
            store: connectedStore(),
            repositoryScope: const RepositoryActivityScope(
              repository: 'octocat/missing-project',
              providerId: 'github',
              username: 'octocat',
            ),
          ),
        );
        await settle(tester);
        expect(
          find.textContaining('No loaded public activity for this repository'),
          findsOneWidget,
        );
        expect(loadedActivityTitles(), isEmpty);

        final clear = find.text('Clear repository filter');
        await tester.ensureVisible(clear);
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(loadedActivityTitles(), ['Another loaded event']);
        expect(clear, findsNothing);
      },
    );

    testWidgets(
      'a scope for a different connected account is never displayed',
      (tester) async {
        final provider = FakeDeveloperProvider(
          connected: true,
          activities: [sampleActivity(title: 'Current account event')],
        );
        await tester.pumpWidget(
          createTestWidget(
            provider: provider,
            store: connectedStore(),
            repositoryScope: const RepositoryActivityScope(
              repository: 'previous-account/private-project',
              providerId: 'github',
              username: 'previous-account',
            ),
          ),
        );
        await settle(tester);
        expect(loadedActivityTitles(), ['Current account event']);
        expect(find.textContaining('previous-account'), findsNothing);
        expect(find.text('Clear repository filter'), findsNothing);
      },
    );

    testWidgets('connected with no activity shows an explicit empty state', (
      tester,
    ) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        activities: const [],
      );

      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);
      await settle(tester);

      expect(
        find.textContaining('No recent public activity found'),
        findsOneWidget,
      );
      expect(find.byType(ActivityTimeline), findsNothing);
    });

    testWidgets('connected sync failure shows typed copy and retry', (
      tester,
    ) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        dataFailure: const RateLimited(),
      );

      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);
      await settle(tester);

      expect(find.textContaining('GitHub rate limit reached'), findsOneWidget);
      expect(find.text('Feed unavailable'), findsOneWidget);
      expect(find.text('Saved feed'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('renders within ResponsiveContainer', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await settle(tester);

      expect(find.byType(ActivityPage), findsOneWidget);
      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(activityFeedScrollable(), findsOneWidget);
    });

    testWidgets('tap Connect GitHub starts authorization', (tester) async {
      final provider = FakeDeveloperProvider();
      final gate = Completer<void>();

      await tester.pumpWidget(
        createTestWidget(provider: provider, holdConnect: () => gate.future),
      );
      await settle(tester);

      await tester.tap(find.text('Connect GitHub'));
      await settle(tester);

      expect(provider.connectCalls, 1);
      // Device-flow prompt replaces the callout while connecting.
      expect(find.text('ABCD-1234'), findsOneWidget);

      gate.complete();
    });
  });
}
