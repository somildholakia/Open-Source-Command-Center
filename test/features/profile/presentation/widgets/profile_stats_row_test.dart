import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/core/theme/app_theme.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/profile/presentation/widgets/profile_stats_row.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/services/progression/progression_store.dart';

void main() {
  // Thursday 2026-10-08.
  final now = DateTime(2026, 10, 8, 12);

  /// Pumps [ProfileStatsRow] with a fresh [IntelligenceBloc] and returns it
  /// (closed automatically at teardown).
  Future<IntelligenceBloc> pumpRow(
    WidgetTester tester, {
    ProgressionStore? store,
  }) async {
    final bloc = IntelligenceBloc(
      store ?? InMemoryProgressionStore(),
      clock: () => now,
    );
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: BlocProvider<IntelligenceBloc>.value(
          value: bloc,
          child: const ProfileStatsRow(),
        ),
      ),
    );
    return bloc;
  }

  /// Pumps a few frames so bloc event handlers settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  group('ProfileStatsRow', () {
    testWidgets('shows placeholders before any provider data exists', (
      tester,
    ) async {
      await pumpRow(tester);
      await settle(tester);

      expect(find.text('Level'), findsOneWidget);
      expect(find.text('XP'), findsOneWidget);
      expect(find.text('Streak'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(3));
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        for (final label in ['Level', 'XP', 'Streak']) {
          final stat = find.byKey(ValueKey('profile-stat-$label'));
          expect(tester.getSemantics(stat).label, '$label unavailable');
        }
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('shows real progression values derived from provider data', (
      tester,
    ) async {
      final bloc = await pumpRow(tester);

      // A merge (+50 XP) plus calendar contributions over 3 consecutive days.
      bloc.add(
        IntelligenceSourceChanged(
          accountId: 'github:octocat',
          activities: [
            DeveloperActivity(
              id: 'e1',
              type: DeveloperActivityType.pullRequestMerged,
              repository: 'octocat/x',
              title: 'merge',
              timestamp: DateTime(2026, 10, 8, 9),
            ),
          ],
          contributions: const ContributionSummary(
            dailyCounts: {'2026-10-06': 1, '2026-10-07': 1, '2026-10-08': 1},
          ),
          status: IntelligenceSourceStatus.connected,
        ),
      );
      await settle(tester);

      expect(find.text('Level'), findsOneWidget);
      expect(find.text('XP'), findsOneWidget);
      expect(find.text('Streak'), findsOneWidget);
      expect(find.text('3'), findsNWidgets(2)); // level and streak days
      expect(find.text('days'), findsOneWidget);
      expect(find.text('CONTRIBUTOR'), findsOneWidget);
      expect(find.text('—'), findsNothing);
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        String spoken(String key) => tester
            .getSemantics(find.byKey(ValueKey('profile-stat-$key')))
            .label;
        expect(spoken('Level'), 'Level, 3 CONTRIBUTOR');
        expect(spoken('XP'), matches(RegExp(r'^XP, [0-9]+ total earned$')));
        expect(spoken('Streak'), 'Streak, 3 days');
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'repository metadata and unusable dates do not prove a streak',
      (tester) async {
        final bloc = await pumpRow(tester);
        bloc.add(
          const IntelligenceSourceChanged(
            accountId: 'github:octocat',
            repositories: [
              Repository(
                id: 'known-repo',
                name: 'known',
                fullName: 'octocat/known',
                owner: 'octocat',
                url: '',
              ),
            ],
            contributions: ContributionSummary(
              dailyCounts: {'2026-10-07': -1, '2026-10-09': 1},
            ),
            status: IntelligenceSourceStatus.connected,
          ),
        );
        await settle(tester);
        expect(find.text('—'), findsOneWidget);
        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          expect(
            tester
                .getSemantics(find.byKey(const ValueKey('profile-stat-Streak')))
                .label,
            'Streak unavailable',
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'an explicit zero calendar day is independent of Level and XP',
      (tester) async {
        final bloc = await pumpRow(tester);
        bloc.add(
          const IntelligenceSourceChanged(
            accountId: 'github:octocat',
            contributions: ContributionSummary(dailyCounts: {'2026-10-08': 0}),
            status: IntelligenceSourceStatus.connected,
          ),
        );
        await settle(tester);
        expect(find.text('—'), findsNWidgets(2));
        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          expect(
            tester
                .getSemantics(find.byKey(const ValueKey('profile-stat-Streak')))
                .label,
            'Streak, 0 days',
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('stats reflow only when large text crowds the available row', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpRow(tester);
      await settle(tester);
      final inline = find.byKey(const ValueKey('profile-stats-inline'));
      final stacked = find.byKey(const ValueKey('profile-stats-stacked'));
      final level = find.byKey(const ValueKey('profile-stat-Level'));
      final streak = find.byKey(const ValueKey('profile-stat-Streak'));
      expect(inline, findsOneWidget);

      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pump();
      expect(stacked, findsOneWidget);
      expect(tester.getCenter(level).dy, lessThan(tester.getCenter(streak).dy));
      expect(tester.getSize(level).width, tester.getSize(stacked).width);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(800, 1040);
      await tester.pump();
      expect(inline, findsOneWidget);
      expect(tester.getCenter(level).dx, lessThan(tester.getCenter(streak).dx));
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides subtexts instead of showing zero values', (
      tester,
    ) async {
      await pumpRow(tester);
      await settle(tester);

      expect(find.text('total earned'), findsNothing);
      expect(find.text('RISING DEVELOPER'), findsNothing);
    });
  });
}
