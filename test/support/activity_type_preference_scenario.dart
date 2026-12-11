import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/activity/domain/activity_date_filter.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _FilterAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'activity-filter-fixture',
    displayName: 'Filter fixture',
  );
}

/// Real Home → Activity navigation over a saved, synthetic feed. On Android,
/// the category is read back through platform SharedPreferences.
Future<void> exerciseActivityTypePreference(
  WidgetTester tester, {
  bool nativeActivityKeyboard = false,
  bool nativeClipboard = false,
}) async {
  const username = 'fixture-filter';
  const account = 'github:$username';
  const localKey = 'activity_display_type_v1';
  const repositoryName =
      'telescope-offline-activity-for-repositories-with-long-maintainer'
      '-and-review-workflow-names';
  const repository = '$username/$repositoryName';
  const transientQuery = 'private-fixture-search-never-save';
  final now = DateTime.now();
  DateTime dayBack(int days) => DateTime(now.year, now.month, now.day - days);
  final today = dayBack(0);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(localKey, 'unrecognized-old-value');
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
  final cache = LocalSnapshotStore(prefs);
  final repositories = [
    Repository(
      id: 'fixture-repo',
      name: repositoryName,
      fullName: repository,
      owner: username,
      url: '',
    ),
  ];
  final activity = [
    for (final entry in [
      (
        'Saved review in telescope',
        DeveloperActivityType.pullRequestReviewed,
        repository,
        today,
        true,
      ),
      (
        'Saved review elsewhere',
        DeveloperActivityType.pullRequestReviewed,
        '$username/other',
        dayBack(7),
        true,
      ),
      (
        'Saved telescope push',
        DeveloperActivityType.commitPushed,
        repository,
        dayBack(6),
        true,
      ),
      (
        'Saved telescope issue',
        DeveloperActivityType.issueOpened,
        repository,
        today,
        false,
      ),
      (
        'Future fixture review',
        DeveloperActivityType.pullRequestReviewed,
        repository,
        dayBack(-2),
        true,
      ),
      (
        'Previous fixture review',
        DeveloperActivityType.pullRequestReviewed,
        repository,
        dayBack(1),
        true,
      ),
    ])
      DeveloperActivity(
        id: entry.$1,
        type: entry.$2,
        repository: entry.$3,
        title: entry.$1,
        identifier: switch (entry.$1) {
          'Saved review in telescope' || 'Saved review elsewhere' => '#42',
          'Previous fixture review' => '#421',
          _ => null,
        },
        timestamp: entry.$4,
        timestampReported: entry.$5,
      ),
  ];
  await cache.write(
    accountId: account,
    namespace: 'repositories',
    payload: {'items': ProviderSnapshotCodec.encodeRepositories(repositories)},
    schemaVersion: 1,
  );
  await cache.write(
    accountId: account,
    namespace: 'activity',
    payload: {'items': ProviderSnapshotCodec.encodeActivities(activity)},
    schemaVersion: 1,
  );

  final provider = FakeDeveloperProvider(
    connected: true,
    dataFailure: const RateLimited(),
  );
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];
  Finder nav(String route) => find.byKey(ValueKey('navigation-$route'));
  Finder chip(String text) => find.widgetWithText(ChoiceChip, text);
  final search = find.widgetWithText(TextField, 'Search loaded activities');
  bool selected(String text) =>
      chip(text).evaluate().isNotEmpty &&
      tester.widget<ChoiceChip>(chip(text)).selected;
  String query() => tester.widget<TextField>(search).controller!.text;

  Future<void> until(bool Function() condition, String label) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (condition()) return;
    }
    fail('Activity did not reach $label');
  }

  Future<void> tapVisible(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> typeQuery({
    String value = transientQuery,
    String? nativeRequest,
    bool expectMatch = false,
    bool paste = false,
  }) async {
    // Clear through the real Activity control before entering a replacement.
    // The native path then sends actual Android keys, not TestTextInput's
    // cached Flutter injection client, which can lag after a popup closes.
    if (query().isNotEmpty) {
      await tapVisible(find.byTooltip('Clear activity search'));
      expect(query(), isEmpty);
    }
    await tester.ensureVisible(search);
    await tester.pumpAndSettle();
    expect(search.hitTestable(), findsOneWidget);
    if (nativeActivityKeyboard && nativeRequest != null) {
      await tapVisible(search);
      final input = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      await until(
        () => tester.widget<EditableText>(input).focusNode.hasFocus,
        'the native Activity search gaining focus',
      );
      debugPrint('OSCC Activity keyboard request: $nativeRequest');
      await until(
        () => query() == value,
        'Android keys entering $nativeRequest',
      );
      debugPrint('OSCC Activity keyboard confirmed: $nativeRequest');
      tester.widget<EditableText>(input).focusNode.unfocus();
      await tester.pumpAndSettle();
    } else if (nativeClipboard && paste) {
      await Clipboard.setData(ClipboardData(text: value));
      await tapVisible(search);
      final input = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      final editable = tester.state<EditableTextState>(input);
      await until(
        () => editable.widget.focusNode.hasFocus,
        'the native Activity search gaining focus for paste',
      );
      await editable.pasteText(SelectionChangedCause.toolbar);
      await until(() => query() == value, 'the pasted clipboard value');
      editable.widget.focusNode.unfocus();
      await tester.pumpAndSettle();
    } else {
      await tester.enterText(search, value);
      await until(() => query() == value, 'the typed search query');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }
    expect(query(), value);
    if (expectMatch) {
      expect(find.text('1 of 6 loaded activities'), findsOneWidget);
    } else {
      expect(
        find.text('No loaded activities match your search and filters.'),
        findsOneWidget,
      );
    }
  }

  Future<void> resetWithKeyboard(Finder label) async {
    await tester.ensureVisible(label);
    await tester.pumpAndSettle();
    final actionFocus = Focus.of(tester.element(label));
    actionFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(actionFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final searchFocus = tester
        .widget<EditableText>(
          find.descendant(of: search, matching: find.byType(EditableText)),
        )
        .focusNode;
    expect(searchFocus.hasPrimaryFocus, isTrue);
    searchFocus.unfocus();
    await tester.pumpAndSettle();
  }

  Finder dateState(String label) => find.text('Activity dates: $label');
  Future<void> chooseDate(String label) async {
    final picker = find.byTooltip('Filter loaded activity by date');
    await tester.ensureVisible(picker);
    expect(tester.getSize(picker).height, greaterThanOrEqualTo(48));
    await tapVisible(picker);
    await tapVisible(
      find.widgetWithText(PopupMenuItem<ActivityDateFilter>, label),
    );
    expect(dateState(label), findsOneWidget);
  }

  Future<void> startAndOpenActivity(Key rootKey) async {
    await tester.pumpWidget(
      App(
        key: rootKey,
        authService: _FilterAuth(),
        developerProvider: provider,
        progressionClock: () => today,
      ),
    );
    await until(
      () => nav('/activity').evaluate().isNotEmpty,
      'Home after a local start',
    );
    await tapVisible(nav('/activity'));
    await until(
      () =>
          find.text('Saved feed').evaluate().isNotEmpty &&
          chip('All').evaluate().isNotEmpty,
      'saved activity and type controls',
    );
    expect(
      find.text('Search and filters use loaded public events only.'),
      findsOneWidget,
    );
  }

  Future<void> expectPreference(String? expected) async {
    for (var attempt = 0; attempt < 20; attempt++) {
      await prefs.reload();
      if (prefs.get(localKey) == expected) break;
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(prefs.get(localKey), expected);
    expect(
      prefs.getKeys().any(
        (key) => prefs.get(key).toString().contains(transientQuery),
      ),
      isFalse,
    );
  }

  final semantics = tester.ensureSemantics();
  try {
    await startAndOpenActivity(const ValueKey('filter-first-root'));
    expect(selected('All'), isTrue);
    expect(dateState('All loaded'), findsOneWidget);
    final before = requests();
    await typeQuery(value: '$repository#42', expectMatch: true);
    final longReviewLink =
        'https://github.com/${repository.toUpperCase()}/pull/42'
        '?source=copy#issuecomment-123';
    expect(longReviewLink.indexOf('/pull/42'), greaterThan(100));
    await typeQuery(value: longReviewLink, expectMatch: true, paste: true);
    for (final tab in ['files', 'commits', 'checks']) {
      await typeQuery(
        value:
            'https://github.com/$repository/pull/42/$tab?source=copy#details',
        expectMatch: true,
        paste: true,
      );
    }
    await typeQuery(
      value: 'https://github.com/$repository/issues/42/files',
      paste: true,
    );
    await typeQuery(
      value: 'https://github.com/$repository/pull/42/files/unsupported',
      paste: true,
    );
    await typeQuery(
      value: 'https://github.com/$repository/issues/42',
      paste: true,
    );
    await typeQuery(
      value: 'https://github.com.example.org/$repository/pull/42',
      paste: true,
    );
    final touchSearchFocus = tester
        .widget<EditableText>(
          find.descendant(of: search, matching: find.byType(EditableText)),
        )
        .focusNode;
    expect(touchSearchFocus.hasPrimaryFocus, isFalse);
    await tapVisible(find.byTooltip('Clear activity search'));
    expect(query(), isEmpty);
    expect(touchSearchFocus.hasPrimaryFocus, isFalse);
    expect(requests(), before);
    final dateOpener = dateState('All loaded');
    await tester.ensureVisible(dateOpener);
    await tester.pumpAndSettle();
    final dateOpenerFocus = Focus.of(tester.element(dateOpener));
    dateOpenerFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(dateOpenerFocus.hasPrimaryFocus, isTrue);
    final recentDateOption = find.widgetWithText(
      PopupMenuItem<ActivityDateFilter>,
      'Last 7 days',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(recentDateOption, findsOneWidget);
    final allDateOption = find.widgetWithText(
      PopupMenuItem<ActivityDateFilter>,
      'All loaded',
    );
    void expectSelectedDate(Finder selected, Finder unselected) {
      expect(
        tester.getSemantics(selected).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(
        tester.getSemantics(unselected).flagsCollection.isSelected,
        Tristate.isFalse,
      );
      expect(
        find.descendant(of: selected, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
    }

    expectSelectedDate(allDateOption, recentDateOption);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(recentDateOption, findsNothing);
    expect(dateOpener, findsOneWidget);
    expect(dateOpenerFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tapVisible(recentDateOption);
    expect(dateState('Last 7 days'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectSelectedDate(recentDateOption, allDateOption);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      find.text('Uses local calendar dates. Undated events are excluded.'),
      findsOneWidget,
    );
    expect(dateOpenerFocus.hasPrimaryFocus, isTrue);
    expect(find.text('3 of 6 loaded activities'), findsOneWidget);
    expect(requests(), before);
    await tapVisible(chip('Commits'));
    expect(find.text('1 of 6 loaded activities'), findsOneWidget);
    await tapVisible(chip('Reviews'));
    expect(find.text('2 of 6 loaded activities'), findsOneWidget);
    await chooseDate('Today');
    expect(find.text('1 of 6 loaded activities'), findsOneWidget);
    await typeQuery(value: 'elsewhere', nativeRequest: 'initial');
    final editorFocus = tester
        .widget<EditableText>(
          find.descendant(of: search, matching: find.byType(EditableText)),
        )
        .focusNode;
    editorFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(editorFocus.hasPrimaryFocus, isTrue);
    await chooseDate('All loaded');
    expect(editorFocus.hasPrimaryFocus, isFalse);
    expect(query(), 'elsewhere');
    expect(find.text('1 of 6 loaded activities'), findsOneWidget);
    await chooseDate('Today');
    // Search survives the popup. Then re-enter the real field and replace
    // that query through Android's input path (or the widget-test equivalent).
    expect(query(), 'elsewhere');
    expect(
      find.text('No loaded activities match your search and filters.'),
      findsOneWidget,
    );
    await typeQuery(value: 'keyboardfixture', nativeRequest: 'replacement');

    final clearSearch = find.byTooltip('Clear activity search');
    await tester.ensureVisible(clearSearch);
    await tester.pumpAndSettle();
    final clearIcon = find.descendant(
      of: clearSearch,
      matching: find.byIcon(Icons.clear_rounded),
    );
    final clearFocus = Focus.of(tester.element(clearIcon));
    clearFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(clearFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(query(), isEmpty);
    expect(editorFocus.hasPrimaryFocus, isTrue);
    expect(selected('Reviews'), isTrue);
    expect(dateState('Today'), findsOneWidget);
    expect(find.text('1 of 6 loaded activities'), findsOneWidget);
    expect(requests(), before);
    editorFocus.unfocus();
    await tester.pumpAndSettle();

    await tapVisible(nav('/'));
    await tapVisible(nav('/activity'));
    await until(
      () => selected('Reviews'),
      'remembered Reviews after switching tabs',
    );
    expect(query(), isEmpty);
    expect(dateState('All loaded'), findsOneWidget);
    expect(find.text('4 of 6 loaded activities'), findsOneWidget);
    await expectPreference('reviews');

    await tapVisible(nav('/'));
    final shortcut = find.text('View activity');
    final home = find.descendant(
      of: find.byKey(const ValueKey('dashboard-viewport')),
      matching: find.byType(Scrollable),
    );
    if (shortcut.evaluate().isEmpty) {
      await tester.scrollUntilVisible(shortcut, 230, scrollable: home);
    }
    await tapVisible(shortcut);
    await until(
      () => find
          .text('Showing loaded activity for $repository.')
          .evaluate()
          .isNotEmpty,
      'repository activity',
    );
    expect(selected('All'), isTrue);
    expect(query(), isEmpty);
    expect(dateState('All loaded'), findsOneWidget);
    await tapVisible(chip('Issues'));
    expect(find.text('1 of 5 loaded activities'), findsOneWidget);
    final resetMatching = find.widgetWithText(
      TextButton,
      'Reset activity filters',
    );
    await resetWithKeyboard(find.text('Reset activity filters'));
    expect(selected('All'), isTrue);
    expect(find.text('5 of 5 loaded activities'), findsOneWidget);
    expect(
      find.text('Showing loaded activity for $repository.'),
      findsOneWidget,
    );
    expect(resetMatching, findsNothing);
    await expectPreference('reviews');
    await tapVisible(chip('Issues'));
    await chooseDate('Today');
    expect(
      find.text(
        'No loaded activities match the selected type and date filters.',
      ),
      findsOneWidget,
    );
    await chooseDate('Date not reported');
    expect(find.text('Only events without a reported date.'), findsOneWidget);
    expect(
      find.text('Uses local calendar dates. Undated events are excluded.'),
      findsNothing,
    );
    expect(find.text('1 of 5 loaded activities'), findsOneWidget);
    await typeQuery();
    await expectPreference('reviews');
    final clearRepository = find.widgetWithText(
      TextButton,
      'Clear repository filter',
    );
    final oldClear = tester.widget<TextButton>(clearRepository).onPressed!;
    await tapVisible(clearRepository);
    expect(find.text('Showing loaded activity for $repository.'), findsNothing);
    expect(selected('Reviews'), isTrue);
    expect(query(), isEmpty);
    expect(dateState('All loaded'), findsOneWidget);
    expect(find.text('4 of 6 loaded activities'), findsOneWidget);
    await chooseDate('Today');
    await typeQuery(value: 'later-query', paste: true);
    // A previously queued scope action must not reset the account-wide feed.
    oldClear();
    await tester.pumpAndSettle();
    expect(query(), 'later-query');
    expect(dateState('Today'), findsOneWidget);
    expect(selected('Reviews'), isTrue);
    expect(requests(), before);

    // Recreation gets the selection from preferences, not a retained route.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await startAndOpenActivity(const ValueKey('filter-second-root'));
    await until(
      () => selected('Reviews'),
      'restored Reviews in a fresh app root',
    );
    expect(query(), isEmpty);
    expect(dateState('All loaded'), findsOneWidget);
    final afterRestart = requests();
    await chooseDate('Date not reported');
    const emptyMessage =
        'No loaded activities match the selected type and date filters.';
    final empty = find.text(emptyMessage);
    await tester.ensureVisible(empty);
    await tester.pumpAndSettle();
    final emptySemantics = tester.getSemantics(empty).getSemanticsData();
    expect(emptySemantics.label, emptyMessage);
    expect(emptySemantics.flagsCollection.isLiveRegion, isTrue);
    await typeQuery();
    final emptyReset = find.text('Reset activity filters');
    await tester.ensureVisible(emptyReset);
    await tester.pumpAndSettle();
    final resetSemantics = tester.getSemantics(emptyReset).getSemanticsData();
    expect(resetSemantics.flagsCollection.isLiveRegion, isFalse);
    expect(resetSemantics.label, contains('Reset activity filters'));
    await resetWithKeyboard(emptyReset);
    expect(empty, findsNothing);
    final allResults = find.text('6 of 6 loaded activities');
    await tester.ensureVisible(allResults);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(allResults)
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
    expect(selected('All'), isTrue);
    expect(query(), isEmpty);
    expect(dateState('All loaded'), findsOneWidget);
    expect(find.text('6 of 6 loaded activities'), findsOneWidget);
    expect(resetMatching, findsNothing);
    await tapVisible(chip('Reviews'));
    await chooseDate('Last 7 days');
    expect(find.text('2 of 6 loaded activities'), findsOneWidget);
    await tester.ensureVisible(resetMatching);
    expect(tester.getSize(resetMatching).height, greaterThanOrEqualTo(48));
    await tapVisible(resetMatching);
    expect(selected('All'), isTrue);
    expect(dateState('All loaded'), findsOneWidget);
    expect(find.text('6 of 6 loaded activities'), findsOneWidget);
    expect(resetMatching, findsNothing);
    await expectPreference(null);
    expect(requests(), afterRestart);
    expect(tester.takeException(), isNull);
  } finally {
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
