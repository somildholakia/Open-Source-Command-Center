import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:opensource_command_center/domain/entities/repository.dart';
import 'package:opensource_command_center/features/repositories/presentation/widgets/repository_explorer.dart';
import 'package:opensource_command_center/features/repositories/presentation/widgets/repository_list.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final repos = List.generate(
    12,
    (i) => Repository(
      id: '$i',
      name: 'Project ${(12 - i).toString().padLeft(2, '0')}',
      fullName: 'Org/project-${(12 - i).toString().padLeft(2, '0')}',
      owner: 'Org',
      url: '',
      language: i == 10 ? 'Dart' : 'Rust',
      description: i == 10 ? 'Mobile archive' : '',
      stars: i == 5 ? 99 : null,
      isPrivate: i.isOdd,
      isFork: i % 3 == 0,
    ),
  );

  Widget app(List<Repository> items, [String account = 'a']) => MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        slivers: [
          RepositoryExplorer(key: ValueKey(account), repositories: items),
        ],
      ),
    ),
  );

  final viewport = find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    if (target.evaluate().isEmpty) {
      tester.state<ScrollableState>(viewport).position.jumpTo(0);
      await tester.pump();
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'explores beyond the preview, lazily scrolls, and sorts locally',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 400);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app(repos));
      expect(find.byType(RepositoryCard), findsNWidgets(3));
      await tap(tester, 'Explore 12 loaded repositories');
      final last = find.widgetWithText(
        RepositoryCard,
        'Project 01',
        skipOffstage: false,
      );
      expect(last, findsNothing);
      await tester.scrollUntilVisible(last, 230, scrollable: viewport);
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(
        find.widgetWithText(RepositoryCard, 'Project 12', skipOffstage: false),
        findsNothing,
      );
      await tap(tester, 'Most stars');
      expect(
        tester
            .widget<RepositoryCard>(find.byType(RepositoryCard).first)
            .repository
            .id,
        '5',
      );
      await tap(tester, 'A–Z');
      expect(
        tester
            .widget<RepositoryCard>(find.byType(RepositoryCard).first)
            .repository
            .id,
        '11',
      );
      await tap(tester, 'Recent');
      expect(
        tester
            .widget<RepositoryCard>(find.byType(RepositoryCard).first)
            .repository
            .id,
        '0',
      );
      expect(repos.first.id, '0');
      await tap(tester, 'Back to recent repositories');
      expect(find.byType(RepositoryCard), findsNWidgets(3));
    },
  );

  testWidgets(
    'searches offline on a compact screen and resets for a new account',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app(repos));
      await tap(tester, 'Explore 12 loaded repositories');
      await tester.enterText(find.byType(TextField), '  DART   archive  ');
      await tester.pump();
      expect(find.text('1 of 12 loaded repositories'), findsOneWidget);
      expect(
        tester
            .widget<RepositoryCard>(find.byType(RepositoryCard))
            .repository
            .id,
        '10',
      );
      await tester.enterText(find.byType(TextField), 'unmatched');
      await tester.pump();
      expect(find.byType(RepositoryCard), findsNothing);
      expect(
        find.textContaining('No matches in the loaded list.'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(find.text('12 of 12 loaded repositories'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'private query');
      await tester.pumpWidget(app(repos, 'b'));
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(RepositoryCard), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('remembers only sort, even with an invalid previous preference', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'repository_explorer_sort_v1': 9});
    await tester.pumpWidget(app(repos));
    await tap(tester, 'Explore 12 loaded repositories');
    final recent = find.widgetWithText(ChoiceChip, 'Recent');
    expect(tester.widget<ChoiceChip>(recent).selected, isTrue);

    await tap(tester, 'A–Z');
    await tester.enterText(find.byType(TextField), 'private query');
    await tester.pumpAndSettle();
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    expect(preferences.getKeys(), {'repository_explorer_sort_v1'});
    expect(preferences.getString('repository_explorer_sort_v1'), 'name');

    await tester.pumpWidget(app(repos, 'new-account'));
    expect(find.byType(TextField), findsNothing);
    expect(
      tester
          .widget<RepositoryCard>(find.byType(RepositoryCard).first)
          .repository
          .id,
      '0',
    );
    await tap(tester, 'Explore 12 loaded repositories');
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'A–Z'))
          .selected,
      isTrue,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'combines filters at 200% without persisting them and rejects a replaced explorer',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(app(repos));
      await tap(tester, 'Explore 12 loaded repositories');
      await tap(tester, 'A–Z');
      await tap(tester, 'Filter repositories');
      await tap(tester, 'Private only');
      await tap(tester, 'Forks only');
      await tap(tester, 'Apply filters');
      expect(find.text('2 of 12 loaded repositories'), findsOneWidget);
      expect(find.text('Filters: Private only, Forks only'), findsOneWidget);

      await tap(tester, 'Filter repositories');
      final selected = find.widgetWithText(ChoiceChip, 'Private only');
      expect(tester.widget<ChoiceChip>(selected).selected, isTrue);
      await tap(tester, 'Public only');
      await tap(tester, 'Cancel');
      expect(find.text('Filters: Private only, Forks only'), findsOneWidget);

      await tap(tester, 'Filter repositories');
      await tap(tester, 'Public only');
      await tester.pumpWidget(app(repos, 'replacement-account'));
      // The old dialog may remain over the same route, but its result cannot
      // select filters on the newly mounted explorer.
      await tap(tester, 'Apply filters');
      await tap(tester, 'Explore 12 loaded repositories');
      expect(find.text('12 of 12 loaded repositories'), findsOneWidget);
      expect(find.textContaining('Filters:'), findsNothing);
      expect(tester.takeException(), isNull);
      final preferences = await SharedPreferences.getInstance();
      await preferences.reload();
      expect(preferences.getKeys(), {'repository_explorer_sort_v1'});
      expect(preferences.getString('repository_explorer_sort_v1'), 'name');
    },
  );

  testWidgets('does not offer a redundant expanded view for small lists', (
    tester,
  ) async {
    await tester.pumpWidget(app(repos.take(2).toList()));
    expect(find.byType(RepositoryCard), findsNWidgets(2));
    expect(find.textContaining('loaded repositories'), findsNothing);
  });
}
