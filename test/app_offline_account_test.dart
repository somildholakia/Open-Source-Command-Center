import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/offline_account_scenario.dart';

void main() {
  testWidgets('offline startup, relaunch, retry, and account replacement', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await exerciseOfflineAccount(tester);
  });
}
