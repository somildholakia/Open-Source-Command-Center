import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/core/navigation/main_shell.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';

import 'fake_developer_provider.dart';

const _address = 'fixture@example.invalid';
const _pending = 'Sending reset link…';
const _success =
    'If an account exists for that email, a reset link has been sent.';
const _failure =
    'Could not send a reset email. Check your connection and try again.';

class _ResetFixture extends AuthService {
  final requests = <({String email, Completer<bool> result})>[];
  final signIns = <Completer<bool>>[];
  final signUps = <Completer<bool>>[];

  @override
  UserModel? get currentUser => null;

  @override
  Future<bool> sendPasswordResetEmail(String email) {
    final result = Completer<bool>();
    requests.add((email: email, result: result));
    return result.future;
  }

  @override
  Future<UserModel> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final result = Completer<bool>();
    signIns.add(result);
    if (!await result.future) throw StateError('Synthetic sign-in failure');
    return const UserModel(
      uid: 'password-reset-fixture',
      email: _address,
      displayName: 'Reset Fixture',
    );
  }

  @override
  Future<UserModel> signUpWithEmailAndPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final result = Completer<bool>();
    signUps.add(result);
    if (!await result.future) throw StateError('Synthetic sign-up failure');
    return UserModel(
      uid: 'sign-up-fixture',
      email: email,
      displayName: displayName ?? 'Sign-up Fixture',
    );
  }
}

