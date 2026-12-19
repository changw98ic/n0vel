import 'package:flutter/material.dart';

import '../state/settings/settings_models.dart';
import 'app_design_tokens.dart';
import '../widgets/desktop_shell.dart';

class _ThemeColors {
  const _ThemeColors({
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.onSurface,
    required this.elevated,
    required this.subtle,
    required this.border,
    required this.borderStrong,
    required this.primary,
    required this.secondaryText,
    required this.tertiaryText,
    required this.success,
    required this.danger,
    required this.info,
    required this.sidebar,
    required this.splitHandle,
    required this.glassPanel,
    required this.glassCard,
    required this.glassToolbar,
    required this.glassBorder,
    required this.shadowBase,
    required this.darkPanel,
    required this.darkPanelBorder,
    this.darkPanelForeground = const Color(0xFFF3EFE6),
    this.darkPanelMuted = const Color(0xFFD2C5B8),
    this.darkPanelDanger = const Color(0xFFF28B72),
    this.darkPanelControlFill = const Color(0xFFFAF7F0),
    this.darkPanelControlBorder = const Color(0xFF6B5649),
    required this.navGlass,
    required this.navBorder,
    required this.navActive,
    required this.navInactive,
    required this.accentPrimary,
    required this.borderSubtle,
    required this.surfaceInverse,
    required this.foregroundPrimary,
    required this.foregroundMuted,
    required this.foregroundInverse,
    required this.buttonPrimaryFill,
    required this.buttonSecondaryFill,
    required this.buttonSecondaryBorder,
  });

  final Brightness brightness;
  final Color canvas;
  final Color surface;
  final Color onSurface;
  final Color elevated;
  final Color subtle;
  final Color border;
  final Color borderStrong;
  final Color primary;
  final Color secondaryText;
  final Color tertiaryText;
  final Color success;
  final Color danger;
  final Color info;
  final Color sidebar;
  final Color splitHandle;
  final Color glassPanel;
  final Color glassCard;
  final Color glassToolbar;
  final Color glassBorder;
  final Color shadowBase;
  final Color darkPanel;
  final Color darkPanelBorder;
  final Color darkPanelForeground;
  final Color darkPanelMuted;
  final Color darkPanelDanger;
  final Color darkPanelControlFill;
  final Color darkPanelControlBorder;
  final Color navGlass;
  final Color navBorder;
  final Color navActive;
  final Color navInactive;

  final Color accentPrimary;
  final Color borderSubtle;
  final Color surfaceInverse;
  final Color foregroundPrimary;
  final Color foregroundMuted;
  final Color foregroundInverse;
  final Color buttonPrimaryFill;
  final Color buttonSecondaryFill;
  final Color buttonSecondaryBorder;
}

const _lightSecondaryText = Color(0xFF5C493E);
const _lightTertiaryText = Color(0xFF6B584C);

const _lightColors = _ThemeColors(
  brightness: Brightness.light,
  canvas: appCanvasColor,
  surface: appSurfaceColor,
  onSurface: appForegroundPrimary,
  elevated: appElevatedColor,
  subtle: appSubtleColor,
  border: appBorderColor,
  borderStrong: appBorderStrongColor,
  primary: appPrimaryColor,
  secondaryText: _lightSecondaryText,
  tertiaryText: _lightTertiaryText,
  success: appSuccessColor,
  danger: appDangerColor,
  info: appInfoColor,
  sidebar: Color(0xFFECE6DA),
  splitHandle: Color(0xFFD8CEBC),
  glassPanel: Color(0xF5FAF7F0),
  glassCard: Color(0xFAFCF9F4),
  glassToolbar: Color(0xF5F3EFE6),
  glassBorder: Color(0xFFD8CEBC),
  shadowBase: Color(0xFF2E231D),
  darkPanel: Color(0xFF2E231D),
  darkPanelBorder: Color(0xFF4D3D33),
  navGlass: Color(0xF5F3EFE6),
  navBorder: Color(0xFFD8CEBC),
  navActive: Color(0xFF2E231D),
  navInactive: _lightTertiaryText,
  accentPrimary: appPrimaryColor,
  borderSubtle: Color(0xFFD6CBB7),
  surfaceInverse: Color(0xFF2E231D),
  foregroundPrimary: appForegroundPrimary,
  foregroundMuted: _lightSecondaryText,
  foregroundInverse: appForegroundInverse,
  buttonPrimaryFill: appButtonPrimaryFill,
  buttonSecondaryFill: appButtonSecondaryFill,
  buttonSecondaryBorder: appButtonSecondaryBorder,
);

