import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/app.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/auth/data/models/user_model.dart';
import 'package:opensource_command_center/features/integrations/presentation/widgets/github_authorization_prompt_card.dart';
import 'package:opensource_command_center/services/firebase/auth_service.dart';

import 'clipboard_test_helpers.dart';
import 'fake_developer_provider.dart';
import 'text_contrast_test_helpers.dart';

class _FixtureAuth extends AuthService {
  @override
  UserModel get currentUser => const UserModel(
    uid: 'github-prompt-fixture',
    email: 'fixture@example.invalid',
    displayName: 'Authorization Fixture',
  );
}

/// Exercises the actual Profile route with a synthetic authorization prompt.
/// The verification link is never opened, and no real token or device code exists.
Future<void> exerciseGithubAuthorizationPrompt(
  WidgetTester tester, {
  ({VoidCallback release, int Function() writes})? gatedCopy,
  ({VoidCallback release, int Function() launches})? gatedLaunch,
  bool rejectFirstLinkCopy = false,
}) async {
  final provider = FakeDeveloperProvider(
    connectFailure: const AuthenticationFailed(detail: 'cancelled'),
  );
  // Resolve the test gate normally. The provider throws in the app's own
  // async zone, rather than sending an error from the live test's zone.
  final authorization = Completer<void>();
  provider.onConnect = () => authorization.future;
  final semantics = tester.ensureSemantics();

  Future<void> reveal(Finder target) async {
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  Future<void> checkAction(Finder control, String label) async {
    await reveal(control);
    final size = tester.getSize(control);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    final visibleLabel = find.descendant(
      of: control,
      matching: find.text(label),
    );
    expect(
      tester.renderObject<RenderParagraph>(visibleLabel).didExceedMaxLines,
      isFalse,
    );
    expectReadableText(tester, visibleLabel);
    final node = tester.getSemantics(control).getSemanticsData();
    expect(node.label, label);
    expect(node.hasAction(SemanticsAction.tap), isTrue);
  }

  try {
    await tester.pumpWidget(
      App(authService: _FixtureAuth(), developerProvider: provider),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('navigation-/profile')));
    await tester.pumpAndSettle();
    final connect = find.text('Connect GitHub');
    await reveal(connect);
    await tester.tap(connect);
    await tester.pumpAndSettle();
    expect(provider.connectCalls, 1);

    final card = find.byType(GitHubAuthorizationPromptCard);
    expect(card, findsOneWidget);
    Finder inCard(Finder item) => find.descendant(of: card, matching: item);

    final expiration = inCard(
      find.text('This code expires — complete authorization in your browser.'),
    );
    await reveal(expiration);
    expectReadableText(tester, expiration);
    final shownCode = inCard(find.byType(SelectableText));
    await reveal(shownCode);
    expect(tester.widget<SelectableText>(shownCode).data, 'ABCD-1234');

    final copy = inCard(find.widgetWithText(TextButton, 'Copy device code'));
    final open = inCard(find.widgetWithText(OutlinedButton, 'Open GitHub'));
    final cancel = inCard(find.widgetWithText(TextButton, 'Cancel'));
    final copyLink = inCard(
      find.widgetWithText(TextButton, 'Copy verification link'),
    );
    await checkAction(copy, 'Copy device code');
    if (gatedCopy case final gate?) {
      final queuedLink = tester.widget<TextButton>(copyLink).onPressed!;
      try {
        await tester.tap(copy);
        queuedLink();
        await tester.pump();
        expect(gate.writes(), 1);
        expect(tester.widget<TextButton>(copy).onPressed, isNull);
        expect(tester.widget<TextButton>(copyLink).onPressed, isNull);
        final status = inCard(find.text('Copying to clipboard…'));
        await reveal(status);
        expect(
          tester.getSemantics(status).flagsCollection.isLiveRegion,
          isTrue,
        );
        expect(find.text('GitHub device code copied'), findsNothing);
      } finally {
        gate.release();
      }
    } else {
      await tester.tap(copy);
    }
    await tester.pumpAndSettle();
    expect(find.text('GitHub device code copied'), findsOneWidget);
    await expectClipboardText(tester, 'ABCD-1234');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await checkAction(open, 'Open GitHub');
    if (gatedLaunch case final gate?) {
      final queuedOpen = tester.widget<OutlinedButton>(open).onPressed!;
      try {
        await tester.tap(open);
        queuedOpen();
        await tester.pump();
        expect(gate.launches(), 1);
        expect(tester.widget<OutlinedButton>(open).onPressed, isNull);
        final pending = inCard(find.text('Opening GitHub…'));
        await reveal(pending);
        expect(
          tester.getSemantics(pending).flagsCollection.isLiveRegion,
          isTrue,
        );
      } finally {
        gate.release();
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not open GitHub.'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(open).onPressed, isNotNull);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    }
    if (rejectFirstLinkCopy) {
      await checkAction(copyLink, 'Copy verification link');
      await tester.tap(copyLink);
      await tester.pumpAndSettle();
      final failure = inCard(
        find.text('Could not copy. Check clipboard access and try again.'),
      );
      await reveal(failure);
      expect(tester.getSemantics(failure).flagsCollection.isLiveRegion, isTrue);
      expect(find.text('GitHub verification link copied'), findsNothing);
      await expectClipboardText(tester, 'ABCD-1234');
      await reveal(shownCode);
    }
    await checkAction(copyLink, 'Copy verification link');
    await tester.tap(copyLink);
    await tester.pumpAndSettle();
    expect(find.text('GitHub verification link copied'), findsOneWidget);
    await expectClipboardText(tester, 'https://github.com/login/device');
    expect(
      find.text('Could not copy. Check clipboard access and try again.'),
      findsNothing,
    );
    expect(provider.connectCalls, 1);
    expect(provider.fetchProfileCalls, 0);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await checkAction(cancel, 'Cancel');
    final queuedCancel = tester.widget<TextButton>(cancel).onPressed!;
    await tester.tap(cancel);
    queuedCancel();
    await tester.pumpAndSettle();
    expect(provider.cancelAuthorizationCalls, 1);
    final cancelling = inCard(find.text('Cancelling authorization…'));
    await reveal(cancelling);
    expect(
      tester.getSemantics(cancelling).flagsCollection.isLiveRegion,
      isTrue,
    );
    expect(tester.widget<TextButton>(cancel).onPressed, isNull);
    expect(tester.widget<TextButton>(copy).onPressed, isNull);
    expect(tester.widget<TextButton>(copyLink).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(open).onPressed, isNull);
    expect(tester.widget<SelectableText>(shownCode).data, 'ABCD-1234');
    authorization.complete();
    for (
      var attempt = 0;
      attempt < 30 && card.evaluate().isNotEmpty;
      attempt++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();

    expect(connect, findsOneWidget);
    expect(card, findsNothing);
    expect(copyLink, findsNothing);
    expect(provider.fetchProfileCalls, 0);
    expect(tester.takeException(), isNull);
  } finally {
    if (!authorization.isCompleted) authorization.complete();
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  }
}
