import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../app/state/app_workspace_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';

enum _ShelfCardMenuAction { open, details, delete }

class ProjectShelfCard extends StatefulWidget {
  const ProjectShelfCard({
    super.key,
    required this.project,
    required this.onTap,
    required this.onSecondaryTap,
    required this.onOpenDetails,
    required this.onDelete,
  });

  static const moreMenuButtonKey = ValueKey<String>(
    'project-shelf-card-more-button',
  );

  final ProjectRecord project;
  final VoidCallback onTap;
  final ValueChanged<Offset> onSecondaryTap;
  final VoidCallback onOpenDetails;
  final VoidCallback onDelete;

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

  String _genreLabel() {
    final genre = widget.project.genre;
    if (genre.isEmpty) return '长篇';
    return genre.contains('篇') ? genre : '长篇 / $genre';
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final base = _coverColor();
    final topColor = Color.lerp(base, Colors.white, 0.3)!;
    final bottomColor = Color.lerp(base, Colors.black, 0.4)!;
    final genreLabel = _genreLabel();

    final shadowAlpha = _pressed
        ? 0.08
        : _hovered
        ? 0.16
        : 0.10;
    final shadowBlur = _pressed
        ? 6.0
        : _hovered
        ? 20.0
        : 12.0;
    final shadowOffset = _pressed
        ? const Offset(0, 2)
        : _hovered
        ? const Offset(0, 8)
        : const Offset(0, 4);
    final translateY = _pressed || !_hovered ? 0.0 : -2.0;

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
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, translateY, 0),
          decoration: BoxDecoration(
            borderRadius: AppDesignTokens.borderRadiusLarge,
            boxShadow: [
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
                child: Semantics(
                  button: true,
                  label: '打开作品《${widget.project.title}》',
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: AppDesignTokens.borderRadiusLarge,
                    clipBehavior: Clip.antiAlias,
                    child: Ink(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: const Color(0x402E231D),
                          width: 1.5,
                        ),
                        borderRadius: AppDesignTokens.borderRadiusLarge,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [topColor, base, bottomColor],
                        ),
                      ),
                      child: InkWell(
                        borderRadius: AppDesignTokens.borderRadiusLarge,
                        onTap: widget.onTap,
                        focusColor: Colors.white.withValues(alpha: 0.10),
                        hoverColor: Colors.white.withValues(alpha: 0.04),
                        splashColor: Colors.white.withValues(alpha: 0.10),
                        highlightColor: Colors.transparent,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 40),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(
                                      AppDesignTokens.radiusSmall,
                                    ),
                                  ),
                                  child: Text(
                                    genreLabel,
                                    style: const TextStyle(
                                      fontFamily: AppDesignTokens.fontCaption,
                                      fontSize: AppDesignTokens.fontSizeCaption,
                                      color: Color(0xFFF4F4F5),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const Spacer(),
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
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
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
                                    child: const Text(
                                      '去写作',
                                      style: TextStyle(
                                        fontFamily: AppDesignTokens.fontCaption,
                                        fontSize: AppDesignTokens.fontSizeSmall,
                                        fontWeight:
                                            AppDesignTokens.weightSemibold,
                                        color: Color(0xFF2E231D),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      widget.project.tag,
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        fontFamily: AppDesignTokens.fontCaption,
                                        fontSize:
                                            AppDesignTokens.fontSizeCaption,
                                        color: Color(0xFFD4D4D8),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: PopupMenuButton<_ShelfCardMenuAction>(
                  key: ProjectShelfCard.moreMenuButtonKey,
                  tooltip: '更多操作',
                  padding: EdgeInsets.zero,
                  position: PopupMenuPosition.under,
                  color: palette.elevated,
                  onSelected: (action) {
                    switch (action) {
                      case _ShelfCardMenuAction.open:
                        widget.onTap();
                      case _ShelfCardMenuAction.details:
                        widget.onOpenDetails();
                      case _ShelfCardMenuAction.delete:
                        widget.onDelete();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: _ShelfCardMenuAction.open,
                      child: Text('打开作品'),
                    ),
                    const PopupMenuItem(
                      value: _ShelfCardMenuAction.details,
                      child: Text('作品资料'),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: _ShelfCardMenuAction.delete,
                      child: Text(
                        '删除',
                        style: TextStyle(color: palette.danger),
                      ),
                    ),
                  ],
                  icon: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.more_horiz,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: -5,
                right: 52,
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
