import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../di/app_providers.dart';
import '../theme/app_design_tokens.dart';
import 'app_notice_banner.dart';
import 'desktop_theme.dart';

export 'desktop_header_widgets.dart';

export 'desktop_status_modal.dart';
export 'desktop_theme.dart';

Future<void> copyDiagnosticToClipboard(
  BuildContext context,
  String text,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  await Clipboard.setData(ClipboardData(text: text));
  if (messenger == null) {
    return;
  }
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(const SnackBar(content: Text('诊断已复制')));
}

class DesktopShellFrame extends ConsumerWidget {
  const DesktopShellFrame({
    super.key,
    required this.header,
    required this.body,
    this.statusBar,
  });

  final Widget header;
  final Widget body;
  final Widget? statusBar;

  static const retrySecureStoreButtonKey = ValueKey<String>(
    'desktop-shell-retry-secure-store-button',
  );
  static const copyDiagnosticButtonKey = ValueKey<String>(
    'desktop-shell-copy-diagnostic-button',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsStore = ref.watch(appSettingsStoreProvider);
    final feedback = settingsStore.feedback;
    final diagnosticReport = settingsStore.diagnosticReport;
    final globalNotice =
        settingsStore.hasPersistenceIssue && feedback.title != null
        ? AppNoticeBanner(
            title: feedback.title!,
            message: feedback.message,
            icon: Icons.warning_amber_rounded,
            actionLabel: settingsStore.canRetrySecureStoreAccess
                ? '重试配置'
                : null,
            actionKey: settingsStore.canRetrySecureStoreAccess
                ? retrySecureStoreButtonKey
                : null,
            onAction: settingsStore.canRetrySecureStoreAccess
                ? settingsStore.retrySecureStoreAccess
                : null,
            secondaryActionLabel: diagnosticReport != null ? '复制诊断' : null,
            secondaryActionKey: diagnosticReport != null
                ? copyDiagnosticButtonKey
                : null,
            onSecondaryAction: diagnosticReport != null
                ? () => copyDiagnosticToClipboard(context, diagnosticReport)
                : null,
          )
        : null;

    return Semantics(
      label: '应用主框架',
      explicitChildNodes: true,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: DecoratedBox(
          decoration: Theme.of(context).brightness == Brightness.dark
              ? BoxDecoration(color: desktopPalette(context).canvas)
              : const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppDesignTokens.gradientStart,
                      AppDesignTokens.gradientMid,
                      AppDesignTokens.gradientEnd,
                    ],
                    stops: AppDesignTokens.gradientStops,
                  ),
                ),
          child: SafeArea(
            child: Builder(
              builder: (context) {
                final width = MediaQuery.sizeOf(context).width;
                final padding = shellPaddingFor(width);
                final spacing = panelSpacingFor(width);
                return Padding(
                  padding: EdgeInsets.all(padding),
                  child: Column(
                    children: [
                      header,
                      if (globalNotice != null) ...[
                        SizedBox(height: spacing),
                        globalNotice,
                      ],
                      SizedBox(height: spacing),
                      Expanded(child: body),
                      if (statusBar != null) ...[
                        SizedBox(height: spacing),
                        statusBar!,
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
