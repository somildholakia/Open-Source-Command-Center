import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/domain/domain.dart';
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
Future<void> exerciseActivityTypePreference(WidgetTester tester) async {
  const username = 'fixture-filter';
  const account = 'github:$username';
  const localKey = 'activity_display_type_v1';
  const repository = '$username/telescope';
  const transientQuery = 'private-fixture-search-never-save';
  final today = DateTime(2026, 11, 29, 20);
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
      name: 'telescope',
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
      ),
      (
        'Saved review elsewhere',
        DeveloperActivityType.pullRequestReviewed,
        '$username/other',
      ),
      ('Saved telescope push', DeveloperActivityType.commitPushed, repository),
      ('Saved telescope issue', DeveloperActivityType.issueOpened, repository),
    ])
      DeveloperActivity(
        id: entry.$1,
        type: entry.$2,
        repository: entry.$3,
        title: entry.$1,
        timestamp: today,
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

  Future<void> typeQuery() async {
    await tester.ensureVisible(search);
    await tester.enterText(search, transientQuery);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(query(), transientQuery);
    expect(
      find.text('No loaded activities match your search and filters.'),
      findsOneWidget,
    );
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

  try {
    await startAndOpenActivity(const ValueKey('filter-first-root'));
    expect(selected('All'), isTrue);
    final before = requests();
    await tapVisible(chip('Commits'));
    await tapVisible(chip('Reviews'));
    expect(find.text('2 of 4 loaded activities'), findsOneWidget);
    await typeQuery();

    await tapVisible(nav('/'));
    await tapVisible(nav('/activity'));
    await until(
      () => selected('Reviews'),
      'remembered Reviews after switching tabs',
    );
    expect(query(), isEmpty);
    expect(find.text('2 of 4 loaded activities'), findsOneWidget);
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
    await tapVisible(chip('Issues'));
    expect(find.text('1 of 3 loaded activities'), findsOneWidget);
    await typeQuery();
    await expectPreference('reviews');
    await tapVisible(find.text('Clear repository filter'));
    expect(find.text('Showing loaded activity for $repository.'), findsNothing);
    expect(selected('Reviews'), isTrue);
    expect(query(), isEmpty);
    expect(find.text('2 of 4 loaded activities'), findsOneWidget);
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
    final afterRestart = requests();
    await typeQuery();
    await tapVisible(find.text('Reset activity filters'));
    expect(selected('All'), isTrue);
    expect(query(), isEmpty);
    expect(find.text('4 of 4 loaded activities'), findsOneWidget);
    await expectPreference(null);
    expect(requests(), afterRestart);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
