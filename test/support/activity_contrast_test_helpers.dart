import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

/// Samples the resolved text and painted fills used by the Activity route.
/// The targeted surfaces use solid or alpha-tinted BoxDecorations over the
/// Scaffold, with no image or gradient behind the tested labels.
double activityTextContrast(WidgetTester tester, Finder target) {
  final element = tester.element(target);
  final foreground = tester
      .renderObject<RenderParagraph>(target)
      .text
      .style!
      .color!;
  var colorBehind = Theme.of(element).scaffoldBackgroundColor;
  final nearerFills = <Color>[];
  var opacity = 1.0;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    if (widget is Opacity) {
      opacity *= widget.opacity;
    } else if (widget is DecoratedBox &&
        widget.position == DecorationPosition.background) {
      if (widget.decoration case BoxDecoration(color: final Color fill)) {
        if (fill.a == 1) {
          colorBehind = fill;
          return false;
        }
        nearerFills.add(fill);
      }
    } else if (widget is Scaffold) {
      colorBehind = widget.backgroundColor ?? colorBehind;
      return false;
    }
    return true;
  });
  for (final fill in nearerFills.reversed) {
    colorBehind = Color.alphaBlend(fill, colorBehind);
  }
  final painted = Color.alphaBlend(
    foreground.withValues(alpha: foreground.a * opacity),
    colorBehind,
  );
  final text = painted.computeLuminance();
  final surface = colorBehind.computeLuminance();
  return (math.max(text, surface) + 0.05) / (math.min(text, surface) + 0.05);
}

void expectReadableActivityText(WidgetTester tester, String label) {
  final target = find.text(label);
  expect(target.hitTestable(), findsOneWidget, reason: label);
  final contrast = activityTextContrast(tester, target);
  expect(
    contrast,
    greaterThanOrEqualTo(4.5),
    reason:
        '"$label" is ${contrast.toStringAsFixed(2)}:1, expected at least 4.5:1',
  );
}