/// Runs the real Login and Home routes; only auth and provider I/O are fake.
Future<void> exercisePasswordReset(WidgetTester tester) async {
  final auth = _ResetFixture();
  final github = FakeDeveloperProvider();
  addTearDown(() {
    for (final request in auth.requests) {
      if (!request.result.isCompleted) request.result.complete(false);
    }
    for (final result in auth.signIns) {
      if (!result.isCompleted) result.complete(false);
    }
  });

  await tester.pumpWidget(App(authService: auth, developerProvider: github));
  await tester.pumpAndSettle();
  final fields = find.byType(TextFormField);
  final reset = find.widgetWithText(TextButton, 'Forgot Password?');
  final pending = find.widgetWithText(TextButton, _pending);
  final semantics = tester.ensureSemantics();

  Future<void> reveal(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  Future<void> enter(Finder field, String value) async {
    await reveal(field);
    await tester.enterText(field, value);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  }

  Future<void> startReset({bool doubleTap = false}) async {
    await reveal(reset);
    final center = tester.getCenter(reset);
    await tester.tapAt(center);
    if (doubleTap) await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(pending, findsOneWidget);
    expect(tester.widget<TextButton>(pending).onPressed, isNull);
    final announcement = find.descendant(
      of: pending,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    );
    expect(announcement, findsOneWidget);
    expect(find.text(_success), findsNothing);
  }

  try {
    await enter(fields.first, 'not-an-email');
    await reveal(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    final email = fields.first;
    expect(
      find.descendant(
        of: email,
        matching: find.text('Please enter a valid email address'),
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: email, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
    expect(find.text('Please enter your password'), findsNothing);
    expect(auth.requests, isEmpty);

    await enter(fields.first, '  $_address  ');
    expect(find.text('Please enter a valid email address'), findsNothing);
    await startReset(doubleTap: true);
    expect(auth.requests.map((request) => request.email), [_address]);
    auth.requests.single.result.complete(false);
    await tester.pumpAndSettle();
    expect(find.text(_failure), findsOneWidget);
    expect(find.text(_success), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    final status = find.ancestor(
      of: find.text(_failure),
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    );
    expect(status, findsOneWidget);
    expect(find.text(_failure).hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    expect(status, findsOneWidget);

    await startReset();
    expect(find.text(_failure), findsNothing);
    expect(auth.requests, hasLength(2));
    auth.requests.last.result.complete(true);
    await tester.pumpAndSettle();
    expect(find.text(_success), findsOneWidget);
    expect(find.text(_failure), findsNothing);

    // Apply the text edit to the mounted field without depending on Android
    // IME connection timing after the status card moved the viewport.
    final mountedEmail = tester.widget<TextFormField>(email).controller!;
    mountedEmail.text = 'different@example.invalid';
    await tester.pumpAndSettle();
    expect(find.text(_success), findsNothing);
    await startReset();
    expect(auth.requests, hasLength(3));
    expect(auth.requests.last.email, 'different@example.invalid');
    mountedEmail.text = _address;
    await tester.pumpAndSettle();
    auth.requests.last.result.complete(true);
    await tester.pumpAndSettle();
    // Finishing a request for an earlier address must not imply the current one was sent.
    expect(find.text(_success), findsNothing);

    await startReset();
    expect(auth.requests, hasLength(4));
    await enter(fields.last, 'fixture-only-pass');
    await _exercisePasswordToggle(tester, fields.last, 'password');
    final signIn = find.text('Initialize Session');
    await reveal(signIn);
    final submitCenter = tester.getCenter(signIn);
    await tester.tapAt(submitCenter);
    await tester.tapAt(submitCenter);
    await tester.pump();
    expect(auth.signIns, hasLength(1));
    final signingIn = find.text('Signing in…');
    expect(signingIn, findsOneWidget);
    expect(signIn, findsNothing);
    final announcement = find.ancestor(
      of: signingIn,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    );
    expect(announcement, findsOneWidget);
    expect(find.byType(MainShell), findsNothing);
    auth.signIns.single.complete(false);
    await tester.pumpAndSettle();
    final signInProblem = find.text('Sign-in failed. Please try again.');
    expect(signInProblem.hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      find.ancestor(
        of: signInProblem,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 6));
    expect(signInProblem.hitTestable(), findsOneWidget);
    expect(signingIn, findsNothing);

    await reveal(signIn);
    await tester.tap(signIn);
    await tester.pump();
    expect(auth.signIns, hasLength(2));
    expect(signInProblem, findsNothing);
    auth.signIns.last.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(MainShell), findsOneWidget);

    // Completion from an older screen must not replace a signed-in state.
    auth.requests.last.result.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(MainShell), findsOneWidget);
    expect(find.text('Email Address'), findsNothing);
    expect(find.text(_success), findsNothing);
    expect(github.connectCalls, 0);
    expect(tester.takeException(), isNull);
  } finally {
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  }
  await _exerciseSignUpPending(tester);
}

bool _isPasswordMasked(WidgetTester tester, Finder field) {
  final editor = find.descendant(
    of: field,
    matching: find.byType(EditableText),
  );
  return tester.widget<EditableText>(editor).obscureText;
}

Future<void> _exercisePasswordToggle(
  WidgetTester tester,
  Finder field,
  String name, {
  Finder? otherField,
}) async {
  expect(_isPasswordMasked(tester, field), isTrue);
  final show = find.byTooltip('Show $name');
  await tester.ensureVisible(show);
  await tester.pumpAndSettle();
  expect(show.hitTestable(), findsOneWidget);
  await tester.tap(show);
  await tester.pumpAndSettle();

  expect(show, findsNothing);
  expect(_isPasswordMasked(tester, field), isFalse);
  if (otherField != null) {
    expect(_isPasswordMasked(tester, otherField), isTrue);
  }
  final hide = find.byTooltip('Hide $name');
  expect(hide.hitTestable(), findsOneWidget);
  await tester.tap(hide);
  await tester.pumpAndSettle();

  expect(hide, findsNothing);
  expect(show, findsOneWidget);
  expect(_isPasswordMasked(tester, field), isTrue);
}

Future<void> _exerciseSignUpPending(WidgetTester tester) async {
  final auth = _ResetFixture();
  final github = FakeDeveloperProvider();
  final semantics = tester.ensureSemantics();
  addTearDown(() {
    for (final result in auth.signUps) {
      if (!result.isCompleted) result.complete(false);
    }
  });

  Future<void> reveal(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  try {
    await tester.pumpWidget(App(authService: auth, developerProvider: github));
    await tester.pumpAndSettle();
    final createAccount = find.widgetWithText(TextButton, 'Create Account');
    await reveal(createAccount);
    await tester.tap(createAccount);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(4));
    const values = [
      'Synthetic Agent',
      _address,
      'fixture-only-pass',
      'fixture-only-pass',
    ];
    for (var i = 0; i < values.length; i++) {
      final field = fields.at(i);
      await reveal(field);
      await tester.enterText(field, values[i]);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
    }

    await _exercisePasswordToggle(
      tester,
      fields.at(2),
      'password',
      otherField: fields.at(3),
    );
    await _exercisePasswordToggle(
      tester,
      fields.at(3),
      'confirmation password',
      otherField: fields.at(2),
    );

    const termsLabel = 'I accept the Terms of Service & Privacy Policy';
    final terms = find.byType(CheckboxListTile);
    final termsText = find.text(termsLabel);
    final submit = find.text('Initialize New Agent');
    await reveal(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(auth.signUps, isEmpty);
    expect(
      find.text('Please accept the Terms of Service to continue'),
      findsOneWidget,
    );

    await reveal(termsText);
    var termsNode = tester.getSemantics(terms);
    expect(termsNode.label, termsLabel);
    expect(
      termsNode.getSemanticsData().flagsCollection.isChecked,
      CheckedState.isFalse,
    );
    expect(termsNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    await tester.tap(termsText);
    await tester.pumpAndSettle();
    termsNode = tester.getSemantics(terms);
    expect(
      termsNode.getSemanticsData().flagsCollection.isChecked,
      CheckedState.isTrue,
    );
    expect(
      find.text('Please accept the Terms of Service to continue'),
      findsNothing,
    );

    final confirmation = fields.at(3);
    await reveal(confirmation);
    final confirmationText = tester
        .widget<TextFormField>(confirmation)
        .controller!;
    // Set fixture text in the mounted form without a platform IME race.
    confirmationText.text = 'fixture-mismatched-pass';
    await tester.pump();
    await reveal(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(auth.signUps, isEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match'), findsOneWidget);

    await reveal(confirmation);
    confirmationText.text = values.last;
    await tester.pumpAndSettle();
    await reveal(submit);
    final center = tester.getCenter(submit);
    await tester.tapAt(center);
    await tester.tapAt(center);
    await tester.pump();
    expect(auth.signUps, hasLength(1));
    final pending = find.text('Creating account…');
    expect(pending, findsOneWidget);
    expect(submit, findsNothing);
    final announcement = find.ancestor(
      of: pending,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    );
    expect(announcement, findsOneWidget);
    expect(find.byType(MainShell), findsNothing);

    auth.signUps.single.complete(false);
    await tester.pumpAndSettle();
    expect(pending, findsNothing);
    final signUpProblem = find.text('Sign-up failed. Please try again.');
    expect(signUpProblem.hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      find.text('Sign-up failed. Please try again.', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: signUpProblem,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 6));
    expect(signUpProblem.hitTestable(), findsOneWidget);
    await reveal(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(auth.signUps, hasLength(2));
    expect(signUpProblem, findsNothing);
    expect(pending, findsOneWidget);

    auth.signUps.last.complete(true);
    await tester.pumpAndSettle();
    expect(pending, findsNothing);
    expect(find.byType(MainShell), findsOneWidget);
    expect(github.connectCalls, 0);
    expect(tester.takeException(), isNull);
  } finally {
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  }
}
