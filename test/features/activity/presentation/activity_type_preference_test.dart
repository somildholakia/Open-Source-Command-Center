import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/features/activity/presentation/activity_type_preference.dart';
import 'package:opensource_command_center/features/activity/presentation/widgets/activity_type_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const key = 'activity_display_type_v1';

  test(
    'only the last generic type survives overlapping writes and reads',
    () async {
      SharedPreferences.setMockInitialValues({});
      final commits = ActivityTypePreference.save(ActivityFilter.commits);
      final reviews = ActivityTypePreference.save(ActivityFilter.reviews);
      final restored = ActivityTypePreference.load();
      await Future.wait([commits, reviews]);
      expect(await restored, ActivityFilter.reviews);

      await ActivityTypePreference.save(ActivityFilter.all);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.containsKey(key), isFalse);
      expect(await ActivityTypePreference.load(), ActivityFilter.all);
    },
  );

  test('an unknown or malformed generic category falls back to All', () async {
    for (final value in ['future-filter', 4]) {
      SharedPreferences.setMockInitialValues({key: value});
      expect(await ActivityTypePreference.load(), ActivityFilter.all);
    }
  });
}
