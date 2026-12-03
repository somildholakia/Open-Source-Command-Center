import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/auth/presentation/bloc/auth.dart';
import 'package:opensource_command_center/features/auth/presentation/pages/splash_page.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';

import 'support/fake_developer_provider.dart';

class MockAuthService extends Mock implements AuthService {}

/// Holds the route on Splash without a production delay, so the preference
/// can be toggled while the artwork is still present.
class _HeldAuthBloc extends AuthBloc {
  _HeldAuthBloc(AuthService service) : super(authService: service);

  final received = <AuthEvent>[];

  @override
  void add(AuthEvent event) => received.add(event);
}

/// Waits for the Login page to appear by pumping frames incrementally.
Future<void> pumpUntilLoginPage(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.text('Login to Terminal').evaluate().isNotEmpty) {
      break;
    }
  }
}

/// Waits for the Home/Dashboard page to appear after login.
Future<void> pumpUntilHomePage(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.text('Hello, Developer!').evaluate().isNotEmpty) {
      break;
    }
  }
}

/// Flushes route notifications/layout without letting a timer fire.
Future<void> _showStartupRoute(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 5 && target.evaluate().isEmpty; i++) {
    await tester.pump();
  }
  expect(target, findsOneWidget);
}

void main() {
  late MockAuthService mockAuthService;

  final testUser = UserModel(
    uid: 'test_dev_uid',
    email: 'developer@example.com',
    displayName: 'Developer',
    createdAt: DateTime(2026, 1, 1),
  );

  setUp(() {
    mockAuthService = MockAuthService();
    // Default to unauthenticated on startup
    when(() => mockAuthService.currentUser).thenReturn(null);
    when(
      () => mockAuthService.signInWithEmailAndPassword(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => testUser);
    when(() => mockAuthService.signOut()).thenAnswer((_) async {});
  });

  void expectStaticStartup(WidgetTester tester) {
    final splash = find.byType(SplashPage);
    expect(splash, findsOneWidget);
    Finder inside(Type type) =>
        find.descendant(of: splash, matching: find.byType(type));
    final artworkFade = tester.widget<FadeTransition>(inside(FadeTransition));
    expect(artworkFade.opacity.value, 1);
    expect((artworkFade.child! as ScaleTransition).scale.value, 1);
    expect(inside(LinearProgressIndicator), findsNothing);
    expect(find.text('Checking your session…'), findsOneWidget);
  }

  testWidgets('normal startup checks a signed-out session without a timer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final initialTime = tester.binding.clock.now();
    await tester.pumpWidget(
      App(
        authService: mockAuthService,
        developerProvider: FakeDeveloperProvider(),
      ),
    );
    expect(find.byType(SplashPage), findsOneWidget);
    await tester.pump();
    verify(() => mockAuthService.currentUser).called(1);
    await _showStartupRoute(tester, find.text('Login to Terminal'));
    expect(tester.binding.clock.now(), initialTime);
    expect(find.text('Initialize Session'), findsOneWidget);
    await tester.pumpAndSettle();
    verifyNever(() => mockAuthService.currentUser);
  });

  testWidgets('normal startup restores the signed-in route without a timer', (
    tester,
  ) async {
    when(() => mockAuthService.currentUser).thenReturn(testUser);
    final initialTime = tester.binding.clock.now();
    await tester.pumpWidget(
      App(
        authService: mockAuthService,
        developerProvider: FakeDeveloperProvider(),
      ),
    );
    expect(find.byType(SplashPage), findsOneWidget);
    await tester.pump();
    verify(() => mockAuthService.currentUser).called(1);
    await _showStartupRoute(tester, find.text('Hello, Developer!'));
    expect(tester.binding.clock.now(), initialTime);
    expect(find.text('Login to Terminal'), findsNothing);
    await tester.pumpAndSettle();
    verifyNever(() => mockAuthService.currentUser);
  });

  testWidgets('OS reduced motion starts static and checks auth without delay', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(App(authService: mockAuthService));
    expectStaticStartup(tester);
    await tester.pump();
    verify(() => mockAuthService.currentUser).called(1);
    await tester.pumpAndSettle();
    expect(find.text('Login to Terminal'), findsOneWidget);
    verifyNever(() => mockAuthService.currentUser);
  });

  testWidgets('enabling reduced motion settles splash without rechecking', (
    tester,
  ) async {
    final auth = _HeldAuthBloc(mockAuthService);
    addTearDown(auth.close);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      BlocProvider<AuthBloc>.value(
        value: auth,
        child: const MaterialApp(home: SplashPage()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 48));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(auth.received, [isA<AuthCheckRequested>()]);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    expectStaticStartup(tester);
    await tester.pumpAndSettle();
    expect(auth.received, [isA<AuthCheckRequested>()]);
  });

  testWidgets('App logs in and renders Home on phone screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(App(authService: mockAuthService));
    await pumpUntilLoginPage(tester);

    // Enter login credentials (first TextFormField = email, last = password)
    await tester.enterText(
      find.byType(TextFormField).first,
      'developer@example.com',
    );
    await tester.pump();
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.pump();

    // Tap Login button
    await tester.tap(find.text('Initialize Session'));
    await pumpUntilHomePage(tester);

    // Verify home screen greeting
    expect(find.text('Hello, Developer!'), findsOneWidget);
    expect(find.text('Home'), findsWidgets);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Contributions'), findsOneWidget);
    expect(find.text('Progress'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('App navigates across tabs seamlessly on mobile after login', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(App(authService: mockAuthService));
    await pumpUntilLoginPage(tester);

    // Log in first
    await tester.enterText(
      find.byType(TextFormField).first,
      'developer@example.com',
    );
    await tester.pump();
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.pump();

    // ensure visible before tap
    await tester.ensureVisible(find.text('Initialize Session'));
    await tester.tap(find.text('Initialize Session'));
    await pumpUntilHomePage(tester);

    // Tap Activity tab
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(find.text('Activity Timeline'), findsOneWidget);

    // Tap Contributions tab
    await tester.tap(find.text('Contributions'));
    await tester.pumpAndSettle();
    expect(find.text('Contribution Analytics'), findsOneWidget);
    expect(find.text('Overview'), findsOneWidget);

    // Tap Progress tab
    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    // No GitHub connection: the Progress screen shows the connect CTA
    // instead of any (possibly fake) progression.
    expect(find.text('CONNECT GITHUB'), findsOneWidget);
    expect(find.text('Level 2'), findsNothing);

    // Tap Profile tab
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Developer'), findsOneWidget);
    expect(find.text('developer@example.com'), findsOneWidget);

    // Tap Home tab back
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.text('Hello, Developer!'), findsOneWidget);
  });

  testWidgets('App remains usable at a compact 320dp phone width', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(App(authService: mockAuthService));
    await pumpUntilLoginPage(tester);

    await tester.enterText(
      find.byType(TextFormField).first,
      'developer@example.com',
    );
    await tester.pump();
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.pump();
    await tester.ensureVisible(find.text('Initialize Session'));
    await tester.tap(find.text('Initialize Session'));
    await pumpUntilHomePage(tester);

    expect(find.text('Hello, Developer!'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'compact login and home');

    for (final tab in [
      'Activity',
      'Contributions',
      'Progress',
      'Profile',
      'Home',
    ]) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'compact $tab layout');
    }
  });

  testWidgets(
    'App renders side navigation rail on tablet / desktop screen after login',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(2048, 1536);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(App(authService: mockAuthService));
      await pumpUntilLoginPage(tester);

      // Log in
      await tester.enterText(
        find.byType(TextFormField).first,
        'developer@example.com',
      );
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).last, 'password123');
      await tester.pump();
      await tester.ensureVisible(find.text('Initialize Session'));
      await tester.tap(find.text('Initialize Session'));
      await pumpUntilHomePage(tester);

      // Verify Home screen on tablet
      expect(find.text('Hello, Developer!'), findsOneWidget);
      // SideNavRail renders a mini brand terminal icon on tablet/desktop.
      expect(find.byIcon(Icons.terminal_rounded), findsWidgets);

      // Navigate to Contributions tab via SideNavRail
      await tester.tap(find.text('Contributions'));
      await tester.pumpAndSettle();
      expect(find.text('Contribution Analytics'), findsOneWidget);
      expect(find.text('Pull Requests'), findsOneWidget);
    },
  );
}
