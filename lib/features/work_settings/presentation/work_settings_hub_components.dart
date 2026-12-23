import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';

class HoverableCardWrapper extends StatelessWidget {
  const HoverableCardWrapper({
    required this.child,
    this.onTap,
    this.semanticLabel,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: MouseRegion(
        cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppDesignTokens.radiusLarge),
            hoverColor: palette.primary.withValues(alpha: 0.05),
            focusColor: palette.primary.withValues(alpha: 0.12),
            splashColor: palette.primary.withValues(alpha: 0.10),
            highlightColor: palette.primary.withValues(alpha: 0.06),
            child: child,
          ),
        ),
      ),
    );
  }
}

class WorkSettingsCharacterCard extends StatelessWidget {
  const WorkSettingsCharacterCard({
    required this.name,
    required this.role,
    required this.avatarInitial,
    this.onTap,
    super.key,
  });

  final String name;
  final String role;
  final String avatarInitial;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);

    return HoverableCardWrapper(
      onTap: onTap,
      semanticLabel: '查看角色：$name',
      child: Ink(
        width: 140,
        padding: const EdgeInsets.all(12),
        decoration: appPanelDecoration(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: palette.primary.withValues(alpha: 0.12),
              child: Text(
                avatarInitial,
                style: TextStyle(
                  color: palette.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              name,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: palette.foregroundPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              role.isEmpty ? '设定角色' : role,
              style: theme.textTheme.labelSmall?.copyWith(
                color: palette.secondaryText,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class WorkSettingsChapterCard extends StatelessWidget {
  const WorkSettingsChapterCard({
    required this.title,
    required this.location,
    required this.summary,
    required this.onTap,
    super.key,
  });

  final String title;
  final String location;
  final String summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);

    return HoverableCardWrapper(
      onTap: onTap,
      semanticLabel: '打开章节：$title，进入工作台',
      child: Ink(
        width: 220,
        padding: const EdgeInsets.all(14),
        decoration: appPanelDecoration(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.book_outlined, size: 16, color: palette.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    location,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.secondaryText,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: palette.foregroundPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Text(
                summary.isEmpty ? '暂无章节目标与冲突梗概。' : summary,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.tertiaryText,
                  height: 1.4,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PremiumHorizontalScrollView extends StatefulWidget {
  const PremiumHorizontalScrollView({
    required this.builder,
    this.controller,
    this.gradientColor,
    super.key,
  });

  final Widget Function(BuildContext context, ScrollController controller)
  builder;
  final ScrollController? controller;
  final Color? gradientColor;

  @override
  State<PremiumHorizontalScrollView> createState() =>
      _PremiumHorizontalScrollViewState();
}

class _PremiumHorizontalScrollViewState
    extends State<PremiumHorizontalScrollView> {
  ScrollController? _internalController;
  ScrollController get _scrollController =>
      widget.controller ?? _internalController!;

  bool _showLeftArrow = false;
  bool _showRightArrow = false;
  double _scrollProgress = 0.0;
  bool _isHovered = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _internalController = ScrollController();
    }
    _scrollController.addListener(_scrollListener);
  }

  @override
  void didUpdateWidget(PremiumHorizontalScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller?.removeListener(_scrollListener);
      _internalController?.removeListener(_scrollListener);

      if (widget.controller == null) {
        _internalController ??= ScrollController();
      } else {
        _internalController?.dispose();
        _internalController = null;
      }

      _scrollController.addListener(_scrollListener);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _updateScrollMetrics(),
      );
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_scrollListener);
    _internalController?.dispose();
    super.dispose();
  }

  void _scrollListener() {
    _updateScrollMetrics();
  }

  void _updateScrollMetrics() {
    if (!mounted) return;
    if (_scrollController.hasClients) {
      final maxScroll = _scrollController.position.maxScrollExtent;
      final offset = _scrollController.offset;
      final showLeft = offset > 5.0;
      final showRight = maxScroll > 0.0 && (maxScroll - offset) > 5.0;

      double progress = 0.0;
      if (maxScroll > 0.0) {
        progress = (offset / maxScroll).clamp(0.0, 1.0);
      }

      if (showLeft != _showLeftArrow ||
          showRight != _showRightArrow ||
          progress != _scrollProgress) {
        setState(() {
          _showLeftArrow = showLeft;
          _showRightArrow = showRight;
          _scrollProgress = progress;
        });
      }
    }
  }

  void _scrollLeft() {
    if (_scrollController.hasClients) {
      final maxScroll = _scrollController.position.maxScrollExtent;
      final viewport = _scrollController.position.viewportDimension;
      final scrollAmount = viewport > 0.0 ? viewport * 0.75 : 200.0;
      final target = (_scrollController.offset - scrollAmount).clamp(
        0.0,
        maxScroll,
      );
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  void _scrollRight() {
    if (_scrollController.hasClients) {
      final maxScroll = _scrollController.position.maxScrollExtent;
      final viewport = _scrollController.position.viewportDimension;
      final scrollAmount = viewport > 0.0 ? viewport * 0.75 : 200.0;
      final target = (_scrollController.offset + scrollAmount).clamp(
        0.0,
        maxScroll,
      );
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  Widget _buildArrowButton({
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    final palette = desktopPalette(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: palette.elevated,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
            boxShadow: [
              BoxShadow(
                color: palette.shadowBase.withValues(alpha: 0.16),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Icon(icon, color: palette.foregroundPrimary, size: 22),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final baseGradientColor = widget.gradientColor ?? palette.surface;

    // Trigger initial check after build frame
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollMetrics());

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) {
            final dy = event.scrollDelta.dy;
            final dx = event.scrollDelta.dx;
            if (dy != 0.0 && dx == 0.0) {
              if (_scrollController.hasClients) {
                final targetOffset = (_scrollController.offset + dy).clamp(
                  0.0,
                  _scrollController.position.maxScrollExtent,
                );
                _scrollController.jumpTo(targetOffset);
              }
            }
          }
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            _updateScrollMetrics();
            return false;
          },
          child: Stack(
            children: [
              // 1. Scroll Content with config
              ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.trackpad,
                  },
                ),
                child: widget.builder(context, _scrollController),
              ),

              // 2. Left gradient overlay
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 40,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: _showLeftArrow ? 1.0 : 0.0,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            baseGradientColor.withValues(alpha: 0.9),
                            baseGradientColor.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // 3. Right gradient overlay
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 40,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: _showRightArrow ? 1.0 : 0.0,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerRight,
                          end: Alignment.centerLeft,
                          colors: [
                            baseGradientColor.withValues(alpha: 0.9),
                            baseGradientColor.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // 4. Left Arrow button
              Positioned(
                left: 8,
                top: 0,
                bottom: 0,
                child: Center(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: (_isHovered && _showLeftArrow) ? 1.0 : 0.0,
                    child: IgnorePointer(
                      ignoring: !_isHovered || !_showLeftArrow,
                      child: _buildArrowButton(
                        icon: Icons.chevron_left,
                        onPressed: _scrollLeft,
                      ),
                    ),
                  ),
                ),
              ),

              // 5. Right Arrow button
              Positioned(
                right: 8,
                top: 0,
                bottom: 0,
                child: Center(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: (_isHovered && _showRightArrow) ? 1.0 : 0.0,
                    child: IgnorePointer(
                      ignoring: !_isHovered || !_showRightArrow,
                      child: _buildArrowButton(
                        icon: Icons.chevron_right,
                        onPressed: _scrollRight,
                      ),
                    ),
                  ),
                ),
              ),

              // 6. Progress bar at bottom
              Positioned(
                left: 12,
                right: 12,
                bottom: 4,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity:
                      (_isHovered &&
                          _scrollController.hasClients &&
                          _scrollController.position.maxScrollExtent > 0.0)
                      ? 1.0
                      : 0.0,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: palette.border.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        if (!_scrollController.hasClients) {
                          return const SizedBox.shrink();
                        }
                        final trackWidth = constraints.maxWidth;
                        final maxScroll =
                            _scrollController.position.maxScrollExtent;
                        final offset = _scrollController.offset;
                        final viewport =
                            _scrollController.position.viewportDimension;

                        final totalContent = maxScroll + viewport;
                        final thumbRatio = totalContent > 0
                            ? (viewport / totalContent)
                            : 0.2;
                        final thumbWidth = (trackWidth * thumbRatio).clamp(
                          24.0,
                          trackWidth,
                        );

                        final scrollableWidth = trackWidth - thumbWidth;
                        final progress = maxScroll > 0
                            ? (offset / maxScroll).clamp(0.0, 1.0)
                            : 0.0;
                        final thumbLeft = progress * scrollableWidth;

                        return Stack(
                          children: [
                            Positioned(
                              left: thumbLeft,
                              top: 0,
                              bottom: 0,
                              width: thumbWidth,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: palette.primary,
                                  borderRadius: BorderRadius.circular(1.5),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
