import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/contributions/presentation/pages/contributions_page.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';
import 'package:opensource_command_center/services/cache/local_snapshot_store.dart';
import 'package:opensource_command_center/services/cache/provider_snapshot_codec.dart';
import 'package:opensource_command_center/services/connection/connection_store.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_developer_provider.dart';

class _ProfileCalendarAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'profile-summary-fixture',
    displayName: 'Calendar fixture',
  );
}

/// Real Profile-to-Contributions route using only on-device fixtures.
Future<void> exerciseProfileContributionSummary(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  const periodKey = 'contribution_display_period_v1';
  await prefs.setString(periodKey, 'thisMonth');
  const username = 'fixture-profile-calendar';
  const account = 'github:$username';
  final fetched = DateTime(2026, 5, 17, 12);
  const saved = <String, int>{
    '2024-02-02': 117, // Older than this summary's annual window.
    '2026-05-16': 0, // A known zero, not missing history.
    '2026-05-18': 79, // After its snapshot.
  };
  const fresh = <String, int>{
    '2024-02-02': 117,
    '2026-05-15': 0,
    '2026-05-16': 6,
    '2026-05-18': 79,
  };
  final connection = SharedPrefsConnectionStore(prefs);
  await connection.save(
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
    accountId: account,
    namespace: 'contributions',
    payload: ProviderSnapshotCodec.encodeContributions(
      ContributionSummary(dailyCounts: saved, fetchedAt: fetched),
    ),
    schemaVersion: 1,
  );

  DeveloperProfile profile(String name) => DeveloperProfile(
    id: name,
    username: name,
    displayName: '',
    avatarUrl: '',
    profileUrl: '',
  );
  final provider = FakeDeveloperProvider(
    connected: true,
    dataFailure: const RateLimited(),
    profile: profile(username),
  );
  List<int> requests() => [
    provider.fetchProfileCalls,
    provider.fetchRepositoriesCalls,
    provider.fetchActivityCalls,
    provider.fetchContributionsCalls,
  ];
  final card = find.byKey(const ValueKey('profile-contribution-summary'));
  Finder inCard(String label) =>
      find.descendant(of: card, matching: find.text(label));
  Finder nav(String route) => find.byKey(ValueKey('navigation-$route'));
  final action = inCard('Open contribution history');
  final statusAction = inCard('View calendar status');
  final calendar = find.byType(ContributionsPage);

  Future<void> until(bool Function() condition, String label) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (condition()) return;
    }
    fail('Profile calendar did not reach $label');
  }

  Future<void> reveal(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  Future<void> tap(Finder target) async {
    await reveal(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  try {
    await tester.pumpWidget(
      App(
        authService: _ProfileCalendarAuth(),
        developerProvider: provider,
        progressionClock: () => fetched,
      ),
    );
    await until(() => nav('/profile').evaluate().isNotEmpty, 'Home');
    final integration = tester.element(nav('/profile')).read<IntegrationBloc>();
    await tap(nav('/profile'));
    await until(
      () =>
          !integration.state.isBusy &&
          integration.state.failure is RateLimited &&
          inCard('Saved contribution calendar').evaluate().isNotEmpty,
      'saved source after its offline refresh settled',
    );
    final date = MaterialLocalizations.of(tester.element(card))
        .formatCompactDate;
    final start = date(DateTime(2025, 5, 17));
    final end = date(fetched);
    expect(inCard('Last 12 months: $start to $end'), findsOneWidget);
    expect(inCard('0 contributions'), findsOneWidget);
    expect(inCard('0 active days'), findsOneWidget);
    expect(inCard('1 reported calendar day'), findsOneWidget);
    expect(inCard('1 reported day with zero contributions'), findsOneWidget);
    expect(
      inCard('No observations in the available calendar range.'),
      findsNothing,
    );
    expect(inCard('196 contributions'), findsNothing);
    expect(tester.takeException(), isNull);
    final initial = requests();
    final label = find.ancestor(of: action, matching: find.byType(TextButton));
    await reveal(action);
    expect(tester.getSize(label).height, greaterThanOrEqualTo(48));
    final target = tester.getCenter(action);
    await tester.tapAt(target);
    await tester.tapAt(target);
    await tester.pumpAndSettle();
    expect(calendar, findsOneWidget);
    expect(card, findsNothing);
    expect(requests(), initial);
    final month = find.widgetWithText(ChoiceChip, 'This Month');
    await until(
      () =>
          month.evaluate().isNotEmpty &&
          tester.widget<ChoiceChip>(month).selected,
      'saved calendar display period',
    );
    await prefs.reload();
    expect(prefs.getString(periodKey), 'thisMonth');

    // One Back returns immediately; two fast taps did not stack two routes.
    await tap(find.byTooltip('Back'));
    expect(calendar, findsNothing);
    expect(card, findsOneWidget);
    expect(requests(), initial);

    await tap(action);
    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        dailyCounts: fresh,
        fetchedAt: fetched,
      );
    await tap(find.text('Retry calendar refresh'));
    await tap(find.byTooltip('Back'));
    await until(
      () => inCard('6 contributions').evaluate().isNotEmpty,
      'updated calendar',
    );
    expect(inCard('Loaded contribution calendar'), findsOneWidget);
    expect(inCard('1 active day'), findsOneWidget);
    expect(inCard('2 reported calendar days'), findsOneWidget);
    expect(requests(), [for (final counter in initial) counter + 1]);
    expect(tester.takeException(), isNull);

    provider.disconnectFailure = const CredentialRemovalFailed();
    await tap(find.text('Disconnect'));
    await tap(find.widgetWithText(FilledButton, 'Disconnect'));
    expect(find.text('Retry disconnect'), findsOneWidget);
    expect(card, findsNothing);
    provider.disconnectFailure = null;
    await tap(find.text('Retry disconnect'));
    final connect = find.widgetWithText(FilledButton, 'Connect GitHub');
    // Android preference removal runs on the platform asynchronously, even
    // after disconnect() was called and Flutter's visible frames settled.
    await until(
      () =>
          integration.state.phase == IntegrationPhase.disconnected &&
          connect.evaluate().isNotEmpty,
      'acknowledged disconnect and restored Connect GitHub action',
    );
    expect(card, findsNothing);
    expect(provider.disconnectCalls, 2);

    // A different connected account has no calendar, even though the
    // previous account had a fresh one. Never reuse or invent its totals.
    provider
      ..profile = profile('fixture-profile-next')
      ..dataFailure = const RateLimited();
    await tap(connect);
    await until(
      () =>
          inCard('Contribution calendar has not loaded.').evaluate().isNotEmpty,
      'missing calendar for a different account',
    );
    expect(connection.load()?.account?.username, 'fixture-profile-next');
    expect(inCard('6 contributions'), findsNothing);
    expect(inCard('0 contributions'), findsNothing);
    expect(inCard('1 reported day with zero contributions'), findsNothing);
    expect(inCard('Saved contribution calendar'), findsNothing);
    // A completed request with no observations is separate from a missing
    // calendar and from an explicitly reported zero.
    expect(action, findsNothing);
    await tap(statusAction);
    provider
      ..dataFailure = null
      ..contributions = ContributionSummary(
        dailyCounts: const {},
        fetchedAt: fetched,
      );
    await tap(find.text('Retry calendar refresh'));
    await tap(find.byTooltip('Back'));
    expect(inCard('Loaded contribution calendar'), findsOneWidget);
    expect(
      inCard('No observations in the available calendar range.'),
      findsOneWidget,
    );
    expect(inCard('0 contributions'), findsNothing);
    expect(inCard('1 reported day with zero contributions'), findsNothing);
    expect(action, findsNothing);
    expect(statusAction, findsOneWidget);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
