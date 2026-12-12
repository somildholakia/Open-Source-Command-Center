import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/app_router.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/core/utils/time_ago.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/activity/presentation/pages/activity_page.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/auth/presentation/bloc/auth.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/integrations/presentation/widgets/github_connection_card.dart';
import 'package:opensource_command_center/features/profile/presentation/pages/profile_page.dart';
import 'package:opensource_command_center/features/repositories/presentation/pages/profile_repository_page.dart';
import 'package:opensource_command_center/features/repositories/presentation/widgets/repository_list.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activity_feed_test_helpers.dart';
import 'fake_developer_provider.dart';

const _uid = 'profile-repository-browser-fixture';

class _RepositoryBrowserAuth extends AuthService {
  final signOutGate = Completer<void>();

  @override
  UserModel get currentUser =>
      const UserModel(uid: _uid, displayName: 'Fixture');

  @override
  Future<void> signOut() async {
    await signOutGate.future;
    throw StateError('Synthetic sign-out failure');
  }
}

/// Actual Profile/Repositories/Activity routes and platform preferences.
/// The provider fixture makes no real GitHub requests.
Future<void> exerciseProfileRepositories(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const username = 'fixture-repository-alpha';
  const replacement = 'fixture-repository-bravo';
  const accountId = 'github:$username';
  final public = Repository(
    id: 'profile-public',
    name: 'docs-lab',
    fullName: '$username/docs-lab',
    owner: username,
    url: '',
    description: 'Project documentation and handbook',
    defaultBranch: 'release-candidate',
    language: 'Dart',
    stars: 1,
    updatedAt: DateTime.utc(2025, 1, 1, 12),
  );
  const private = Repository(
    id: 'profile-private',
    name: 'private-lab',
    fullName: '$username/private-lab',
    owner: username,
    url: '',
    description: 'Account-local private fork',
    language: 'Extended Language Name with Multiple Words for Layout',
    isPrivate: true,
    isFork: true,
    stars: 12,
    forks: 0,
  );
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
  await cache.write(
    accountId: accountId,
    namespace: 'repositories',
    payload: {
      'items': ProviderSnapshotCodec.encodeRepositories([public, private]),
    },
    schemaVersion: 1,
  );
  await cache.write(
    accountId: accountId,
    namespace: 'activity',
    payload: {
      'items': ProviderSnapshotCodec.encodeActivities([
        sampleActivity(
          id: 'profile-docs-event',
          title: 'Saved handbook change',
          repository: public.fullName,
        ),
        sampleActivity(
          id: 'profile-other-event',
          title: 'Saved unrelated change',
          repository: '$username/docs-lab-mirror',
        ),
      ]),
    },
    schemaVersion: 1,
  );
  // Align the device-wide display preference for deterministic test setup;
  // searches and filters never use this key or any other preferences key.
  await prefs.setString('repository_explorer_sort_v1', 'recent');
  final provider = FakeDeveloperProvider(
    connected: true,
    profile: sampleProfile(username: username),
    dataFailure: const RateLimited(),
    repositoryFailure: const NetworkUnavailable(),
  );
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];

  Future<void> waitUntil(bool Function() ready, String stage) async {
    for (var i = 0; i < 65; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
    }
    fail('Profile repository fixture did not reach $stage');
  }

  Future<void> tap(Finder finder) async {
    expect(finder, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(finder), alignment: .32);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final profileTab = find.byKey(const ValueKey('navigation-/profile'));
  final homeTab = find.byKey(const ValueKey('navigation-/'));
  final homeViewport = find.descendant(
    of: find.byKey(const ValueKey('dashboard-viewport')),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  Future<void> expectHomeRepositoryStatus(
    String caption,
    String detail, {
    required bool showRetry,
  }) async {
    final before = requests();
    await tap(homeTab);
    final body = find.text(detail);
    final viewport = tester.state<ScrollableState>(homeViewport).position;
    viewport.jumpTo(viewport.minScrollExtent);
    await tester.pump();
    final heading = find.text(caption);
    await tester.scrollUntilVisible(
      heading,
      210,
      maxScrolls: 45,
      scrollable: homeViewport,
    );
    expect(heading, findsOneWidget);
    await tester.scrollUntilVisible(
      body,
      170,
      maxScrolls: 15,
      scrollable: homeViewport,
    );
    await tester.pumpAndSettle();
    expect(body, findsOneWidget);
    expect(
      tester.getSemantics(body).getSemanticsData().flagsCollection.isLiveRegion,
      isTrue,
    );
    expect(
      find.widgetWithText(TextButton, 'Retry repository refresh'),
      showRetry ? findsOneWidget : findsNothing,
    );
    await tap(profileTab);
    expect(requests(), before);
  }

  final profile = find.byType(ProfilePage);
  final route = find.byType(ProfileRepositoryPage);
  final activity = find.byType(ActivityPage);
  final browse = find.widgetWithText(TextButton, 'Browse loaded repositories');
  final repositoryStatus = find.widgetWithText(
    TextButton,
    'View repository status',
  );
  void expectProfileRepositoryStatus(String caption) {
    final captionFinder = find.descendant(
      of: find.byKey(const ValueKey('profile-repositories')),
      matching: find.text(caption),
    );
    final data = tester.getSemantics(captionFinder).getSemanticsData();
    expect(data.flagsCollection.isLiveRegion, isTrue);
    expect(data.label, caption);
  }

  Finder explorerText(String text) =>
      find.descendant(of: route, matching: find.text(text));
  Finder githubAction(String label) => find.descendant(
    of: find.byType(GithubConnectionCard),
    matching: find.text(label),
  );
  final search = find.descendant(of: route, matching: find.byType(TextField));
  final back = find.byTooltip('Back');
  final repositoryScrollable = find
      .descendant(
        of: find.byKey(const ValueKey('profile-repository-viewport')),
        matching: find.byType(Scrollable),
      )
      .first;
  Future<void> revealOnRoute(Finder target) async {
    if (target.evaluate().isEmpty) {
      final position = tester
          .state<ScrollableState>(repositoryScrollable)
          .position;
      position.jumpTo(position.minScrollExtent);
      await tester.pump();
      await tester.scrollUntilVisible(
        target,
        160,
        scrollable: repositoryScrollable,
      );
    }
    expect(target, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(target), alignment: .32);
    await tester.pumpAndSettle();
  }

  Future<void> revealSearch() => revealOnRoute(search);

  final semantics = tester.ensureSemantics();
  final authService = _RepositoryBrowserAuth();
  final disconnectGate = Completer<void>();
  final firstRepositoryGate = Completer<void>();
  final savedRepositoryGate = Completer<void>();
  final retryFirstRepository = find.widgetWithText(
    OutlinedButton,
    'Retry GitHub refresh',
  );
  try {
    await tester.pumpWidget(
      App(authService: authService, developerProvider: provider),
    );
    final shell = find.byType(MainShell);
    await waitUntil(() => shell.evaluate().isNotEmpty, 'Home');
    final app = tester.element(shell);
    final integration = app.read<IntegrationBloc>();
    final auth = app.read<AuthBloc>();
    await waitUntil(
      () =>
          integration.state.hasRepositorySnapshot &&
          integration.state.failure is RateLimited &&
          !integration.state.isBusy,
      'saved repositories while provider is unavailable',
    );
    await tap(profileTab);
    expect(find.text('2 saved repositories'), findsOneWidget);
    expectProfileRepositoryStatus('2 saved repositories');
    expect(repositoryStatus, findsNothing);
    final initial = requests();
    await tap(browse);
    final networkReason = explorerText(
      'Could not refresh repositories. No network connection. Check your internet and try again.',
    );
    final rateReason = explorerText(
      'Could not refresh repositories. GitHub rate limit reached. Try again in a little while.',
    );
    final oldScope = tester.widget<ProfileRepositoryPage>(route).scope!;
    expect(oldScope.username, username);
    expect(explorerText('2 saved repositories'), findsOneWidget);
    expect(networkReason, findsOneWidget);
    expect(
      tester
          .widgetList<Semantics>(
            find.ancestor(of: networkReason, matching: find.byType(Semantics)),
          )
          .any((widget) => widget.properties.liveRegion == true),
      isTrue,
    );
    expect(rateReason, findsNothing);
    expect(retryFirstRepository, findsOneWidget);
    await revealOnRoute(explorerText('2 of 2 loaded repositories'));
    expect(explorerText('Back to recent repositories'), findsNothing);
    await revealSearch();
    await tester.tap(search);
    await tester.enterText(search, 'DART branch:RELEASE-CANDIDATE');
    await tester.pumpAndSettle();
    await revealOnRoute(explorerText('1 of 2 loaded repositories'));
    await revealOnRoute(explorerText(public.name));
    expect(explorerText(private.name), findsNothing);
    await revealSearch();
    expect(requests(), initial);
    await tester.enterText(
      search,
      'https://github.com/${username.toUpperCase()}/DOCS-LAB/?tab=readme#about',
    );
    await tester.pumpAndSettle();
    await revealOnRoute(explorerText('1 of 2 loaded repositories'));
    await revealOnRoute(explorerText(public.name));
    expect(explorerText(private.name), findsNothing);
    await revealSearch();
    await tester.enterText(
      search,
      'https://github.com.example/$username/docs-lab',
    );
    await tester.pumpAndSettle();
    await revealOnRoute(
      explorerText(
        'No matches in the loaded list. Try another name, description, or language.',
      ),
    );
    await revealSearch();
    expect(requests(), initial);
    await tester.enterText(search, 'LAB');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final stars = find.widgetWithText(ChoiceChip, 'Most stars');
    await tap(stars);
    await revealOnRoute(explorerText(private.name));
    final privateName = explorerText(private.name);
    expect(
      tester.getSemantics(privateName).label,
      contains('private-lab, private repository, fork'),
    );
    await revealOnRoute(explorerText('0'));
    expect(tester.getSemantics(explorerText('0')).label, contains('0 forks'));
    await revealOnRoute(explorerText('12'));
    expect(tester.getSemantics(explorerText('12')).label, contains('12 stars'));
    final languageLabel = explorerText(private.language);
    await revealOnRoute(languageLabel);
    final privateCard = find.ancestor(
      of: privateName,
      matching: find.byType(RepositoryCard),
    );
    final languageBounds = tester.getRect(languageLabel);
    final cardBounds = tester.getRect(privateCard);
    expect(languageBounds.left, greaterThanOrEqualTo(cardBounds.left));
    expect(languageBounds.right, lessThanOrEqualTo(cardBounds.right));
    expect(
      tester.getSemantics(languageLabel).label,
      contains(private.language),
    );
    await revealOnRoute(explorerText(public.name));
    expect(
      tester.getSemantics(explorerText(public.name)).label,
      contains('docs-lab, public repository'),
    );
    await revealOnRoute(explorerText('1'));
    expect(tester.getSemantics(explorerText('1')).label, contains('1 star'));
    final updated = find.descendant(
      of: route,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.semanticsLabel?.startsWith('Updated ') ?? false),
      ),
    );
    await revealOnRoute(updated);
    final localDate = public.updatedAt!.toLocal();
    final strings = MaterialLocalizations.of(tester.element(updated));
    final exactDate = 'Updated ${strings.formatFullDate(localDate)}';
    final spoken = tester.getSemantics(updated).label.split('\n');
    expect(spoken.where((line) => line.startsWith('Updated ')), [exactDate]);
    expect(tester.widget<Text>(updated).data, formatTimeAgo(localDate));
    final dateTooltip = find.ancestor(
      of: updated,
      matching: find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == exactDate,
      ),
    );
    expect(tester.widget<Tooltip>(dateTooltip).excludeFromSemantics, isTrue);
    await tester.longPress(dateTooltip);
    await tester.pumpAndSettle();
    expect(find.text(exactDate), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(exactDate), findsNothing);

    await revealOnRoute(explorerText(private.name));
    expect(
      find.descendant(
        of: privateCard,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              (widget.message?.startsWith('Updated ') ?? false),
        ),
      ),
      findsNothing,
    );
    expect(requests(), initial);
    final cards = find.descendant(
      of: route,
      matching: find.byType(RepositoryCard),
    );
    expect(
      tester.widgetList<RepositoryCard>(cards).first.repository.id,
      private.id,
    );
    final filterButton = find.widgetWithText(
      OutlinedButton,
      'Filter repositories',
    );
    await tap(filterButton);
    await tap(find.widgetWithText(ChoiceChip, 'Public only'));
    await tap(find.widgetWithText(TextButton, 'Cancel'));
    expect(
      tester.widget<OutlinedButton>(filterButton).focusNode!.hasFocus,
      isTrue,
    );
    expect(explorerText('Filters: Public only'), findsNothing);
    await tap(filterButton);
    await tap(find.widgetWithText(ChoiceChip, 'Public only'));
    await tap(find.widgetWithText(ChoiceChip, 'Forks only'));
    await tap(find.widgetWithText(FilledButton, 'Apply filters'));
    expect(
      tester.widget<OutlinedButton>(filterButton).focusNode!.hasFocus,
      isTrue,
    );
    const activeFiltersText = 'Filters: Public only, Forks only';
    const noMatchText =
        'No matches in the loaded list. Change the search or clear filters.';
    final activeFiltersLabel = explorerText(activeFiltersText);
    final emptyResult = explorerText(noMatchText);
    await revealOnRoute(activeFiltersLabel);
    expect(emptyResult, findsOneWidget);
    final activeFilterSemantics = tester
        .getSemantics(activeFiltersLabel)
        .getSemanticsData();
    expect(activeFilterSemantics.label, activeFiltersText);
    expect(activeFilterSemantics.flagsCollection.isLiveRegion, isFalse);
    final emptyResultSemantics = tester
        .getSemantics(emptyResult)
        .getSemanticsData();
    expect(emptyResultSemantics.label, noMatchText);
    expect(emptyResultSemantics.flagsCollection.isLiveRegion, isTrue);
    final clearType = find.widgetWithText(
      TextButton,
      'Clear repository type filter',
    );
    await revealOnRoute(clearType);
    expect(tester.getSize(clearType).height, greaterThanOrEqualTo(48));
    Future<void> clearWithKeyboard(Finder button, String label) async {
      await revealOnRoute(button);
      // Approach the clear button from sort, not filter-dialog dismissal,
      // so implicit focus history does not select the filter opener for us.
      final previous = Focus.of(tester.element(explorerText('Most stars')));
      previous.requestFocus();
      await tester.pumpAndSettle();
      expect(previous.hasPrimaryFocus, isTrue);
      final target = Focus.of(tester.element(explorerText(label)));
      target.requestFocus();
      await tester.pumpAndSettle();
      expect(target.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester.widget<OutlinedButton>(filterButton).focusNode!.hasPrimaryFocus,
        isTrue,
      );
    }

    await clearWithKeyboard(clearType, 'Clear repository type filter');
    await revealOnRoute(explorerText('Filters: Public only'));
    expect(tester.widget<TextField>(search).controller!.text, 'LAB');
    expect(tester.widget<ChoiceChip>(stars).selected, isTrue);
    expect(explorerText('1 of 2 loaded repositories'), findsOneWidget);
    expect(clearType, findsNothing);

    await tap(find.widgetWithText(OutlinedButton, 'Filter repositories'));
    await tap(find.widgetWithText(ChoiceChip, 'Forks only'));
    await tap(find.widgetWithText(FilledButton, 'Apply filters'));
    await clearWithKeyboard(
      find.widgetWithText(TextButton, 'Clear visibility filter'),
      'Clear visibility filter',
    );
    await revealOnRoute(explorerText('Filters: Forks only'));
    expect(explorerText('1 of 2 loaded repositories'), findsOneWidget);
    expect(tester.widget<TextField>(search).controller!.text, 'LAB');
    expect(tester.widget<ChoiceChip>(stars).selected, isTrue);
    expect(requests(), initial);

    await clearWithKeyboard(
      find.widgetWithText(TextButton, 'Clear repository filters'),
      'Clear repository filters',
    );
    await revealOnRoute(explorerText('2 of 2 loaded repositories'));
    expect(tester.widget<TextField>(search).controller!.text, 'LAB');
    await tap(find.widgetWithText(OutlinedButton, 'Filter repositories'));
    await tap(find.widgetWithText(ChoiceChip, 'Public only'));
    await tap(find.widgetWithText(ChoiceChip, 'Forks only'));
    await tap(find.widgetWithText(FilledButton, 'Apply filters'));
    final filterOpenerFocus = tester
        .widget<OutlinedButton>(filterButton)
        .focusNode!;
    final resetSearch = find.widgetWithText(
      TextButton,
      'Reset repository search and filters',
    );
    await revealOnRoute(resetSearch);
    expect(tester.getSize(resetSearch).height, greaterThanOrEqualTo(48));
    final sortFocus = Focus.of(tester.element(explorerText('Most stars')));
    sortFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(sortFocus.hasPrimaryFocus, isTrue);
    final resetFocus = Focus.of(
      tester.element(
        find.descendant(
          of: resetSearch,
          matching: find.text('Reset repository search and filters'),
        ),
      ),
    );
    resetFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(resetFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(filterOpenerFocus.hasPrimaryFocus, isTrue);
    await revealOnRoute(explorerText('2 of 2 loaded repositories'));
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.widget<ChoiceChip>(stars).selected, isTrue);
    final restoredCount = tester
        .getSemantics(explorerText('2 of 2 loaded repositories'))
        .getSemanticsData();
    expect(restoredCount.label, '2 of 2 loaded repositories');
    expect(restoredCount.flagsCollection.isLiveRegion, isTrue);
    expect(resetSearch, findsNothing);
    expect(requests(), initial);

    Future<void> updateSearchQuery(String query) async {
      await revealSearch();
      // Use the mounted field's editing path deterministically on Android.
      final field = tester.state<EditableTextState>(
        find.descendant(of: search, matching: find.byType(EditableText)),
      );
      field.userUpdateTextEditingValue(
        TextEditingValue(
          text: query,
          selection: TextSelection.collapsed(offset: query.length),
        ),
        SelectionChangedCause.keyboard,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, query);
    }

    await updateSearchQuery('LAB');
    await tap(filterButton);
    await tap(find.widgetWithText(ChoiceChip, 'Public only'));
    await tap(find.widgetWithText(FilledButton, 'Apply filters'));
    await revealOnRoute(explorerText('1 of 2 loaded repositories'));
    expect(explorerText('Filters: Public only'), findsOneWidget);
    expect(explorerText(private.name), findsNothing);

    await revealSearch();
    final clearSearch = find.descendant(
      of: search,
      matching: find.byTooltip('Clear search'),
    );
    final clearIcon = find.descendant(
      of: clearSearch,
      matching: find.byIcon(Icons.clear_rounded),
    );
    // Approach from the sort controls, not previous search focus history.
    final previous = Focus.of(tester.element(explorerText('Most stars')));
    previous.requestFocus();
    await tester.pumpAndSettle();
    expect(previous.hasPrimaryFocus, isTrue);
    final clearFocus = Focus.of(tester.element(clearIcon));
    clearFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(clearFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: search, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasPrimaryFocus,
      isTrue,
    );
    expect(clearSearch, findsNothing);
    expect(tester.widget<ChoiceChip>(stars).selected, isTrue);
    await revealOnRoute(explorerText('Filters: Public only'));
    expect(explorerText('1 of 2 loaded repositories'), findsOneWidget);
    expect(requests(), initial);

    await updateSearchQuery('LAB');
    final searchEditor = tester.widget<EditableText>(
      find.descendant(of: search, matching: find.byType(EditableText)),
    );
    searchEditor.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(searchEditor.focusNode.hasPrimaryFocus, isFalse);
    await tap(clearSearch);
    expect(searchEditor.controller.text, isEmpty);
    expect(searchEditor.focusNode.hasPrimaryFocus, isFalse);
    expect(tester.widget<ChoiceChip>(stars).selected, isTrue);
    await revealOnRoute(explorerText('Filters: Public only'));
    expect(explorerText('1 of 2 loaded repositories'), findsOneWidget);
    expect(requests(), initial);

    await updateSearchQuery('NO_MATCH');
    await revealOnRoute(
      explorerText(
        'No matches in the loaded list. Change the search or clear filters.',
      ),
    );
    await updateSearchQuery('LAB');
    final view = find.widgetWithText(TextButton, 'View activity');
    await revealOnRoute(view);
    final viewFocus = Focus.of(tester.element(explorerText('View activity')));
    viewFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(viewFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(activity, findsOneWidget);
    expect(
      find.text('Showing loaded activity for ${public.fullName}.'),
      findsOneWidget,
    );
    await revealActivityText(tester, 'Saved handbook change');
    expect(find.text('Saved handbook change').hitTestable(), findsOneWidget);
    expect(loadedActivityTitles(), ['Saved handbook change']);
    await tap(back);
    expect(route, findsOneWidget);
    expect(view, findsOneWidget);
    expect(viewFocus.hasPrimaryFocus, isTrue);
    await revealSearch();
    expect(tester.widget<TextField>(search).controller!.text, 'LAB');
    expect(tester.widget<ChoiceChip>(stars).selected, isTrue);
    await revealOnRoute(explorerText('Filters: Public only'));
    expect(requests(), initial);
    await tap(back);
    expect(profile, findsOneWidget);
    await tap(browse);
    await revealSearch();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(explorerText('Filters: Public only'), findsNothing);
    expect(tester.widget<ChoiceChip>(stars).selected, isTrue);
    expect(requests(), initial);

    provider
      ..dataFailure = null
      ..repositoryFailure = null
      ..repositories = [public, private]
      ..onFetch = () => savedRepositoryGate.future;
    await revealOnRoute(retryFirstRepository);
    expect(
      tester.getSize(retryFirstRepository).height,
      greaterThanOrEqualTo(48),
    );
    final savedRetryPosition = tester.getCenter(retryFirstRepository);
    await tester.tapAt(savedRetryPosition);
    await tester.tapAt(savedRetryPosition);
    await waitUntil(
      () => integration.state.isBusy,
      'explicit retry while the saved page remains visible',
    );
    await revealOnRoute(
      explorerText('Checking GitHub for updates. Showing saved repositories.'),
    );
    expect(explorerText('2 saved repositories'), findsOneWidget);
    expect(networkReason, findsNothing);
    expect(retryFirstRepository, findsNothing);
    provider.onFetch = null;
    savedRepositoryGate.complete();
    await waitUntil(
      () => !integration.state.isBusy && !integration.state.isRepositorySaved,
      'fresh repositories loaded on the same route',
    );
    await revealOnRoute(explorerText('2 loaded repositories'));
    expect(networkReason, findsNothing);
    expect(retryFirstRepository, findsNothing);
    expect(requests(), [for (final value in initial) value + 1]);
    await tap(back);

    // An explicit Profile refresh may fetch. Browsing a verified empty page
    // must not trigger an additional fetch or show a misleading empty search.
    provider.repositories = [];
    await tap(githubAction('Refresh'));
    await waitUntil(
      () =>
          !integration.state.isBusy &&
          integration.state.hasRepositorySnapshot &&
          integration.state.repositories.isEmpty,
      'explicitly loaded empty repository page',
    );
    await expectHomeRepositoryStatus(
      'NONE FOUND',
      'No repositories were reported in the loaded page.',
      showRetry: false,
    );
    expectProfileRepositoryStatus('No repositories in the loaded page');
    expect(browse, findsNothing);
    await tap(repositoryStatus);
    expect(explorerText('No repositories in the loaded page'), findsOneWidget);
    expect(
      explorerText(
        'The available GitHub page is empty. Viewing its status doesn’t refresh it.',
      ),
      findsOneWidget,
    );
    expect(networkReason, findsNothing);
    expect(rateReason, findsNothing);
    expect(retryFirstRepository, findsNothing);
    expect(search, findsNothing);
    expect(requests(), [for (final value in initial) value + 2]);
    await tap(back);

    await tap(githubAction('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'disconnect',
    );
    expect(browse, findsNothing);
    expect(repositoryStatus, findsNothing);
    provider
      ..profile = sampleProfile(username: replacement)
      ..dataFailure = const RateLimited();
    await tap(githubAction('Connect GitHub'));
    await waitUntil(
      () =>
          integration.state.connection?.account?.username == replacement &&
          integration.state.failure is RateLimited &&
          !integration.state.isBusy,
      'replacement account without any repository snapshot',
    );
    await expectHomeRepositoryStatus(
      'UNAVAILABLE',
      'Repository list unavailable. GitHub rate limit reached. Try again in a little while.',
      showRetry: true,
    );
    expectProfileRepositoryStatus('Repository list unavailable');
    final replaced = requests();
    expect(browse, findsNothing);
    await tap(repositoryStatus);
    expect(explorerText('Repository list unavailable'), findsOneWidget);
    expect(
      explorerText(
        'No repository page is available yet. Viewing its status doesn’t refresh it.',
      ),
      findsOneWidget,
    );
    expect(rateReason, findsOneWidget);
    expect(networkReason, findsNothing);
    expect(search, findsNothing);
    expect(find.byType(RepositoryCard), findsNothing);
    expect(requests(), replaced);

    const replacementRepo = Repository(
      id: 'profile-replacement',
      name: 'new-space',
      fullName: '$replacement/new-space',
      owner: replacement,
      url: '',
    );
    provider
      ..dataFailure = null
      ..repositories = [replacementRepo]
      ..onFetch = () => firstRepositoryGate.future;
    await revealOnRoute(retryFirstRepository);
    expect(
      tester.getSize(retryFirstRepository).height,
      greaterThanOrEqualTo(48),
    );
    final retryPosition = tester.getCenter(retryFirstRepository);
    await tester.tapAt(retryPosition);
    await tester.tapAt(retryPosition);
    await waitUntil(
      () => integration.state.isBusy,
      'explicit repository retry from the open route',
    );
    expect(explorerText('Checking for repositories…'), findsOneWidget);
    final pendingFirstPage = explorerText(
      'There is no saved repository page to show while GitHub is checked.',
    );
    expect(pendingFirstPage, findsOneWidget);
    expect(
      explorerText(
        'No repository page is available yet. Viewing its status doesn’t refresh it.',
      ),
      findsNothing,
    );
    expect(rateReason, findsNothing);
    expect(retryFirstRepository, findsNothing);
    expect(search, findsNothing);
    expect(find.byType(RepositoryCard), findsNothing);
    provider.onFetch = null;
    firstRepositoryGate.complete();
    await waitUntil(
      () =>
          !integration.state.isBusy &&
          integration.state.repositories.contains(replacementRepo),
      'replacement account’s own repository page',
    );
    expect(route, findsOneWidget);
    expect(explorerText('1 loaded repository'), findsOneWidget);
    expect(pendingFirstPage, findsNothing);
    expect(retryFirstRepository, findsNothing);
    await revealOnRoute(explorerText(replacementRepo.name));
    expect(explorerText(public.name), findsNothing);
    expect(explorerText(private.name), findsNothing);
    await tap(back);

    // Navigation restoration/replay is not allowed to substitute the new
    // identity for an old route. Transient extra never includes repo data.
    final router = GoRouter.of(tester.element(profile));
    unawaited(
      router.push<void>(AppRouter.profileRepositories, extra: oldScope),
    );
    await tester.pumpAndSettle();
    expect(explorerText('Open repositories from Profile'), findsOneWidget);
    expect(search, findsNothing);
    expect(find.byType(RepositoryCard), findsNothing);
    await tap(back);
    expect(profile, findsOneWidget);
    expect(requests(), [for (final count in replaced) count + 1]);

    // The already open browser may not reappear when app authentication
    // returns to the same user or GitHub returns to the same account.
    void expectRedacted() {
      expect(route, findsOneWidget);
      expect(explorerText('Open repositories from Profile'), findsOneWidget);
      expect(rateReason, findsNothing);
      expect(networkReason, findsNothing);
      expect(retryFirstRepository, findsNothing);
      expect(search, findsNothing);
      expect(find.byType(RepositoryCard), findsNothing);
    }

    await tap(browse);
    await revealOnRoute(explorerText(replacementRepo.name));
    auth.add(const AuthSignOutRequested());
    await waitUntil(() => auth.state is AuthSigningOut, 'sign-out pending');
    expectRedacted();
    authService.signOutGate.complete();
    await waitUntil(() => auth.state is AuthSignOutFailed, 'sign-out failed');
    expectRedacted();
    // Let the real sign-out error finish animating before pressing Dismiss.
    await tester.pumpAndSettle();
    final dismiss = find.widgetWithText(TextButton, 'Dismiss');
    expect(dismiss.hitTestable(), findsOneWidget);
    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    expectRedacted();
    auth.add(const AuthCheckRequested());
    await waitUntil(
      () =>
          auth.state is AuthAuthenticated &&
          !integration.state.isBusy &&
          integration.state.repositories.contains(replacementRepo),
      'same app identity',
    );
    expectRedacted();
    await tap(back);

    await tap(browse);
    await revealOnRoute(explorerText(replacementRepo.name));
    provider.onDisconnect = () => disconnectGate.future;
    integration.add(const IntegrationDisconnectRequested());
    await waitUntil(
      () => integration.state.isDisconnecting,
      'credential removal pending',
    );
    expectRedacted();
    disconnectGate.complete();
    await waitUntil(
      () => integration.state.phase == IntegrationPhase.disconnected,
      'credential removal finished',
    );
    integration.add(const IntegrationConnectRequested());
    await waitUntil(
      () =>
          integration.state.connection?.account?.username == replacement &&
          !integration.state.isBusy &&
          integration.state.repositories.contains(replacementRepo),
      'same GitHub account connected again',
    );
    expectRedacted();
    await tap(back);

    final beforeFreshBrowse = requests();
    await tap(browse);
    await revealOnRoute(explorerText(replacementRepo.name));
    expect(requests(), beforeFreshBrowse);
    expect(tester.takeException(), isNull);
  } finally {
    semantics.dispose();
    if (!authService.signOutGate.isCompleted) {
      authService.signOutGate.complete();
    }
    if (!disconnectGate.isCompleted) disconnectGate.complete();
    if (!firstRepositoryGate.isCompleted) firstRepositoryGate.complete();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
