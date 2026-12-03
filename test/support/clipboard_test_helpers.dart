import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android clipboard reads may be briefly unavailable while the window gains
/// focus. Keep the tap single, and wait a bounded time for the exact value.
Future<void> expectClipboardText(WidgetTester tester, String expected) async {
  String? latest;
  for (var attempt = 0; attempt < 30; attempt++) {
    latest = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (latest == expected) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(latest, expected, reason: 'Clipboard did not receive the copied text');
}
