import 'package:flutter/material.dart';

import 'desktop_shell.dart';

/// Unified loading state variants for the app.
enum AppLoadingVariant {
  /// A small inline spinner for use inside buttons or compact spaces.
  inline,

  /// A centered spinner suitable for panel-sized areas.
  panel,

  /// A full-page overlay with semi-transparent backdrop.
  overlay,
}

/// A styled circular progress indicator that adapts to the app's [DesktopPalette].
class AppLoadingIndicator extends StatelessWidget {
  const AppLoadingIndicator({
    super.key,
    this.variant = AppLoadingVariant.panel,
    this.size,
    this.strokeWidth = 2.5,
  });

  final AppLoadingVariant variant;
  final double? size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final dimension = size ?? _defaultSize;

    return SizedBox(
      width: dimension,
      height: dimension,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        color: palette.primary,
        backgroundColor: palette.subtle,
      ),
    );
  }

  double get _defaultSize {
    switch (variant) {
      case AppLoadingVariant.inline:
        return 16;
      case AppLoadingVariant.panel:
        return 28;
      case AppLoadingVariant.overlay:
        return 36;
    }
  }
}

/// A button that supports a loading state.
///
/// When [isLoading] is true, the button is disabled and shows an inline spinner
/// instead of the [child].
class AppLoadingButton extends StatelessWidget {
  const AppLoadingButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.isLoading = false,
    this.style,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool isLoading;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: isLoading ? null : onPressed,
      style: style,
      child: isLoading
          ? const SizedBox(
              height: 18,
              width: 18,
              child: AppLoadingIndicator(
                variant: AppLoadingVariant.inline,
                strokeWidth: 2.2,
              ),
            )
          : child,
    );
  }
}
