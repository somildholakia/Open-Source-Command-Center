import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'text_contrast_test_helpers.dart';

double activityTextContrast(WidgetTester tester, Finder target) =>
    paintedTextContrast(tester, target);

void expectReadableActivityText(WidgetTester tester, String label) =>
    expectReadableText(tester, find.text(label));

/// Finds an exact number inside the same Home metric as its caption.
Finder homeActivityMetricValue(
  WidgetTester tester,
  Finder caption,
  String value,
) {
  final contents = tester
      .element(caption)
      .findAncestorWidgetOfExactType<Column>()!;
  return find.descendant(
    of: find.byWidget(contents),
    matching: find.text(value),
  );
}
