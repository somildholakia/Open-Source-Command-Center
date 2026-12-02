import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives Flutter's lifecycle through the real app tree, not the operating
/// system's network state. Both Android and widget tests use synthetic data.
Future<void> simulateForegroundReturn(
  WidgetTester tester, {
  bool backgrounded = true,
}) async {
  final binding = tester.binding;
  if (binding.lifecycleState != AppLifecycleState.resumed) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  if (backgrounded) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  }
  binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
}
