import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/settings/settings_theme_mode.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';
import 'package:novel_writer/features/settings/presentation/settings_shell_page.dart';

import 'test_support/test_registry.dart';

void main() {
  group('AppTheme', () {
    test('light theme uses Material 3 and correct brightness', () {
      final theme = AppTheme.light();
      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.light);
    });

    test('dark theme uses Material 3 and correct brightness', () {
      final theme = AppTheme.dark();
      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.dark);
    });

    test(
      'blackHole theme uses Material 3, dark brightness, and logo palette',
      () {
        final theme = AppTheme.blackHole();
        final palette = theme.extension<DesktopPalette>();
        expect(theme.useMaterial3, isTrue);
        expect(theme.colorScheme.brightness, Brightness.dark);
        expect(palette, isNotNull);
        expect(palette!.canvas, const Color(0xFF0B0C18));
        expect(palette.primary, const Color(0xFFB2A4FF));
        expect(palette.info, const Color(0xFF7ECBFF));
        expect(palette.danger, const Color(0xFFF793B4));
        expect(palette.darkPanelForeground, const Color(0xFFEEF0FA));
        expect(theme.scaffoldBackgroundColor, palette.canvas);
      },
    );

    test('darkFor selects blackHole theme only for blackHole preference', () {
      expect(
        AppTheme.darkFor(
          AppThemePreference.blackHole,
        ).extension<DesktopPalette>()!.canvas,
        AppTheme.blackHole().extension<DesktopPalette>()!.canvas,
      );
      expect(
        AppTheme.darkFor(
          AppThemePreference.dark,
        ).extension<DesktopPalette>()!.canvas,
        AppTheme.dark().extension<DesktopPalette>()!.canvas,
      );
      expect(
        AppTheme.darkFor(
          AppThemePreference.system,
        ).extension<DesktopPalette>()!.canvas,
        AppTheme.dark().extension<DesktopPalette>()!.canvas,
      );
    });

    test('light theme has DesktopPalette extension', () {
      final theme = AppTheme.light();
      final palette = theme.extension<DesktopPalette>();
      expect(palette, isNotNull);
      expect(palette!.primary, appPrimaryColor);
      expect(palette.canvas, appCanvasColor);
      expect(palette.danger, appDangerColor);
      expect(palette.info, theme.colorScheme.secondary);
    });

    test('dark theme has DesktopPalette extension', () {
      final theme = AppTheme.dark();
      final palette = theme.extension<DesktopPalette>();
      expect(palette, isNotNull);
      expect(palette!.primary, theme.colorScheme.primary);
      expect(palette.canvas, const Color(0xFF1F1814));
    });

    test('light and dark themes have different primary colors', () {
      final light = AppTheme.light();
      final dark = AppTheme.dark();
      expect(
        light.colorScheme.primary,
        isNot(equals(dark.colorScheme.primary)),
      );
    });

    test('light theme scaffold background matches canvas', () {
      final theme = AppTheme.light();
      final palette = theme.extension<DesktopPalette>()!;
      expect(theme.scaffoldBackgroundColor, palette.canvas);
    });

    test('dark theme scaffold background matches canvas', () {
      final theme = AppTheme.dark();
      final palette = theme.extension<DesktopPalette>()!;
      expect(theme.scaffoldBackgroundColor, palette.canvas);
    });

    test('typography configures correct text styles', () {
      final theme = AppTheme.light();
      expect(theme.textTheme.headlineSmall?.fontSize, 24);
      expect(theme.textTheme.headlineSmall?.fontWeight, FontWeight.w600);
      expect(theme.textTheme.titleMedium?.fontSize, 18);
      expect(theme.textTheme.titleSmall?.fontSize, 16);
      expect(theme.textTheme.bodyMedium?.fontSize, 14);
      expect(theme.textTheme.bodySmall?.fontSize, 13);
      expect(theme.textTheme.labelMedium?.fontSize, 12);
    });

    test('input decoration uses palette border and elevated colors', () {
      final theme = AppTheme.light();
      final palette = theme.extension<DesktopPalette>()!;
      final input = theme.inputDecorationTheme;
      expect(input.filled, isTrue);
      expect(input.fillColor, palette.elevated);
    });

    for (final (name, buildTheme) in [
      ('light', AppTheme.light),
      ('dark', AppTheme.dark),
      ('blackHole', AppTheme.blackHole),
    ]) {
      test('$name theme meets WCAG AA for normal text', () {
        final theme = buildTheme();
        final palette = theme.extension<DesktopPalette>()!;
        final textColors = {
          'foregroundPrimary': palette.foregroundPrimary,
          'foregroundMuted': palette.foregroundMuted,
          'secondaryText': palette.secondaryText,
          'tertiaryText': palette.tertiaryText,
          'danger': palette.danger,
          'success': palette.success,
          'info': palette.info,
          'primary': palette.primary,
          'accentPrimary': palette.accentPrimary,
          'navActive': palette.navActive,
          'navInactive': palette.navInactive,
          'bodySmall': theme.textTheme.bodySmall!.color!,
          'labelMedium': theme.textTheme.labelMedium!.color!,
          'labelSmall': theme.textTheme.labelSmall!.color!,
        };

        for (final (name, background) in [
          ('surface', palette.surface),
          ('subtle', palette.subtle),
        ]) {
          for (final MapEntry(key: token, value: color) in textColors.entries) {
            _expectAaContrast(color, background, '$token on $name');
          }

          final darkPanel = Color.alphaBlend(palette.darkPanel, background);
          _expectAaContrast(palette.darkPanelForeground, darkPanel, 'AI text');
          _expectAaContrast(palette.darkPanelMuted, darkPanel, 'AI caption');
          _expectAaContrast(palette.darkPanelDanger, darkPanel, 'AI error');
        }

        final scheme = theme.colorScheme;
        _expectAaContrast(scheme.onPrimary, scheme.primary, 'primary label');
        _expectAaContrast(scheme.onSecondary, scheme.secondary, 'info label');
        _expectAaContrast(scheme.onError, scheme.error, 'error label');
        _expectAaContrast(
          Color.alphaBlend(palette.darkPanel, palette.darkPanelControlFill),
          palette.darkPanelControlFill,
          'AI control label',
        );
      });
    }
  });

  group('DesktopPalette lerp', () {
    test('lerp interpolates all colors between light and dark', () {
      final light = AppTheme.light().extension<DesktopPalette>()!;
      final dark = AppTheme.dark().extension<DesktopPalette>()!;
      final blackHole = AppTheme.blackHole().extension<DesktopPalette>()!;

      final mid = light.lerp(dark, 0.5);
      final cosmicMid = dark.lerp(blackHole, 0.5);

      expect(mid.canvas, Color.lerp(light.canvas, dark.canvas, 0.5));
      expect(mid.primary, Color.lerp(light.primary, dark.primary, 0.5));
      expect(mid.danger, Color.lerp(light.danger, dark.danger, 0.5));
      expect(mid.info, Color.lerp(light.info, dark.info, 0.5));
      expect(
        cosmicMid.darkPanelForeground,
        Color.lerp(
          dark.darkPanelForeground,
          blackHole.darkPanelForeground,
          0.5,
        ),
      );
      expect(
        cosmicMid.darkPanelDanger,
        Color.lerp(dark.darkPanelDanger, blackHole.darkPanelDanger, 0.5),
      );
    });

    test('lerp returns self when other is null', () {
      final palette = AppTheme.light().extension<DesktopPalette>()!;
      final result = palette.lerp(null, 0.5);
      expect(identical(result, palette), isTrue);
    });

    test('copyWith preserves unchanged fields', () {
      final palette = AppTheme.light().extension<DesktopPalette>()!;
      final copied = palette.copyWith(primary: const Color(0xFF000000));
      expect(copied.primary, const Color(0xFF000000));
      expect(copied.canvas, palette.canvas);
      expect(copied.danger, palette.danger);
    });
  });

  group('AppThemePreference', () {
    test('light maps to ThemeMode.light', () {
      const snapshot = AppSettingsSnapshot(
        providerName: '',
        baseUrl: '',
        model: '',
        apiKey: '',
        timeoutMs: 0,
        maxConcurrentRequests: 0,
        maxTokens: 0,
        hasApiKey: false,
        themePreference: AppThemePreference.light,
      );
      expect(snapshot.themeMode, ThemeMode.light);
    });

    test('dark maps to ThemeMode.dark', () {
      const snapshot = AppSettingsSnapshot(
        providerName: '',
        baseUrl: '',
        model: '',
        apiKey: '',
        timeoutMs: 0,
        maxConcurrentRequests: 0,
        maxTokens: 0,
        hasApiKey: false,
        themePreference: AppThemePreference.dark,
      );
      expect(snapshot.themeMode, ThemeMode.dark);
    });

    test('blackHole maps to ThemeMode.dark and round-trips JSON', () {
      const snapshot = AppSettingsSnapshot(
        providerName: '',
        baseUrl: '',
        model: '',
        apiKey: '',
        timeoutMs: 0,
        maxConcurrentRequests: 0,
        maxTokens: 0,
        hasApiKey: false,
        themePreference: AppThemePreference.blackHole,
      );
      expect(snapshot.themeMode, ThemeMode.dark);
      expect(snapshot.toJson()['themePreference'], 'blackHole');
      expect(
        AppSettingsSnapshot.fromJson(snapshot.toJson()).themePreference,
        AppThemePreference.blackHole,
      );
    });

    test('system maps to ThemeMode.system', () {
      const snapshot = AppSettingsSnapshot(
        providerName: '',
        baseUrl: '',
        model: '',
        apiKey: '',
        timeoutMs: 0,
        maxConcurrentRequests: 0,
        maxTokens: 0,
        hasApiKey: false,
        themePreference: AppThemePreference.system,
      );
      expect(snapshot.themeMode, ThemeMode.system);
    });

    test('fromJson parses system preference', () {
      final json = {'themePreference': 'system'};
      final snapshot = AppSettingsSnapshot.fromJson(json);
      expect(snapshot.themePreference, AppThemePreference.system);
    });

    test('fromJson defaults to light for unknown preference', () {
      final json = {'themePreference': 'unknown'};
      final snapshot = AppSettingsSnapshot.fromJson(json);
      expect(snapshot.themePreference, AppThemePreference.light);
    });

    test('toJson serializes system preference', () {
      const snapshot = AppSettingsSnapshot(
        providerName: '',
        baseUrl: '',
        model: '',
        apiKey: '',
        timeoutMs: 0,
        maxConcurrentRequests: 0,
        maxTokens: 0,
        hasApiKey: false,
        themePreference: AppThemePreference.system,
      );
      expect(snapshot.toJson()['themePreference'], 'system');
    });
  });

  group('desktopPalette', () {
    testWidgets('retrieves palette from theme context', (tester) async {
      late DesktopPalette captured;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) {
              captured = desktopPalette(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(captured.primary, appPrimaryColor);
    });

    testWidgets(
      'SettingsShellPage switches immediately to blackHole theme and updates palette',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final registry = createTestRegistry();
        addTearDown(registry.disposeAll);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [serviceRegistryProvider.overrideWithValue(registry)],
            child: Consumer(
              builder: (context, ref, child) {
                final settings = ref.watch(appSettingsStoreProvider).snapshot;
                return MaterialApp(
                  theme: AppTheme.light(),
                  darkTheme: AppTheme.darkFor(settings.themePreference),
                  themeMode: settings.themeMode,
                  home: const SettingsShellPage(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(SettingsShellPage.tabAppearanceKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(SettingsShellPage.themeBlackHoleButtonKey));
        await tester.pumpAndSettle();

        final settingsStore = registry.resolve<AppSettingsStore>();
        expect(
          settingsStore.snapshot.themePreference,
          AppThemePreference.blackHole,
        );
        final context = tester.element(find.byType(SettingsShellPage));
        final palette = desktopPalette(context);
        expect(palette.canvas, const Color(0xFF0B0C18));
        expect(palette.primary, const Color(0xFFB2A4FF));
        expect(find.text('黑洞星河'), findsAtLeastNWidgets(2));
      },
    );
  });
}

void _expectAaContrast(Color text, Color background, String pair) {
  double luminance(Color color) {
    double linear(double channel) => channel <= 0.04045
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

    return 0.2126 * linear(color.r) +
        0.7152 * linear(color.g) +
        0.0722 * linear(color.b);
  }

  final textLuminance = luminance(text);
  final backgroundLuminance = luminance(background);
  final contrast =
      (math.max(textLuminance, backgroundLuminance) + 0.05) /
      (math.min(textLuminance, backgroundLuminance) + 0.05);
  expect(contrast, greaterThanOrEqualTo(4.5), reason: pair);
}
