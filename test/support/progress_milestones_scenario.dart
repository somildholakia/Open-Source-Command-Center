import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/bloc/intelligence_bloc.dart';
import 'package:opensource_command_center/features/progress/presentation/pages/progress_page.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _MilestoneAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'progress-milestone-fixture',
    displayName: 'Milestone fixture',
  );
}

/// Uses the real Progress navigation, cache restore, refresh and disconnect
/// controls. Only the account and provider transport are synthetic.
Future<void> exerciseProgressMilestones(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  final clock = DateTime(2026, 3, 15, 12);
  const username = 'fixture-milestones';
  const repo = Repository(
    id: 'zero-star-fixture',
    name: 'local-project',
    fullName: '$username/local-project',
    owner: username,
    url: '',
    stars: 0,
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
  await LocalSnapshotStore(prefs).write(
    accountId: 'github:$username',
    namespace: 'repositories',
    payload: {
      'items': ProviderSnapshotCodec.encodeRepositories([repo]),
    },
    schemaVersion: 1,
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    dataFailure: const NetworkUnavailable(),
    repositories: [repo],
    profile: const DeveloperProfile(
      id: username,
      username: username,
      displayName: 'Milestones fixture',
      avatarUrl: '',
      profileUrl: '',
    ),
  );
  final remove = Completer<void>();
  final card = find.byKey(const ValueKey('progress-level-milestones'));
  Finder inCard(String value) =>
      find.descendant(of: card, matching: find.text(value));
  Finder nav(String route) => find.byKey(ValueKey('navigation-$route'));
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];
  Future<void> waitUntil(bool Function() predicate, String label) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (predicate()) return;
    }
    fail('Milestones fixture did not reach $label');
  }

  Future<void> tap(Finder finder, {bool settle = true}) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    if (settle) await tester.pumpAndSettle();
  }

  List<DeveloperActivity> history(int count) => [
    for (var i = 0; i < count; i++)
      DeveloperActivity(
        id: 'merged-$i',
        type: DeveloperActivityType.pullRequestMerged,
        repository: repo.fullName,
        title: 'Fixture contribution $i',
        timestamp: clock.subtract(const Duration(days: 30)),
      ),
  ];

  final semantics = tester.ensureSemantics();
  try {
    await tester.pumpWidget(
      App(
        authService: _MilestoneAuth(),
        developerProvider: provider,
        progressionClock: () => clock,
      ),
    );
    final progressNav = nav('/progress');
    await waitUntil(() => progressNav.evaluate().isNotEmpty, 'navigation');
    final shell = tester.element(find.byType(MainShell));
    final progress = shell.read<IntelligenceBloc>();
    final integration = shell.read<IntegrationBloc>();
    await waitUntil(
      () => progress.state.isStale && !progress.state.busy,
      'offline snapshot restore',
    );
    expect(find.text('0 / 100 XP'), findsOneWidget);
    expect(find.text('XP progress unavailable'), findsNothing);
    await tap(progressNav);
    expect(inCard('Saved or incomplete progress'), findsOneWidget);
    expect(inCard('Next: Level 2 · RISING DEVELOPER'), findsOneWidget);
    expect(inCard('100 XP to go · 100 XP target'), findsOneWidget);
    final indicator = find.descendant(
      of: card,
      matching: find.byKey(const ValueKey('next-milestone-xp-progress')),
    );
    expect(indicator, findsOneWidget);
    final initialMeter = tester.widget<LinearProgressIndicator>(indicator);
    expect(initialMeter.value, 0);
    await tester.ensureVisible(indicator);
    await tester.pumpAndSettle();
    final initialSpeech = tester.getSemantics(indicator).getSemanticsData();
    expect(initialSpeech.label, 'XP progress toward Level 2: 0 of 100 XP');
    expect(initialSpeech.value, '0');
    expect(initialSpeech.minValue, '0');
    expect(initialSpeech.maxValue, '100');
    final before = requests();
    final path = inCard('View milestone path');
    await tap(path);
    expect(inCard('Current tracked XP: 0'), findsOneWidget);
    expect(inCard('Next · 100 XP'), findsOneWidget);
    expect(inCard('Upcoming · 1,000 XP'), findsOneWidget);
    expect(inCard('Upcoming · 2,100 XP'), findsOneWidget);
    await tester.ensureVisible(inCard('Next · 100 XP'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Level 2, RISING DEVELOPER. Next. 100 XP target.'),
      findsOneWidget,
    );
    await tester.ensureVisible(inCard('Upcoming · 1,000 XP'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Level 5, MAINTAINER. Upcoming. 1,000 XP target.'),
      findsOneWidget,
    );
    expect(requests(), before);

    provider
      ..dataFailure = null
      ..activities = history(8);
    final refresh = find.byTooltip('Refresh GitHub data');
    await tap(refresh);
    await waitUntil(
      () => inCard('Next: Level 5 · MAINTAINER').evaluate().isNotEmpty,
      'the next milestone after an explicit refresh',
    );
    final xp = progress.state.intelligence.level.totalXp;
    expect(xp, inInclusiveRange(100, 999));
    final digits = MaterialLocalizations.of(tester.element(card)).formatDecimal;
    expect(
      inCard('${digits(1000 - xp)} XP to go · 1,000 XP target'),
      findsOneWidget,
    );
    expect(inCard('Loaded progress'), findsOneWidget);
    final nextMeter = tester.widget<LinearProgressIndicator>(indicator);
    expect(nextMeter.value, closeTo(xp / 1000, .0001));
    await tester.ensureVisible(indicator);
    await tester.pumpAndSettle();
    final nextSpeech = tester.getSemantics(indicator).getSemanticsData();
    expect(
      nextSpeech.label,
      'XP progress toward Level 5: ${digits(xp)} of 1,000 XP',
    );
    expect(nextSpeech.value, '${xp * 100 ~/ 1000}');
    expect(nextSpeech.minValue, '0');
    expect(nextSpeech.maxValue, '100');
    expect(inCard('Reached · 100 XP'), findsOneWidget);
    expect(inCard('Next · 1,000 XP'), findsOneWidget);
    await tester.ensureVisible(inCard('Next · 1,000 XP'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Level 5, MAINTAINER. Next. 1,000 XP target.'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Level 5, MAINTAINER. Upcoming. 1,000 XP target.'),
      findsNothing,
    );
    expect(requests(), [for (final count in before) count + 1]);

    provider.activities = history(50);
    await tap(refresh);
    await waitUntil(
      () => inCard('All level milestones reached.').evaluate().isNotEmpty,
      'all three checkpoints reached',
    );
    expect(inCard('Reached · 2,100 XP'), findsOneWidget);
    expect(indicator, findsNothing);
    expect(inCard('Next: Level 5 · MAINTAINER'), findsNothing);
    expect(requests(), [for (final count in before) count + 2]);

    // An older activity window can lose event XP. Reached is not a badge.
    provider.activities = history(8);
    await tap(refresh);
    await waitUntil(
      () => inCard('Next: Level 5 · MAINTAINER').evaluate().isNotEmpty,
      'the next milestone after older XP leaves the activity window',
    );
    expect(inCard('All level milestones reached.'), findsNothing);
    expect(indicator, findsOneWidget);
    expect(requests(), [for (final count in before) count + 3]);

    provider.disconnectFailure = const NetworkUnavailable();
    provider.onDisconnect = () => remove.future;
    await tap(nav('/profile'));
    await tap(find.text('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'), settle: false);
    await tester.pump(const Duration(milliseconds: 300));
    await waitUntil(
      () => integration.state.isDisconnecting && provider.disconnectCalls == 1,
      'pending disconnect',
    );
    // Switch through the real navigation while cleanup is still pending.
    await tester.tap(progressNav);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ProgressPage), findsOneWidget);
    expect(card, findsNothing);
    remove.complete();
    await waitUntil(
      () => integration.state.needsDisconnectRetry,
      'credential cleanup retry',
    );
    expect(find.byType(ProgressPage), findsOneWidget);
    expect(card, findsNothing);
    await tap(nav('/'));
    expect(find.text('XP progress unavailable'), findsOneWidget);
    expect(find.text('0 / 100 XP'), findsNothing);
    expect(requests(), [for (final count in before) count + 3]);
    expect(tester.takeException(), isNull);
  } finally {
    semantics.dispose();
    if (!remove.isCompleted) remove.complete();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
