import 'package:flutter/material.dart';

import 'settings_models.dart';

extension AppSettingsSnapshotThemeMode on AppSettingsSnapshot {
  ThemeMode get themeMode => switch (themePreference) {
    AppThemePreference.light => ThemeMode.light,
    AppThemePreference.dark => ThemeMode.dark,
    AppThemePreference.blackHole => ThemeMode.dark,
    AppThemePreference.system => ThemeMode.system,
  };
}
