import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/domain.dart';
import 'package:opensource_command_center/features/dashboard/presentation/widgets/repository_workload_section.dart';
import 'package:opensource_command_center/features/integrations/presentation/bloc/integration_bloc.dart';

import '../../../../support/fake_developer_provider.dart';

class _WorkloadBloc extends IntegrationBloc {
  _WorkloadBloc(List<Repository> repositories)
    : super(provider: FakeDeveloperProvider()) {
    emit(
      IntegrationState(
        phase: IntegrationPhase.connected,
        connection: ProviderConnectionRecord.connected(
          providerId: 'github',
          account: const ConnectedAccount(
            providerId: 'github',
            username: 'sample',
            avatarUrl: '',
            profileUrl: '',
          ),
        ),
        repositories: repositories,
        isRepositorySaved: true,
      ),
    );
  }
}

Repository repo(String name, int? count) => Repository(
  id: name,
  name: name,
  owner: 'sample',
  fullName: 'sample/$name',
  url: 'https://example.invalid',
  openIssues: count,
);

void main() {
  testWidgets(
    'shows sorted saved work, expands, and only opens GitHub on a user tap',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final bloc = _WorkloadBloc([
        repo('one', 1),
        repo('unknown', null),
        repo('nine', 9),
        repo('four', 4),
        repo('seven', 7),
      ]);
      addTearDown(bloc.close);
      final opened = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BlocProvider<IntegrationBloc>.value(
                value: bloc,
                child: RepositoryWorkloadSection(
                  openRepository: (url) async {
                    opened.add(url);
                    return false;
                  },
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('21 open issues and pull requests'), findsOneWidget);
      expect(
        find.text('4 of 5 loaded repositories reported counts.'),
        findsOneWidget,
      );
      expect(find.text('Saved repository data'), findsOneWidget);
      expect(find.text('sample/one'), findsNothing);
      expect(opened, isEmpty);
      final activity = find.byTooltip('View activity for sample/nine');
      expect(activity, findsOneWidget);
      expect(tester.getSize(activity).height, greaterThanOrEqualTo(48));
      expect(find.byTooltip('View activity for sample/unknown'), findsNothing);
      final top = find.byTooltip('Open sample/nine on GitHub');
      await tester.ensureVisible(top);
      await tester.tap(top);
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse('https://github.com/sample/nine')]);
      expect(
        find.text('Could not open GitHub on this device.'),
        findsOneWidget,
      );

      final more = find.text('Show more repositories');
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('sample/one'), findsOneWidget);
      expect(find.text('sample/unknown'), findsNothing);
      expect(opened, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('all-unreported coverage remains readable at 320 dp and 200%', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final bloc = _WorkloadBloc([repo('unknown', null)]);
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BlocProvider<IntegrationBloc>.value(
              value: bloc,
              child: const RepositoryWorkloadSection(),
            ),
          ),
        ),
      ),
    );
    expect(
      find.text(
        'No open-work counts are available for the loaded repositories.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('repository-workload-total')),
      findsNothing,
    );
    final details = find.widgetWithText(ExpansionTile, 'View count coverage');
    await tester.ensureVisible(details);
    expect(tester.getSize(details).height, greaterThanOrEqualTo(48));
    await tester.tap(details);
    await tester.pumpAndSettle();
    final missing = find.widgetWithText(ChoiceChip, 'Count unavailable (1)');
    expect(tester.widget<ChoiceChip>(missing).selected, isTrue);
    expect(tester.getSize(missing).height, greaterThanOrEqualTo(48));
    expect(find.text('sample/unknown'), findsOneWidget);
    expect(find.text('Not reported'), findsOneWidget);
    expect(find.text('0 open'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
