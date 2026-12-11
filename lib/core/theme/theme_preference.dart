import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Theme persistence service using shared_preferences.
/// Stores ThemeMode preference (dark / light / system).
class ThemePreference {
  static const String _key = 'theme_mode';
  static Future<bool>? _pendingWrite;

  /// Applies a new theme only after the local preference write is confirmed.
  static final ValueNotifier<ThemeMode> notifier = ValueNotifier(
    ThemeMode.dark,
  );

  static Future<ThemeMode> getThemeMode() async {
    await _pendingWrite;
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_key);
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      case 'dark':
      default:
        return ThemeMode.dark;
    }
  }

  static Future<bool> setThemeMode(ThemeMode mode) async {
    if (_pendingWrite != null) return false;
    final write = _persist(mode);
    _pendingWrite = write;
    try {
      return await write;
    } finally {
      _pendingWrite = null;
    }
  }

  static Future<bool> _persist(ThemeMode mode) async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (await prefs.setString(_key, mode.name)) {
        notifier.value = mode;
        return true;
      }
    } on Exception {
      // The storage provider did not confirm the write.
    }
    try {
      // SharedPreferences writes its in-memory cache before acknowledging disk.
      await prefs?.reload();
    } on Exception {
      // Leave the painted theme unchanged if storage is still unavailable.
    }
    return false;
  }
}