const _darkTertiaryText = Color(0xFFB7A696);
const _darkPrimary = Color(0xFFF47B47);

const _darkColors = _ThemeColors(
  brightness: Brightness.dark,
  canvas: Color(0xFF1F1814),
  surface: Color(0xFF261E19),
  onSurface: Color(0xFFF3EFE6),
  elevated: Color(0xFF332720),
  subtle: Color(0xFF3D2F27),
  border: Color(0xFF4D3D33),
  borderStrong: Color(0xFF6B5649),
  primary: _darkPrimary,
  secondaryText: Color(0xFFD2C5B8),
  tertiaryText: _darkTertiaryText,
  success: Color(0xFF9CC28E),
  danger: Color(0xFFF28B72),
  info: Color(0xFF8DB4DB),
  sidebar: Color(0xFF2E231D),
  splitHandle: Color(0xFF4D3D33),
  glassPanel: Color(0xF22E231D),
  glassCard: Color(0xFA332720),
  glassToolbar: Color(0xF5261E19),
  glassBorder: Color(0xFF4D3D33),
  shadowBase: Color(0xFF0E0A08),
  darkPanel: Color(0xFF2E231D),
  darkPanelBorder: Color(0xFF4D3D33),
  navGlass: Color(0xF2261E19),
  navBorder: Color(0xFF4D3D33),
  navActive: Color(0xFFF3EFE6),
  navInactive: _darkTertiaryText,
  accentPrimary: _darkPrimary,
  borderSubtle: Color(0xFF4D3D33),
  surfaceInverse: Color(0xFFF3EFE6),
  foregroundPrimary: Color(0xFFF3EFE6),
  foregroundMuted: Color(0xFFD2C5B8),
  foregroundInverse: Color(0xFF1F1814),
  buttonPrimaryFill: _darkPrimary,
  buttonSecondaryFill: Color(0xFF332720),
  buttonSecondaryBorder: Color(0xFF5A483C),
);

const _blackHolePrimary = Color(0xFFB2A4FF);
const _blackHoleSecondaryText = Color(0xFFBDC2E0);
const _blackHoleTertiaryText = Color(0xFFA3A9CF);
const _blackHoleForeground = Color(0xFFEEF0FA);
const _blackHoleCanvas = Color(0xFF0B0C18);

const _blackHoleColors = _ThemeColors(
  brightness: Brightness.dark,
  canvas: _blackHoleCanvas,
  surface: Color(0xFF121426),
  onSurface: _blackHoleForeground,
  elevated: Color(0xFF1A1D36),
  subtle: Color(0xFF232645),
  border: Color(0xFF2E3259),
  borderStrong: Color(0xFF494E82),
  primary: _blackHolePrimary,
  secondaryText: _blackHoleSecondaryText,
  tertiaryText: _blackHoleTertiaryText,
  success: Color(0xFF7ADBB8),
  danger: Color(0xFFF793B4),
  info: Color(0xFF7ECBFF),
  sidebar: Color(0xFF0F1121),
  splitHandle: Color(0xFF2D315A),
  glassPanel: Color(0xF2111324),
  glassCard: Color(0xFA1A1D36),
  glassToolbar: Color(0xF5121426),
  glassBorder: Color(0xFF2E3259),
  shadowBase: Color(0xFF04040C),
  darkPanel: Color(0xFF161830),
  darkPanelBorder: Color(0xFF373B6B),
  darkPanelForeground: _blackHoleForeground,
  darkPanelMuted: _blackHoleSecondaryText,
  darkPanelDanger: Color(0xFFF793B4),
  darkPanelControlFill: Color(0xFFF2F4FC),
  darkPanelControlBorder: Color(0xFF4C5086),
  navGlass: Color(0xF2121426),
  navBorder: Color(0xFF2E3259),
  navActive: _blackHoleForeground,
  navInactive: _blackHoleTertiaryText,
  accentPrimary: _blackHolePrimary,
  borderSubtle: Color(0xFF262A4C),
  surfaceInverse: _blackHoleForeground,
  foregroundPrimary: _blackHoleForeground,
  foregroundMuted: _blackHoleSecondaryText,
  foregroundInverse: _blackHoleCanvas,
  buttonPrimaryFill: _blackHolePrimary,
  buttonSecondaryFill: Color(0xFF1A1D36),
  buttonSecondaryBorder: Color(0xFF414678),
);

class AppTheme {
  static ThemeData light() => _build(_lightColors);

  static ThemeData dark() => _build(_darkColors);

  static ThemeData blackHole() => _build(_blackHoleColors);

