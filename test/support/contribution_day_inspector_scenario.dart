import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class _InspectorAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'calendar-inspector-fixture',
    displayName: 'Fixture',
  );
}

/// Operates the real Contributions route and date picker. Account, provider
/// and offline calendar values are synthetic, not live GitHub data.
Future<void> exerciseContributionDayInspector(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const periodKey = 'contribution_display_period_v1';
  const username = 'fixture-calendar-inspector';
  final fetched = DateTime(2026, 3, 18, 12);
  final peak = DateTime(2026, 2, 10);
  final zero = DateTime(2026, 2, 11);
  final missing = DateTime(2026, 2, 12);
  final currentZero = DateTime(2026, 3, 17);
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
          '2026-02-10': 8,
          '2026-02-11': 0,
          '2026-03-17': 0,
          '2026-03-18': 2,
          '2026-03-19': 50, // beyond the snapshot boundary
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
  final shell = find.byType(MainShell);
  final inspector = find.byKey(const ValueKey('contribution-day-inspector'));
  final heatmap = find.byType(ContributionsCalendar);
  final picker = find.byType(DatePickerDialog);
  Finder inInspector(String text) =>
      find.descendant(of: inspector, matching: find.text(text));
  Finder inPicker(Finder target) =>
      find.descendant(of: picker, matching: target);
  Finder marked(String label) => find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  );
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];
  bool hasGridDate(DateTime value) => tester
      .widget<ContributionsCalendar>(heatmap)
      .weeks!
      .expand((week) => week)
      .any((day) => day.date == value);

  Future<void> waitUntil(bool Function() ready, String stage) async {
    for (var i = 0; i < 65; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Contribution inspector fixture did not reach $stage');
  }

  Future<void> tap(Finder finder) async {
    expect(finder, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(finder), alignment: .32);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openPicker({bool first = false}) async {
    final trigger = find.descendant(
      of: inspector,
      matching: find.widgetWithText(
        TextButton,
        first ? 'Choose date' : 'Change date',
      ),
    );
    await Scrollable.ensureVisible(tester.element(trigger), alignment: .35);
    await tester.pumpAndSettle();
    expect(tester.getSize(trigger).height, greaterThanOrEqualTo(48));
    await tap(trigger);
    expect(picker, findsOneWidget);
  }

  Future<void> selectDay(DateTime day, {bool previousMonth = false}) async {
    final l10n = MaterialLocalizations.of(tester.element(picker));
    if (previousMonth) {
      await tap(inPicker(find.byTooltip(l10n.previousMonthTooltip)));
    }
    await tap(inPicker(find.text(l10n.formatDecimal(day.day))));
    await tap(inPicker(find.widgetWithText(TextButton, l10n.okButtonLabel)));
  }

  Future<void> expectHeatmapHeaders() async {
    final calendar = tester.widget<ContributionsCalendar>(heatmap);
    final start = calendar.weeks!.first.first.date;
    final month = start.month.toString().padLeft(2, '0');
    final day = start.day.toString().padLeft(2, '0');
    final l10n = MaterialLocalizations.of(tester.element(heatmap));
    final monday = find.descendant(of: heatmap, matching: find.text('Mon'));
    final week = find.descendant(
      of: heatmap,
      matching: find.text('$month/$day'),
    );
    final semantics = tester.ensureSemantics();
    try {
      await Scrollable.ensureVisible(tester.element(monday), alignment: .1);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(monday).label, 'Monday');
      await Scrollable.ensureVisible(tester.element(week), alignment: .1);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(week).label,
        'Week starting ${l10n.formatFullDate(start)}',
      );
    } finally {
      semantics.dispose();
    }
  }

  void expectDate(DateTime day, String value) {
    final l10n = MaterialLocalizations.of(tester.element(inspector));
    expect(inInspector(l10n.formatFullDate(day)), findsOneWidget);
    expect(inInspector(value), findsOneWidget);
    final semantics = tester.ensureSemantics();
    try {
      final result = find.bySemanticsLabel(
        '${l10n.formatFullDate(day)}. $value',
      );
      expect(result, findsOneWidget);
      expect(tester.getSemantics(result).flagsCollection.isLiveRegion, isTrue);
    } finally {
      semantics.dispose();
    }
  }

  try {
    await tester.pumpWidget(
      App(
        authService: _InspectorAuth(),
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
    expect(hasGridDate(peak), isFalse);
    await expectHeatmapHeaders();
    final range = find.byKey(const ValueKey('contribution-history-dates'));
    final announcement = find.byKey(
      const ValueKey('contribution-history-announcement'),
    );
    final rangeL10n = MaterialLocalizations.of(tester.element(range));
    final newest = tester.widget<Text>(range).data;
    expect(newest, endsWith(rangeL10n.formatCompactDate(fetched)));
    final latestAnnouncement = tester.widget<Semantics>(announcement);
    expect(latestAnnouncement.properties.liveRegion, isTrue);
    expect(
      latestAnnouncement.properties.label,
      endsWith(rangeL10n.formatFullDate(fetched)),
    );
    final before = requests();
    await openPicker(first: true);
    final lastYear = tester.widget<DatePickerDialog>(picker);
    expect(lastYear.firstDate, DateTime(2025, 3, 18));
    expect(lastYear.lastDate, DateTime(2026, 3, 18));
    await selectDay(peak, previousMonth: true);
    expectDate(peak, '8 contributions reported.');
    expect(inInspector('Based on saved calendar'), findsOneWidget);
    final show = inInspector('Show date in heatmap');
    final beforeJump = tester.widget<ContributionsCalendar>(heatmap).weeks;
    await tap(show);
    expect(
      tester.widget<ContributionsCalendar>(heatmap).weeks,
      isNot(beforeJump),
    );
    expect(hasGridDate(peak), isTrue);
    final both = marked(
      'Inspected day. Peak reported day. 8 contributions on 2026-02-10',
    );
    expect(both, findsOneWidget);
    final viewport = find.ancestor(
      of: both,
      matching: find.byType(SingleChildScrollView),
    );
    expect(viewport, findsOneWidget);
    expect(tester.getRect(viewport).contains(tester.getCenter(both)), isTrue);
    await expectHeatmapHeaders();
    final older = tester.widget<Text>(range).data;
    expect(older, isNot(newest));
    expect(older, isNot(contains(rangeL10n.formatCompactDate(fetched))));
    final oldest = find.widgetWithText(TextButton, 'Oldest weeks');
    final latest = find.widgetWithText(TextButton, 'Latest weeks');
    final earlier = find.widgetWithText(TextButton, 'Earlier weeks');
    final later = find.widgetWithText(TextButton, 'Later weeks');
    FocusNode pageButtonFocus(Finder button, String label) => Focus.of(
      tester.element(find.descendant(of: button, matching: find.text(label))),
    );
    Future<void> pressPage(Finder button, String label) async {
      await tester.ensureVisible(button);
      final focus = pageButtonFocus(button, label);
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    final jumpToOldest = tester.widget<TextButton>(oldest).onPressed!;
    final oldestDate = DateTime(2025, 3, 18);
    await pressPage(oldest, 'Oldest weeks');
    expect(pageButtonFocus(later, 'Later weeks').hasPrimaryFocus, isTrue);
    final oldestRange = tester.widget<Text>(range).data;
    expect(
      oldestRange,
      'Visible dates: ${rangeL10n.formatCompactDate(oldestDate)} to '
      '${rangeL10n.formatCompactDate(DateTime(2025, 3, 23))}',
    );
    expect(oldestRange, isNot(older));
    expect(hasGridDate(oldestDate), isTrue);
    expect(hasGridDate(peak), isFalse);
    expect(tester.widget<TextButton>(oldest).onPressed, isNull);
    expect(tester.getSize(oldest).height, greaterThanOrEqualTo(48));
    expect(
      tester.widget<Semantics>(announcement).properties.label,
      contains(rangeL10n.formatFullDate(oldestDate)),
    );
    expectDate(peak, '8 contributions reported.');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(pageButtonFocus(later, 'Later weeks').hasPrimaryFocus, isTrue);
    expect(tester.widget<Text>(range).data, isNot(oldestRange));
    await pressPage(earlier, 'Earlier weeks');
    expect(tester.widget<Text>(range).data, oldestRange);
    expect(pageButtonFocus(later, 'Later weeks').hasPrimaryFocus, isTrue);
    await pressPage(latest, 'Latest weeks');
    expect(pageButtonFocus(earlier, 'Earlier weeks').hasPrimaryFocus, isTrue);
    expect(tester.widget<Text>(range).data, newest);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(pageButtonFocus(earlier, 'Earlier weeks').hasPrimaryFocus, isTrue);
    expect(tester.widget<Text>(range).data, isNot(newest));
    await pressPage(later, 'Later weeks');
    expect(pageButtonFocus(earlier, 'Earlier weeks').hasPrimaryFocus, isTrue);
    expect(tester.widget<Text>(range).data, newest);
    expectDate(peak, '8 contributions reported.');
    expect(requests(), before);
    await tap(show);
    expect(tester.widget<Text>(range).data, older);

    await openPicker();
    expect(tester.widget<DatePickerDialog>(picker).initialDate, peak);
    final pickerL10n = MaterialLocalizations.of(tester.element(picker));
    await tap(
      inPicker(find.widgetWithText(TextButton, pickerL10n.cancelButtonLabel)),
    );
    await tap(inInspector('Next day'));
    expectDate(zero, '0 contributions reported.');
    expect(
      marked('Inspected day. No contributions on 2026-02-11'),
      findsOneWidget,
    );
    await tap(inInspector('Next day'));
    expectDate(missing, 'No contribution data reported for this date.');
    expect(
      marked('Inspected day. No contribution data for 2026-02-12'),
      findsOneWidget,
    );
    await tap(inInspector('Previous day'));
    expectDate(zero, '0 contributions reported.');
    await tap(inInspector('Next day'));
    await openPicker();
    final l10n = MaterialLocalizations.of(tester.element(picker));
    await tap(
      inPicker(find.widgetWithText(TextButton, l10n.cancelButtonLabel)),
    );
    expectDate(missing, 'No contribution data reported for this date.');
    expect(requests(), before);
    await prefs.reload();
    expect(prefs.getString(periodKey), 'lastYear');

    await tap(find.widgetWithText(ChoiceChip, 'This Week'));
    expect(oldest, findsNothing);
    jumpToOldest();
    await tester.pumpAndSettle();
    expect(oldest, findsNothing);
    expect(inInspector('Choose date'), findsOneWidget);
    expect(both, findsNothing);
    await openPicker(first: true);
    expect(
      tester.widget<DatePickerDialog>(picker).firstDate,
      DateTime(2026, 3, 16),
    );
    await selectDay(currentZero);
    expectDate(currentZero, '0 contributions reported.');
    final clear = inInspector('Clear date');
    final staleClear = tester
        .widget<TextButton>(
          find.ancestor(of: clear, matching: find.byType(TextButton)),
        )
        .onPressed!;
    final next = inInspector('Next day');
    final previous = inInspector('Previous day');
    FocusNode buttonFocus(Finder label) => Focus.of(tester.element(label));
    final nextNode = buttonFocus(next);
    final previousNode = buttonFocus(previous);
    nextNode.requestFocus();
    await tester.pumpAndSettle();
    expect(nextNode.hasPrimaryFocus, isTrue);

    Future<void> pressFocusedDay() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    await pressFocusedDay();
    expectDate(fetched, '2 contributions reported.');
    expect(
      tester
          .widget<TextButton>(
            find.ancestor(of: next, matching: find.byType(TextButton)),
          )
          .onPressed,
      isNull,
    );
    expect(previousNode.hasPrimaryFocus, isTrue);
    staleClear();
    await tester.pumpAndSettle();
    expectDate(fetched, '2 contributions reported.');
    expect(previousNode.hasPrimaryFocus, isTrue);
    await pressFocusedDay();
    expectDate(currentZero, '0 contributions reported.');
    expect(previousNode.hasPrimaryFocus, isTrue);
    await pressFocusedDay();
    expectDate(
      DateTime(2026, 3, 16),
      'No contribution data reported for this date.',
    );
    expect(
      tester
          .widget<TextButton>(
            find.ancestor(of: previous, matching: find.byType(TextButton)),
          )
          .onPressed,
      isNull,
    );
    expect(nextNode.hasPrimaryFocus, isTrue);
    await pressFocusedDay();
    expectDate(currentZero, '0 contributions reported.');
    final clearNode = buttonFocus(clear);
    clearNode.requestFocus();
    await tester.pumpAndSettle();
    expect(clearNode.hasPrimaryFocus, isTrue);
    final clearSemantics = tester.ensureSemantics();
    try {
      await tester.pump();
      final fullDate = MaterialLocalizations.of(tester.element(inspector))
          .formatFullDate(currentZero);
      final previous = tester.getSemantics(
        find.bySemanticsLabel('$fullDate. 0 contributions reported.'),
      );
      await pressFocusedDay();
      final cleared = find.bySemanticsLabel(
        'No date selected. Choose any date in this period.',
      );
      expect(cleared, findsOneWidget);
      final announcement = tester.getSemantics(cleared);
      expect(announcement.flagsCollection.isLiveRegion, isTrue);
      expect(announcement.id, previous.id);
    } finally {
      clearSemantics.dispose();
    }
    expect(clear, findsNothing);
    final choose = inInspector('Choose date');
    expect(buttonFocus(choose).hasPrimaryFocus, isTrue);
    await pressFocusedDay();
    expect(picker, findsOneWidget);
    await selectDay(currentZero);
    expectDate(currentZero, '0 contributions reported.');
    expect(requests(), before);

    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        fetchedAt: fetched,
        dailyCounts: const {'2026-03-17': 3, '2026-03-18': 2},
      );
    await tap(find.text('Retry calendar refresh'));
    await waitUntil(
      () => !integration.state.isBusy && !integration.state.isContributionSaved,
      'same-account refresh',
    );
    expectDate(currentZero, '3 contributions reported.');
    // The same date is selected, but this callback came from the old
    // saved snapshot and must not clear a newer loaded inspection.
    staleClear();
    await tester.pumpAndSettle();
    expectDate(currentZero, '3 contributions reported.');
    expect(inInspector('Based on loaded calendar'), findsOneWidget);
    expect(requests(), [for (final n in before) n + 1]);

    // Simulate account cleanup while the date-only dialog is visible. It
    // must not apply the old result to any route or show old calendar counts.
    await openPicker();
    integration.add(const IntegrationDisconnectRequested());
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'disconnect during chooser',
    );
    expect(inspector, findsNothing);
    await selectDay(currentZero);
    expect(inspector, findsNothing);
    expect(find.text('3 contributions reported.'), findsNothing);
    expect(requests(), [for (final n in before) n + 1]);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
