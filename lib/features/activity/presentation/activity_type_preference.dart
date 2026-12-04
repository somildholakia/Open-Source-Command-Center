import 'package:shared_preferences/shared_preferences.dart';

import 'widgets/activity_type_badge.dart';

/// Only the generic display category is a device preference. No search text,
/// account id, repository name, or event is retained here.
abstract final class ActivityTypePreference {
  static const _key = 'activity_display_type_v1';
  static Future<void>? _pendingWrite;

  static Future<ActivityFilter> load() async {
    // A tab can reopen while the previous instance's write is pending.
    final pending = _pendingWrite;
    if (pending != null) await pending;
    try {
      final preferences = await SharedPreferences.getInstance();
      final value = preferences.get(_key);
      return ActivityFilter.values.firstWhere(
        (filter) => filter.name == value,
        orElse: () => ActivityFilter.all,
      );
    } catch (_) {
      return ActivityFilter.all;
    }
  }

  static Future<void> save(ActivityFilter filter) {
    // Serialize across route instances as well as rapid successive taps.
    final previous = _pendingWrite;
    Future<void> write() async {
      if (previous != null) await previous;
      try {
        final preferences = await SharedPreferences.getInstance();
        if (filter == ActivityFilter.all) {
          await preferences.remove(_key);
        } else {
          await preferences.setString(_key, filter.name);
        }
      } catch (_) {
        // The currently displayed filter still works without storage.
      }
    }

    final current = write();
    _pendingWrite = current;
    return current.whenComplete(() {
      if (identical(current, _pendingWrite)) _pendingWrite = null;
    });
  }
}
