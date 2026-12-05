import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opt-in local display preference, with no account data or push registration.
class AchievementNoticePreference extends ChangeNotifier {
  static const storageKey = 'in_app_achievement_notices_v1';

  bool _disposed = false;
  bool _ready = false;
  bool _enabled = false;
  bool _saving = false;
  bool _failed = false;
  int _revision = 0;

  bool get ready => _ready;
  bool get enabled => _enabled;
  bool get saving => _saving;
  bool get failed => _failed;
  int get revision => _revision;

  bool get allowsNotice => _ready && _enabled && !_saving && !_failed;

  Future<void> load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (_disposed) return;
      _enabled = preferences.getBool(storageKey) ?? false;
    } catch (_) {
      if (_disposed) return;
      // Reading failure must not enable private in-app messages.
      _enabled = false;
      _failed = true;
    }
    _ready = true;
    notifyListeners();
  }

  Future<void> setEnabled(bool next) async {
    if (_disposed || !_ready || _saving || (!_failed && next == _enabled)) {
      return;
    }
    _saving = true;
    _failed = false;
    // Invalidate any candidate captured before this preference change.
    _revision++;
    notifyListeners();
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await preferences.setBool(storageKey, next)) {
        throw StateError('Achievement notice preference was not acknowledged.');
      }
      _enabled = next;
    } catch (_) {
      _failed = true;
      // The plugin may update its underlying RAM cache before a rejected
      // write. Try to restore the acknowledged on-device value.
      try {
        await (await SharedPreferences.getInstance()).reload();
      } catch (_) {}
    } finally {
      if (!_disposed) {
        _saving = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Makes the app-owned on-device preference available to Settings.
class AchievementNoticePreferenceScope
    extends InheritedNotifier<AchievementNoticePreference> {
  const AchievementNoticePreferenceScope({
    super.key,
    required AchievementNoticePreference preference,
    required super.child,
  }) : super(notifier: preference);

  static AchievementNoticePreference? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AchievementNoticePreferenceScope>()
      ?.notifier;
}
