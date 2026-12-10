import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/auth/presentation/pages/login_page.dart';
import 'package:opensource_command_center/features/profile/presentation/pages/profile_page.dart';
import 'package:opensource_command_center/features/settings/presentation/pages/settings_page.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';

import 'fake_developer_provider.dart';
import 'text_contrast_test_helpers.dart';

class _SignOutFixture extends AuthService {
  UserModel? _user = const UserModel(
    uid: 'sign-out-fixture',
    email: 'sign-out@example.invalid',
    displayName: 'Sign-out Fixture',
  );
  final failFirst = Completer<void>();
  final failSecond = Completer<void>();
  final releaseThird = Completer<void>();
  var signOutCalls = 0;

  @override
  UserModel? get currentUser => _user;

  @override
  Future<void> signOut() async {
    if (++signOutCalls == 1) {
      await failFirst.future;
      throw StateError('Synthetic sign-out provider detail');
    }
    if (signOutCalls == 2) {
      await failSecond.future;
      throw StateError('Second synthetic sign-out provider detail');
    }
    await releaseThird.future;
    _user = null;
  }
}

/// The real router and screen controls; only the auth service is simulated.
Future<void> exerciseSignOut(WidgetTester tester) async {
  final auth = _SignOutFixture();
  addTearDown(() {
    if (!auth.failFirst.isCompleted) auth.failFirst.complete();
    if (!auth.failSecond.isCompleted) auth.failSecond.complete();
    if (!auth.releaseThird.isCompleted) auth.releaseThird.complete();
  });

  Future<void> tap(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  await tester.pumpWidget(
    App(authService: auth, developerProvider: FakeDeveloperProvider()),
  );
  await tester.pumpAndSettle();
  expect(find.byType(MainShell), findsOneWidget);

  final profileTab = find.byKey(const ValueKey('navigation-/profile'));
  final settings = find.byType(SettingsPage);
  final profile = find.byType(ProfilePage);
  final login = find.byType(LoginPage);
  final signOut = find.widgetWithText(OutlinedButton, 'Sign Out');
  final pending = find.widgetWithText(OutlinedButton, 'Signing out…');
  final header = find.text('Signing out…');
  final failure = find.text('Could not sign out. Please try again.');

  await tap(profileTab);
  await tap(find.text('Settings'));
  expect(settings, findsOneWidget);
  await tester.ensureVisible(signOut);
  await tester.pumpAndSettle();
  final center = tester.getCenter(signOut.hitTestable());
  await tester.tapAt(center);
  await tester.tapAt(center);
  await tester.pumpAndSettle();

  expect(pending, findsOneWidget);
  expect(auth.signOutCalls, 1, reason: 'Rapid taps start only one sign-out.');
  expect(tester.widget<OutlinedButton>(pending).onPressed, isNull);
  expectReadableText(tester, header);
  expect(find.text('No Settings'), findsNothing);
  expect(find.text('sign-out@example.invalid'), findsWidgets);
  expect(settings, findsOneWidget);
  expect(login, findsNothing);

  // Changing tabs must neither duplicate the operation nor fake a session
  // loss while the service is still pending.
  await tap(profileTab);
  expect(profile, findsOneWidget);
  expect(pending, findsOneWidget);
  expect(tester.widget<OutlinedButton>(pending).onPressed, isNull);
  expect(find.text('Sign-out Fixture'), findsOneWidget);
  expect(auth.signOutCalls, 1);

  auth.failFirst.complete();
  await tester.pumpAndSettle();
  expect(failure, findsOneWidget);
  expect(profile, findsOneWidget);
  expect(login, findsNothing);
  expect(
    find.textContaining('Synthetic sign-out provider detail'),
    findsNothing,
  );

  expect(tester.widget<OutlinedButton>(signOut).onPressed, isNotNull);
  final dismiss = find.widgetWithText(TextButton, 'Dismiss');
  final originalDismiss = tester.widget<TextButton>(dismiss).onPressed!;
  await tap(find.text('Retry sign-out'));
  expect(pending, findsOneWidget);
  expect(auth.signOutCalls, 2);
  auth.failSecond.complete();
  await tester.pumpAndSettle();
  expect(failure, findsOneWidget);
  originalDismiss();
  await tester.pumpAndSettle();
  expect(
    failure,
    findsOneWidget,
    reason: 'A queued Dismiss only belongs to the earlier failure.',
  );
  await tap(find.text('Retry sign-out'));
  expect(pending, findsOneWidget);
  expect(auth.signOutCalls, 3);
  await tap(find.byKey(const ValueKey('navigation-/')));
  expect(login, findsNothing);
  auth.releaseThird.complete();
  await tester.pumpAndSettle();
  expect(login, findsOneWidget);
  expect(find.byType(MainShell), findsNothing);
  expect(failure, findsNothing);
  expect(auth.signOutCalls, 3);
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}
