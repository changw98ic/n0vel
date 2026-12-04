import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../app/state/app_workspace_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';

class ProjectShelfCard extends StatefulWidget {
  const ProjectShelfCard({
    super.key,
    required this.project,
    required this.onTap,
    required this.onSecondaryTap,
  });

  final ProjectRecord project;
  final VoidCallback onTap;
  final ValueChanged<Offset> onSecondaryTap;

  @override
  State<ProjectShelfCard> createState() => _ProjectShelfCardState();
}

class _ProjectShelfCardState extends State<ProjectShelfCard> {
  static const _coverColors = [
    Color(0xFF2E231D),
    Color(0xFFC24616),
    Color(0xFF5A2E34),
    Color(0xFF8C5B28),
    Color(0xFF3D342E),
    Color(0xFF6E3B26),
    Color(0xFF4A352A),
    Color(0xFFA83A10),
  ];

  bool _hovered = false;
  bool _pressed = false;

  Color _coverColor() {
    final hash = widget.project.title.hashCode.abs();
    return _coverColors[hash % _coverColors.length];
  }

  @override
  Widget build(BuildContext context) {
    final base = _coverColor();
    final topColor = Color.lerp(base, Colors.white, 0.3)!;
    final bottomColor = Color.lerp(base, Colors.black, 0.4)!;

    final shadowAlpha = _pressed
        ? 0.10
        : _hovered
        ? 0.18
        : 0.13;
    final shadowBlur = _pressed
        ? 6.0
        : _hovered
        ? 36.0
        : 36.0;
    final shadowOffset = _pressed
        ? const Offset(1, 2)
        : _hovered
        ? const Offset(0, 16)
        : const Offset(0, 16);
    final translateY = _pressed
        ? 0.0
        : _hovered
        ? -6.0
        : 0.0;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (event) {
          if (event.buttons == kSecondaryButton) {
            widget.onSecondaryTap(event.position);
          } else {
            setState(() => _pressed = true);
          }
        },
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(0, translateY, 0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppDesignTokens.radiusLarge),
              boxShadow: [
                BoxShadow(
                  color: const Color(0x382E231D),
                  blurRadius: _hovered ? 0 : 0,
                  offset: _pressed
                      ? const Offset(2, 2)
                      : _hovered
                      ? const Offset(6, 8)
                      : const Offset(4, 5),
                ),
                BoxShadow(
                  color: const Color(0xFF2E231D).withValues(alpha: shadowAlpha),
                  blurRadius: shadowBlur,
                  offset: shadowOffset,
                ),
              ],
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppDesignTokens.radiusLarge,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 20,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: const Color(0x402E231D),
                          width: 1.5,
                        ),
                        borderRadius: BorderRadius.circular(
                          AppDesignTokens.radiusLarge,
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [topColor, base, bottomColor],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            widget.project.title,
                            style: const TextStyle(
                              fontFamily: AppDesignTokens.fontHeading,
                              fontSize: AppDesignTokens.fontSizeHeadline,
                              color: Colors.white,
                              fontWeight: AppDesignTokens.weightBold,
                              height: AppDesignTokens.lineHeightTight,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.project.genre.isNotEmpty
                                ? (widget.project.genre.contains('篇')
                                      ? widget.project.genre
                                      : '长篇 / ${widget.project.genre}')
                                : '长篇',
                            style: const TextStyle(
                              fontFamily: AppDesignTokens.fontCaption,
                              fontSize: AppDesignTokens.fontSizeCaption,
                              color: Color(0xFFE4E4E7),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.project.tag,
                            style: const TextStyle(
                              fontFamily: AppDesignTokens.fontCaption,
                              fontSize: AppDesignTokens.fontSizeCaption,
                              color: Color(0xFFD4D4D8),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3EFE6),
                              borderRadius: BorderRadius.circular(
                                AppDesignTokens.radiusMedium,
                              ),
                            ),
                            child: Text(
                              widget.project.lastOpenedAtMs > 0 ? '继续写' : '打开',
                              style: const TextStyle(
                                fontFamily: AppDesignTokens.fontCaption,
                                fontSize: AppDesignTokens.fontSizeSmall,
                                fontWeight: AppDesignTokens.weightSemibold,
                                color: Color(0xFF2E231D),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: -5,
                  right: 16,
                  child: Container(
                    width: 14,
                    height: 22,
                    decoration: const BoxDecoration(
                      color: Color(0xFFD9541E),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(3),
                        bottom: Radius.circular(2),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProjectInlineNoticeCard extends StatelessWidget {
  const ProjectInlineNoticeCard({
    super.key,
    required this.title,
    required this.message,
    required this.accent,
  });

  final String title;
  final String message;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(message, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class ProjectDialogField extends StatelessWidget {
  const ProjectDialogField({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: appPanelDecoration(
        context,
        color: desktopPalette(context).elevated,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}
