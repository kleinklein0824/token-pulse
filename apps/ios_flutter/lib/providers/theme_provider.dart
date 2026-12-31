import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/theme/theme_presets.dart';
import 'core_providers.dart';

/// Persists the selected theme preset and the user's custom palette in
/// SharedPreferences under [AppConstants.uiThemeKey]. Every change is applied
/// to the UI immediately and saved; corrupt stored values fall back to system.
class ThemeController extends Notifier<ThemeState> {
  @override
  ThemeState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return ThemeState.decode(prefs.getString(AppConstants.uiThemeKey));
  }

  Future<void> _persist(ThemeState next) async {
    state = next;
    await ref.read(sharedPreferencesProvider).setString(AppConstants.uiThemeKey, next.encode());
  }

  /// Selects [ThemePresetId.system], a built-in palette, or the stored custom
  /// palette. Custom keeps a previously saved palette; use [activateCustom]
  /// to seed one when none exists yet.
  Future<void> selectPreset(ThemePresetId id, {Brightness platformBrightness = Brightness.dark}) async {
    switch (id) {
      case ThemePresetId.system:
        await selectSystem();
      case ThemePresetId.custom:
        await activateCustom(platformBrightness: platformBrightness);
      case ThemePresetId.porcelainFrost:
      case ThemePresetId.obsidianGlass:
      case ThemePresetId.obsidianNeon:
        await _persist(state.withPreset(id));
    }
  }

  Future<void> selectSystem() => _persist(ThemeState(preset: ThemePresetId.system, custom: state.custom));

  /// Activates the stored custom palette, or seeds one from the active palette.
  Future<void> activateCustom({Brightness platformBrightness = Brightness.dark}) async {
    final existing = state.custom;
    if (existing != null) return _persist(state.withCustom(existing));
    final seed = seedSpecForState(state, platformBrightness);
    await _persist(state.withCustom(seed));
  }

  /// Updates the custom palette and makes it active. Live edits persist.
  Future<void> updateCustom(ThemeSpec spec) => _persist(state.withCustom(spec));

  /// Restores the custom palette to the built-in preset it started from.
  Future<void> resetCustom({Brightness platformBrightness = Brightness.dark}) async {
    final current = state.custom;
    final base = current == null ? seedSpecForState(state, platformBrightness).basePreset : current.basePreset;
    final preset = builtInPresetById(base);
    final next = preset == null ? seedSpecForState(state, platformBrightness) : preset.defaultSpec;
    await _persist(state.withCustom(next));
  }

  /// Starts a fresh custom palette from [base], a concrete built-in preset.
  Future<void> seedCustomFrom(ThemePresetId base) async {
    final preset = builtInPresetById(base);
    if (preset == null) return;
    await _persist(state.withCustom(preset.defaultSpec));
  }

  /// Returns to the default follow-system mode, keeping any custom palette.
  Future<void> resetToSystem() async {
    state = ThemeState(preset: ThemePresetId.system, custom: state.custom);
    await ref.read(sharedPreferencesProvider).remove(AppConstants.uiThemeKey);
  }
}

final themeProvider = NotifierProvider<ThemeController, ThemeState>(ThemeController.new);
