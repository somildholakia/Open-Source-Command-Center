import 'package:flutter_test/flutter_test.dart';

import 'text_contrast_test_helpers.dart';

double activityTextContrast(WidgetTester tester, Finder target) =>
    paintedTextContrast(tester, target);

void expectReadableActivityText(WidgetTester tester, String label) =>
    expectReadableText(tester, find.text(label));