  static ThemeData darkFor(AppThemePreference preference) =>
      preference == AppThemePreference.blackHole ? blackHole() : dark();

  static ThemeData _build(_ThemeColors c) {
    final colorScheme = ColorScheme(
      brightness: c.brightness,
      primary: c.primary,
      onPrimary: c.foregroundInverse,
      secondary: c.info,
      onSecondary: c.surface,
      error: c.danger,
      onError: c.surface,
      surface: c.surface,
      onSurface: c.onSurface,
      onSurfaceVariant: c.secondaryText,
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: c.canvas,
      splashFactory: InkRipple.splashFactory,
    );

    return base.copyWith(
      cardColor: c.surface,
      dividerColor: c.border,
      extensions: [
        DesktopPalette(
          canvas: c.canvas,
          surface: c.surface,
          elevated: c.elevated,
          subtle: c.subtle,
          border: c.border,
          borderStrong: c.borderStrong,
          primary: c.primary,
          secondaryText: c.secondaryText,
          tertiaryText: c.tertiaryText,
          success: c.success,
          danger: c.danger,
          info: c.info,
          sidebar: c.sidebar,
          splitHandle: c.splitHandle,
          glassPanel: c.glassPanel,
          glassCard: c.glassCard,
          glassToolbar: c.glassToolbar,
          glassBorder: c.glassBorder,
          shadowBase: c.shadowBase,
          darkPanel: c.darkPanel,
          darkPanelBorder: c.darkPanelBorder,
          darkPanelForeground: c.darkPanelForeground,
          darkPanelMuted: c.darkPanelMuted,
          darkPanelDanger: c.darkPanelDanger,
          darkPanelControlFill: c.darkPanelControlFill,
          darkPanelControlBorder: c.darkPanelControlBorder,
          navGlass: c.navGlass,
          navBorder: c.navBorder,
          navActive: c.navActive,
          navInactive: c.navInactive,
          accentPrimary: c.accentPrimary,
          borderSubtle: c.borderSubtle,
          surfaceInverse: c.surfaceInverse,
          foregroundPrimary: c.foregroundPrimary,
          foregroundMuted: c.foregroundMuted,
          foregroundInverse: c.foregroundInverse,
          buttonPrimaryFill: c.buttonPrimaryFill,
          buttonSecondaryFill: c.buttonSecondaryFill,
          buttonSecondaryBorder: c.buttonSecondaryBorder,
        ),
      ],
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.elevated,
        hintStyle: base.textTheme.bodyMedium?.copyWith(color: c.secondaryText),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppDesignTokens.space12,
          vertical: 10,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDesignTokens.radiusMedium),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDesignTokens.radiusMedium),
          borderSide: BorderSide(color: c.primary),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDesignTokens.radiusMedium),
          borderSide: BorderSide(color: c.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.buttonPrimaryFill,
          foregroundColor: c.foregroundInverse,
          disabledBackgroundColor: c.subtle,
          disabledForegroundColor: c.secondaryText,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppDesignTokens.radiusMedium),
          ),
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          elevation: 0,
          textStyle: base.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.onSurface,
          backgroundColor: c.buttonSecondaryFill,
          disabledBackgroundColor: c.subtle,
          disabledForegroundColor: c.tertiaryText,
          side: BorderSide(color: c.buttonSecondaryBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppDesignTokens.radiusMedium),
          ),
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          textStyle: base.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.onSurface,
          disabledForegroundColor: c.tertiaryText,
          textStyle: base.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textTheme: base.textTheme.copyWith(
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          color: c.onSurface,
          fontSize: 24,
          fontWeight: FontWeight.w600,
          height: 32 / 24,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          color: c.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w500,
          height: 28 / 22,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          color: c.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w500,
          height: 26 / 18,
        ),
        titleSmall: base.textTheme.titleSmall?.copyWith(
          color: c.onSurface,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 24 / 16,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          color: c.onSurface,
          fontSize: 15,
          height: 24 / 15,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          color: c.onSurface,
          fontSize: 14,
          height: 22 / 14,
        ),
        bodySmall: base.textTheme.bodySmall?.copyWith(
          color: c.secondaryText,
          fontSize: 13,
          height: 18 / 13,
        ),
        labelLarge: base.textTheme.labelLarge?.copyWith(
          color: c.onSurface,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          height: 18 / 13,
        ),
        labelMedium: base.textTheme.labelMedium?.copyWith(
          color: c.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 18 / 12,
        ),
        labelSmall: base.textTheme.labelSmall?.copyWith(
          color: c.tertiaryText,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 18 / 12,
        ),
      ),
    );
  }
}
