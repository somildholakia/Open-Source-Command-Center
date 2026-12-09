import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/contributions/presentation/pages/contributions_page.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_header.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_calendar.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_overview.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';

import '../../../../support/fake_developer_provider.dart';
import '../../../../support/in_memory_connection_store.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget createTestWidget({
    FakeDeveloperProvider? provider,
    InMemoryConnectionStore? store,
  }) {
    return MaterialApp(
      home: MultiBlocProvider(
        providers: [
          BlocProvider<IntegrationBloc>(
            create: (context) {
              final bloc = IntegrationBloc(
                provider: provider ?? FakeDeveloperProvider(),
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
        child: const ContributionsPage(),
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

  ContributionSummary sampleSummary() {
    final now = DateTime.now();
    final counts = <String, int>{};
    // 3 days with contributions inside the visible 4-week window.
    for (var i = 1; i <= 3; i++) {
      final date = now.subtract(Duration(days: i));
      counts['${date.year}-${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}'] =
          i * 2;
    }
    return ContributionSummary(dailyCounts: counts, fetchedAt: now);
  }

  group('ContributionsPage', () {
    testWidgets('annual history cannot invent a weekly zero from older dates', (
      tester,
    ) async {
      final now = DateTime.now();
      final older = DateTime(now.year, now.month, now.day - 14);
      final summary = ContributionSummary(
        dailyCounts: {contributionDateKey(older): 4},
        fetchedAt: now,
      );
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        contributions: summary,
      );
      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);
      tester
          .element(find.byType(ContributionsPage))
          .read<IntelligenceBloc>()
          .add(
            IntelligenceSourceChanged(
              accountId: 'github:octocat',
              contributions: summary,
              status: IntelligenceSourceStatus.connected,
            ),
          );
      await settle(tester);
      final overview = tester.widget<ContributionsOverview>(
        find.byType(ContributionsOverview),
      );
      final stats = overview.stats!;
      expect(
        stats.singleWhere((stat) => stat.label == 'Contributions').value,
        '4',
      );
      expect(stats.any((stat) => stat.label == 'This Week'), isFalse);
    });

    testWidgets('renders AppBar with Contributions title', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await settle(tester);

      expect(find.text('Contributions'), findsOneWidget);
    });

    testWidgets('renders ContributionsHeader', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await settle(tester);

      expect(find.byType(ContributionsHeader), findsOneWidget);
    });

    testWidgets('disconnected: renders connect callout and sample preview', (
      tester,
    ) async {
      await tester.pumpWidget(createTestWidget());
      await settle(tester);

      expect(find.text('Connect GitHub'), findsOneWidget);
      // Sample data remains visible but clearly disclosed: header + overview.
      expect(find.text('SAMPLE DATA'), findsNWidgets(2));
      expect(find.byType(ContributionsOverview), findsOneWidget);
      expect(find.text('ANALYTICS'), findsOneWidget);
    });

    testWidgets('connected: renders live stats and heatmap', (tester) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        contributions: sampleSummary(),
      );

      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);
      await settle(tester);

      // Live badges replace sample disclosures (header + heatmap).
      expect(find.text('SAMPLE DATA'), findsNothing);
      expect(find.text('LIVE'), findsNWidgets(2));
      expect(find.text('LAST 12 MONTHS'), findsOneWidget);

      // Stats derived from the real summary: 2+4+6 = 12 contributions over
      // 3 active days. ('Contributions' also appears in the AppBar title, so
      // scope to the overview.)
      expect(
        find.descendant(
          of: find.byType(ContributionsOverview),
          matching: find.text('Contributions'),
        ),
        findsOneWidget,
      );
      expect(find.text('12'), findsOneWidget);
      expect(find.text('Active Days'), findsOneWidget);
      expect(find.text('3'), findsWidgets);

      // Heatmap is live (no SAMPLE badge inside the calendar).
      expect(find.text('SAMPLE'), findsNothing);
    });

    testWidgets(
      'browses older year weeks and does not invent empty-period totals',
      (tester) async {
        final clock = DateTime.now();
        final snapshot = DateTime(clock.year, clock.month - 1, 15);
        final historic = ContributionWindow.shiftDay(snapshot, -48);
        final provider = FakeDeveloperProvider(
          connected: true,
          profile: sampleProfile(),
          contributions: ContributionSummary(
            dailyCounts: {contributionDateKey(historic): 9},
            fetchedAt: snapshot,
          ),
        );
        await tester.pumpWidget(
          createTestWidget(provider: provider, store: connectedStore()),
        );
        await settle(tester);
        await settle(tester);

        DateTime firstWeek() => tester
            .widget<ContributionsCalendar>(find.byType(ContributionsCalendar))
            .weeks!
            .first
            .first
            .date;
        Future<void> tapLabel(String label) async {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        final initial = firstWeek();
        final requestCount = provider.fetchContributionsCalls;
        await tapLabel('Earlier weeks');
        expect(firstWeek(), ContributionWindow.shiftDay(initial, -28));
        await tapLabel('Earlier weeks');
        expect(firstWeek(), ContributionWindow.shiftDay(initial, -56));
        await tapLabel('Later weeks');
        expect(firstWeek(), ContributionWindow.shiftDay(initial, -28));

        await tapLabel('This Week');
        expect(
          find.text('No calendar observations for this period.'),
          findsOneWidget,
        );
        expect(find.byType(ContributionsOverview), findsNothing);
        expect(find.text('Earlier weeks'), findsNothing);
        expect(
          tester
              .widget<ContributionsCalendar>(find.byType(ContributionsCalendar))
              .weeks,
          hasLength(1),
        );

        await tapLabel('Last 12 Months');
        expect(firstWeek(), initial);
        await tapLabel('Earlier weeks');
        expect(firstWeek(), ContributionWindow.shiftDay(initial, -28));
        expect(provider.fetchContributionsCalls, requestCount);

        // Only the period is a device preference, not the chosen page.
        final preferences = await SharedPreferences.getInstance();
        await preferences.reload();
        expect(preferences.get('contribution_display_period_v1'), 'lastYear');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          createTestWidget(provider: provider, store: connectedStore()),
        );
        await settle(tester);
        expect(firstWeek(), initial);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ignores invalid stored periods and saves only the new option',
      (tester) async {
        const preference = 'contribution_display_period_v1';
        SharedPreferences.setMockInitialValues({preference: 7});
        final provider = FakeDeveloperProvider(
          connected: true,
          profile: sampleProfile(),
          contributions: sampleSummary(),
        );
        await tester.pumpWidget(
          createTestWidget(provider: provider, store: connectedStore()),
        );
        await settle(tester);
        final year = find.widgetWithText(ChoiceChip, 'Last 12 Months');
        expect(tester.widget<ChoiceChip>(year).selected, isTrue);
        final preferences = await SharedPreferences.getInstance();
        await preferences.reload();
        final before = {
          for (final key in preferences.getKeys()) key: preferences.get(key),
        };
        final month = find.widgetWithText(ChoiceChip, 'This Month');
        await tester.ensureVisible(month);
        await tester.tap(month);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(month).selected, isTrue);
        await preferences.reload();
        expect(
          {for (final key in preferences.getKeys()) key: preferences.get(key)},
          {...before, preference: 'thisMonth'},
          reason:
              'The existing account caches must not be changed by filtering.',
        );
      },
    );

    testWidgets('connected with empty calendar shows explicit empty state', (
      tester,
    ) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        contributions: ContributionSummary(
          dailyCounts: const {},
          fetchedAt: DateTime(2026, 10, 1),
        ),
      );

      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);
      await settle(tester);

      expect(
        find.textContaining('No contributions recorded in the last year'),
        findsOneWidget,
      );
    });

    testWidgets('connected sync failure shows typed copy with retry', (
      tester,
    ) async {
      final provider = FakeDeveloperProvider(
        connected: true,
        profile: sampleProfile(),
        dataFailure: const NetworkUnavailable(),
      );

      await tester.pumpWidget(
        createTestWidget(provider: provider, store: connectedStore()),
      );
      await settle(tester);
      await settle(tester);

      expect(
        find.text('No network connection. Check your internet and try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry calendar refresh'), findsOneWidget);
    });

    testWidgets('renders scrollable body', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await settle(tester);

      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  });
}
