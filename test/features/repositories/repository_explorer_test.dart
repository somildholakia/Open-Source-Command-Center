import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/entities/repository.dart';
import 'package:opensource_command_center/features/repositories/presentation/widgets/repository_explorer.dart';
import 'package:opensource_command_center/features/repositories/presentation/widgets/repository_list.dart';

void main() {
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
    ),
  );

  Widget app(List<Repository> items, [String account = 'a']) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: RepositoryExplorer(key: ValueKey(account), repositories: items),
      ),
    ),
  );

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('explores beyond the preview, sorts, and paginates locally', (
    tester,
  ) async {
    await tester.pumpWidget(app(repos));
    expect(find.byType(RepositoryCard), findsNWidgets(3));
    await tap(tester, 'Explore 12 loaded repositories');
    expect(find.byType(RepositoryCard), findsNWidgets(10));
    await tap(tester, 'Show more repositories');
    expect(find.byType(RepositoryCard), findsNWidgets(12));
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
  });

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
      expect(find.textContaining('No matching repositories'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(find.byType(RepositoryCard), findsNWidgets(10));
      await tester.enterText(find.byType(TextField), 'private query');
      await tester.pumpWidget(app(repos, 'b'));
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(RepositoryCard), findsNWidgets(3));
      expect(tester.takeException(), isNull);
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
