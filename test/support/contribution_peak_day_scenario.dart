import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_calendar.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _PeakAuth extends AuthService {
  @override
  UserModel get currentUser =>
      const UserModel(uid: 'calendar-peak-fixture', displayName: 'Fixture');
}

/// Exercises the actual Contributions route with synthetic account/transport.
Future<void> exerciseContributionPeakDay(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const periodKey = 'contribution_display_period_v1';
  const username = 'fixture-peak';
  final fetched = DateTime(2026, 3, 18, 12);
  await prefs.setString(periodKey, 'lastYear');
  await SharedPrefsConnectionStore(prefs).save(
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
  await LocalSnapshotStore(prefs).write(
    accountId: 'github:$username',
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(
      ContributionSummary(
        fetchedAt: fetched,
        dailyCounts: const {
          '2026-01-28': 20,
          '2026-02-04': 20,
          '2026-03-03': 11,
          '2026-03-17': 0,
          '2026-03-18': 4,
          '2026-03-19': 100,
        },
      ),
    ),
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    profile: sampleProfile(username: username),
    dataFailure: const RateLimited(),
  );
  final card = find.byKey(const ValueKey('contribution-peak-day'));
  Finder inCard(String text) =>
      find.descendant(of: card, matching: find.text(text));
  Finder chip(String text) => find.widgetWithText(ChoiceChip, text);
  Finder nav(String route) => find.byKey(ValueKey('navigation-$route'));
  final heatmap = find.byType(ContributionsCalendar);
  final jump = inCard('Show peak in heatmap');
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];
  bool displays(DateTime date) => tester
      .widget<ContributionsCalendar>(heatmap)
      .weeks!
      .expand((week) => week)
      .any((day) => day.date == date);
  Future<void> until(bool Function() ready, String detail) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Contribution peak fixture did not reach $detail');
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  void expectPeak(DateTime date, int count) {
    final localization = MaterialLocalizations.of(tester.element(card));
    final label =
        '${localization.formatMediumDate(date)} · $count contributions';
    expect(inCard(label), findsOneWidget);
    final semantics = tester.ensureSemantics();
    try {
      final announcement = find.bySemanticsLabel('Peak reported day: $label');
      expect(announcement, findsOneWidget);
      expect(
        tester.getSemantics(announcement).flagsCollection.isLiveRegion,
        isTrue,
      );
    } finally {
      semantics.dispose();
    }
  }

  try {
    await tester.pumpWidget(
      App(
        authService: _PeakAuth(),
        developerProvider: provider,
        progressionClock: () => fetched,
      ),
    );
    final shell = find.byType(MainShell);
    await until(() => shell.evaluate().isNotEmpty, 'Home');
    final bloc = tester.element(shell).read<IntegrationBloc>();
    await until(
      () => bloc.state.isContributionSaved && !bloc.state.isBusy,
      'offline calendar restore',
    );
    await tap(nav('/contributions'));
    expect(inCard('Based on saved calendar'), findsOneWidget);
    final analyticsTitle = find.text('Contribution Analytics');
    expect(analyticsTitle, findsOneWidget);
    expect(
      find.ancestor(of: analyticsTitle, matching: find.byType(FittedBox)),
      findsNothing,
    );
    expect(tester.getSize(analyticsTitle).width, lessThanOrEqualTo(800));

    expectPeak(DateTime(2026, 2, 4), 20);
    expect(inCard('5 of 366 selected dates reported'), findsOneWidget);
    expect(inCard('Tied across 2 dates. Showing the latest.'), findsOneWidget);
    expect(displays(DateTime(2026, 2, 4)), isFalse);
    final before = requests();
    final latestWeeks = tester.widget<ContributionsCalendar>(heatmap).weeks;
    final jumpButton = find.widgetWithText(TextButton, 'Show peak in heatmap');
    await tester.ensureVisible(jumpButton);
    expect(tester.getSize(jumpButton).height, greaterThanOrEqualTo(48));
    await tap(jump);
    expect(displays(DateTime(2026, 2, 4)), isTrue);
    expect(
      tester.widget<ContributionsCalendar>(heatmap).weeks,
      isNot(latestWeeks),
    );
    final marked = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label ==
              'Peak reported day. 20 contributions on 2026-02-04',
    );
    expect(marked, findsOneWidget);
    final viewport = find.ancestor(
      of: marked,
      matching: find.byType(SingleChildScrollView),
    );
    expect(viewport, findsOneWidget);
    expect(tester.getRect(viewport).contains(tester.getCenter(marked)), isTrue);
    await prefs.reload();
    expect(prefs.getString(periodKey), 'lastYear');
    expect(requests(), before);

    await tap(chip('This Month'));
    expectPeak(DateTime(2026, 3, 3), 11);
    expect(inCard('3 of 18 selected dates reported'), findsOneWidget);
    expect(marked, findsNothing);
    await tap(chip('This Week'));
    expectPeak(DateTime(2026, 3, 18), 4);
    expect(inCard('2 of 3 selected dates reported'), findsOneWidget);
    expect(requests(), before);

    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        fetchedAt: fetched,
        dailyCounts: const {'2026-02-15': 8, '2026-03-18': 0},
      );
    await tap(find.text('Retry calendar refresh'));
    await until(
      () => inCard('Based on loaded calendar').evaluate().isNotEmpty,
      'loaded calendar with a known zero in this week',
    );
    expect(inCard('1 of 3 selected dates reported'), findsOneWidget);
    expect(inCard('No contributions on the reported days.'), findsOneWidget);
    final overviewSemantics = tester.ensureSemantics();
    try {
      expect(find.bySemanticsLabel('Contributions: 0'), findsOneWidget);
      expect(find.bySemanticsLabel('Active Days: 0'), findsOneWidget);
    } finally {
      overviewSemantics.dispose();
    }
    expect(jump, findsNothing);

    await tap(chip('Last 12 Months'));
    expectPeak(DateTime(2026, 2, 15), 8);
    await tap(jump);
    expect(displays(DateTime(2026, 2, 15)), isTrue);
    expect(requests(), [for (final count in before) count + 1]);

    await tap(nav('/profile'));
    await tap(find.text('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tap(nav('/contributions'));
    expect(card, findsNothing);
    expect(requests(), [for (final count in before) count + 1]);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
