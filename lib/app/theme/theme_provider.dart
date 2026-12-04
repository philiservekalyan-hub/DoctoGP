
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier() : super(ThemeMode.dark) {
    _load();
  }

  static const String _key = 'app_theme_mode';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMode = prefs.getString(_key);

      if (!mounted) return;

      switch (savedMode) {
        case 'light':
          state = ThemeMode.light;
          break;

        case 'dark':
          state = ThemeMode.dark;
          break;

        case 'system':
          state = ThemeMode.system;
          break;

        default:
          state = ThemeMode.dark;
      }
    } catch (e) {
      debugPrint('[Theme] Failed to load saved theme: $e');
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, mode.name);
    } catch (e) {
      debugPrint('[Theme] Failed to save theme: $e');
    }
  }

  Future<void> toggle() async {
    final nextMode =
        state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;

    await setMode(nextMode);
  }
}

final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, ThemeMode>(
  (ref) => ThemeModeNotifier(),
);
