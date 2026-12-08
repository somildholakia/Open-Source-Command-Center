import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opensource_command_center/core/theme/app_theme.dart';
import 'package:opensource_command_center/features/contributions/presentation/widgets/contributions_calendar.dart';

import '../../../../support/text_contrast_test_helpers.dart';

void main() {
  testWidgets(
    'announces saved dates, observed zeros, and future dates distinctly',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ContributionsCalendar(
                isSaved: true,
                weeks: [
                  [
                    ContributionDayData(date: DateTime(2026, 10, 1), count: 0),
                    ContributionDayData(
                      date: DateTime(2026, 10, 2),
                      count: 0,
                      status: ContributionDayStatus.missing,
                    ),
                    ContributionDayData(
                      date: DateTime(2026, 10, 3),
                      count: 0,
                      status: ContributionDayStatus.future,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
        expect(find.text('SAVED'), findsOneWidget);
        expect(find.text('LIVE'), findsNothing);
        expect(
          find.bySemanticsLabel('No contributions on 2026-10-01'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('No contribution data for 2026-10-02'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('2026-10-03 (future date)'),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('daily counts separates zero, missing and padding at 200% text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final semantics = tester.ensureSemantics();
    try {
      final entries = [
        (ContributionDayStatus.observed, 1, '1 contribution'),
        (ContributionDayStatus.observed, 0, '0 contributions'),
        (ContributionDayStatus.missing, 0, 'No data for this day'),
        (ContributionDayStatus.outsidePeriod, 0, 'Outside selected period'),
        (ContributionDayStatus.future, 0, 'Future date'),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ContributionsCalendar(
                weeks: [
                  [
                    for (final (index, entry) in entries.indexed)
                      ContributionDayData(
                        date: DateTime(2026, 10, 1 + index),
                        count: entry.$2,
                        status: entry.$1,
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('View daily counts'));
      await tester.pumpAndSettle();
      final sheet = find.byKey(
        const ValueKey('daily-contribution-counts-sheet'),
      );
      final scroll = find.descendant(
        of: sheet,
        matching: find.byType(Scrollable),
      );
      expect(find.text('Synced calendar'), findsOneWidget);
      expect(find.text('2 of 3 dates reported on this page.'), findsOneWidget);
      for (final (index, entry) in entries.indexed) {
        final day = '2026-10-0${index + 1}';
        final row = find.byKey(ValueKey('daily-contributions-$day'));
        await tester.scrollUntilVisible(row, 140, scrollable: scroll);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: row, matching: find.text(entry.$3)),
          findsOneWidget,
        );
        final label = tester.getSemantics(row).getSemanticsData().label;
        expect(label, contains(entry.$3));
      }
      final position = tester.state<ScrollableState>(scroll).position;
      position.jumpTo(position.minScrollExtent);
      await tester.pumpAndSettle();
      final reportedOnly = find.widgetWithText(
        SwitchListTile,
        'Reported dates only',
      );
      await Scrollable.ensureVisible(
        tester.element(reportedOnly),
        alignment: .28,
      );
      await tester.pumpAndSettle();
      expect(reportedOnly.hitTestable(), findsOneWidget);
      await tester.tap(reportedOnly);
      await tester.pumpAndSettle();
      final observedZero = find.text('0 contributions');
      await tester.scrollUntilVisible(observedZero, 140, scrollable: scroll);
      await tester.pumpAndSettle();
      expect(observedZero, findsOneWidget);
      for (final hidden in entries.skip(2)) {
        expect(find.text(hidden.$3), findsNothing);
      }
      await tester.tap(find.byTooltip('Close daily counts'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
    testWidgets(
      'key matches shapes, ranges and contrast in ${theme.brightness}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final semantics = tester.ensureSemantics();
        try {
          const bands = [
            (0, '0', '0 contributions'),
            (1, '1–2', '1 to 2 contributions'),
            (3, '3–5', '3 to 5 contributions'),
            (6, '6–9', '6 to 9 contributions'),
            (10, '10+', '10 or more contributions'),
          ];
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ContributionsCalendar(
                    isSaved: true,
                    weeks: [
                      [
                        for (final (index, band) in bands.indexed)
                          ContributionDayData(
                            date: DateTime(2026, 10, 1 + index),
                            count: band.$1,
                          ),
                        ContributionDayData(
                          date: DateTime(2026, 10, 6),
                          count: 0,
                          status: ContributionDayStatus.missing,
                        ),
                        ContributionDayData(
                          date: DateTime(2026, 10, 7),
                          count: 0,
                          status: ContributionDayStatus.outsidePeriod,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
          Future<void> checkText(Finder target) async {
            await tester.ensureVisible(target);
            await tester.pumpAndSettle();
            expectReadableText(tester, target);
          }

          Color fill(Finder swatch) =>
              (tester
                          .widget<DecoratedBox>(
                            find
                                .descendant(
                                  of: swatch,
                                  matching: find.byType(DecoratedBox),
                                )
                                .first,
                          )
                          .decoration
                      as BoxDecoration)
                  .color!;
          final rangeLabel = find.text('Contributions per day');
          await checkText(rangeLabel);
          for (final (index, band) in bands.indexed) {
            final key = find.byKey(ValueKey('heatmap-key-level-$index'));
            await checkText(
              find.descendant(of: key, matching: find.text(band.$2)),
            );
            expect(tester.getSemantics(key).getSemanticsData().label, band.$3);
            final date = '2026-10-0${index + 1}';
            final cell = find.bySemanticsLabel(
              band.$1 == 0
                  ? 'No contributions on $date'
                  : '${band.$1} contribution${band.$1 == 1 ? '' : 's'} on $date',
            );
            expect(cell, findsOneWidget);
            expect(fill(key), fill(cell));
            for (final mark in [key, cell]) {
              final dots = find.descendant(
                of: mark,
                matching: find.byIcon(Icons.circle),
              );
              final diamond = find.descendant(
                of: mark,
                matching: find.byIcon(Icons.diamond_rounded),
              );
              expect(dots, findsNWidgets(index < 4 ? index : 0));
              expect(diamond, index == 4 ? findsOneWidget : findsNothing);
              for (final icon in tester.widgetList<Icon>(
                find.descendant(of: mark, matching: find.byType(Icon)),
              )) {
                expect(
                  colorContrast(icon.color!, fill(mark)),
                  greaterThanOrEqualTo(4.5),
                );
              }
            }
          }
          for (final label in [
            'SAVED',
            'Mon',
            '10/01',
            '?',
            '–',
            '? Missing data',
            '– Outside range or future',
          ]) {
            await checkText(find.text(label));
          }
          expect(tester.takeException(), isNull);
          for (final (weeks, label) in [
            (const <List<ContributionDayData>>[], 'LIVE'),
            (null, 'SAMPLE'),
          ]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: ContributionsCalendar(weeks: weeks),
                  ),
                ),
              ),
            );
            await checkText(find.text(label));
            expect(tester.takeException(), isNull);
          }
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  group('ContributionsCalendar', () {
    testWidgets('renders section header', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('Contribution Heatmap'), findsOneWidget);
    });

    testWidgets('renders SAMPLE label', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('SAMPLE'), findsOneWidget);
      expect(find.text('View daily counts'), findsNothing);
    });

    testWidgets('renders day labels', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Tue'), findsOneWidget);
      expect(find.text('Wed'), findsOneWidget);
      expect(find.text('Thu'), findsOneWidget);
      expect(find.text('Fri'), findsOneWidget);
      expect(find.text('Sat'), findsOneWidget);
      expect(find.text('Sun'), findsOneWidget);
    });

    testWidgets('renders week labels', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      expect(find.text('W1'), findsOneWidget);
      expect(find.text('W2'), findsOneWidget);
      expect(find.text('W3'), findsOneWidget);
      expect(find.text('W4'), findsOneWidget);
    });

    testWidgets('renders heatmap cells', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContributionsCalendar())),
      );

      // 4 weeks × 7 days = 28 cells
      expect(find.byType(Container), findsWidgets);
    });

    testWidgets('calls the peak a sample band, not an exact observation', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: ContributionsCalendar())),
        );
        expect(find.text('10+'), findsOneWidget);
        expect(
          find.bySemanticsLabel('10 or more contributions (sample band)'),
          findsOneWidget,
        );
        expect(find.text('? Missing data'), findsNothing);
      } finally {
        semantics.dispose();
      }
    });
  });
}
