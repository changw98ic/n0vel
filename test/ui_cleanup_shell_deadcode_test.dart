import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/app_notice_banner.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';

import 'test_support/app_settings_fake_storages.dart';

void main() {
  Future<void> pumpShell(
    WidgetTester tester, {
    required AppSettingsStorage storage,
  }) async {
    final registry = ServiceRegistry();
    registry.registerSingleton<AppSettingsStore>(
      AppSettingsStore(storage: storage),
    );
    addTearDown(() => registry.disposeAll());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [serviceRegistryProvider.overrideWithValue(registry)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const DesktopShellFrame(
            header: SizedBox.shrink(),
            body: Text('内容区域'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'DesktopShellFrame renders persistence notice with AppNoticeBanner and retries',
    (tester) async {
      await pumpShell(tester, storage: RecoveringReadStorage());

      expect(find.byType(AppNoticeBanner), findsOneWidget);
      expect(find.text('设置文件读取失败'), findsOneWidget);
      expect(find.textContaining('无法读取本地配置文件'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(
        find.byKey(DesktopShellFrame.retrySecureStoreButtonKey),
        findsOneWidget,
      );
      expect(
        find.byKey(DesktopShellFrame.copyDiagnosticButtonKey),
        findsOneWidget,
      );
      expect(find.text('重试配置'), findsOneWidget);
      expect(find.text('复制诊断'), findsOneWidget);

      await tester.tap(find.byKey(DesktopShellFrame.retrySecureStoreButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(AppNoticeBanner), findsNothing);
      expect(find.text('内容区域'), findsOneWidget);
    },
  );

  testWidgets('DesktopShellFrame hides notice without persistence issue', (
    tester,
  ) async {
    await pumpShell(tester, storage: InMemoryAppSettingsStorage());

    expect(find.byType(AppNoticeBanner), findsNothing);
    expect(find.text('内容区域'), findsOneWidget);
  });

  test('removed app shell dead code files stay deleted', () {
    const removedFiles = [
      'lib/app/widgets/prototype_surface.dart',
      'lib/app/widgets/desktop_menu_widgets.dart',
      'lib/app/widgets/lazy_page.dart',
      'lib/app/widgets/app_popover.dart',
      'lib/app/widgets/app_sheet.dart',
      'lib/app/widgets/app_split_handle.dart',
      'lib/app/widgets/app_notification.dart',
      'lib/features/author_feedback/presentation/author_feedback_panel.dart',
    ];
    for (final path in removedFiles) {
      expect(File(path).existsSync(), isFalse, reason: '$path should be gone');
    }
  });
}
