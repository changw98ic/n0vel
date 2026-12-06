import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../domain/story_context_models.dart';

String workbenchContextEntityKindLabel(ContextEntityKind kind) =>
    switch (kind) {
      ContextEntityKind.character => '人物',
      ContextEntityKind.location => '地点',
      ContextEntityKind.prop => '道具',
      ContextEntityKind.worldRule => '规则',
      ContextEntityKind.foreshadowing => '伏笔',
      ContextEntityKind.continuitySummary => '前情',
    };

class WorkbenchEntityHoverCard extends StatelessWidget {
  const WorkbenchEntityHoverCard({
    super.key,
    required this.card,
    this.onOpenDrawer,
    this.onDismiss,
  });

  final ContextEntityCard card;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: DesktopLayoutTokens.projectDetailWidth,
        maxHeight: 360,
      ),
      child: Material(
        color: palette.elevated,
        surfaceTintColor: palette.elevated,
        elevation: AppDesignTokens.elevationMedium,
        shape: RoundedRectangleBorder(
          borderRadius: AppDesignTokens.borderRadiusMedium,
          side: BorderSide(color: palette.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppDesignTokens.space12),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _EntityTag(
                            workbenchContextEntityKindLabel(card.kind),
                          ),
                          const SizedBox(height: AppDesignTokens.space4),
                          Text(
                            card.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          if (card.subtitle.isNotEmpty)
                            Text(
                              card.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium,
                            ),
                        ],
                      ),
                    ),
                    if (onDismiss != null)
                      IconButton(
                        tooltip: '关闭资料卡',
                        onPressed: onDismiss,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.close,
                          size: AppDesignTokens.iconSmall,
                        ),
                      ),
                  ],
                ),
                WorkbenchContextEntityDetails(card: card, compact: true),
                Divider(color: palette.border),
                Row(
                  children: [
                    Expanded(
                      child: WorkbenchContextSourceLabel(
                        provenance: card.provenance,
                      ),
                    ),
                    if (onOpenDrawer != null)
                      TextButton(
                        onPressed: onOpenDrawer,
                        child: const Text('查看详情'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class WorkbenchContextEntityDetails extends StatelessWidget {
  const WorkbenchContextEntityDetails({
    super.key,
    required this.card,
    this.compact = false,
  });

  final ContextEntityCard card;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (card.provenance.conflictNote case final note?) ...[
          const SizedBox(height: AppDesignTokens.space8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                palette.danger.withValues(alpha: AppDesignTokens.shadowMdAlpha),
                compact ? palette.elevated : palette.surface,
              ),
              borderRadius: AppDesignTokens.borderRadiusSmall,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppDesignTokens.space8),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: palette.danger,
                    size: AppDesignTokens.iconSmall,
                    semanticLabel: '设定冲突',
                  ),
                  const SizedBox(width: AppDesignTokens.space8),
                  Expanded(
                    child: Text(note, style: theme.textTheme.labelMedium),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (card.summary.isNotEmpty) ...[
          const SizedBox(height: AppDesignTokens.space8),
          Text(
            card.summary,
            maxLines: compact ? 3 : null,
            overflow: compact ? TextOverflow.ellipsis : null,
            style: theme.textTheme.bodyMedium,
          ),
        ],
        if (card.heldProps.isNotEmpty) ...[
          const SizedBox(height: AppDesignTokens.space8),
          Text('此时持有', style: theme.textTheme.labelLarge),
          const SizedBox(height: AppDesignTokens.space4),
          Wrap(
            spacing: AppDesignTokens.space4,
            runSpacing: AppDesignTokens.space4,
            children: [for (final prop in card.heldProps) _EntityTag(prop)],
          ),
        ],
        if (card.relatedForeshadowing.isNotEmpty) ...[
          const SizedBox(height: AppDesignTokens.space8),
          Text('关联伏笔', style: theme.textTheme.labelLarge),
          for (final hint
              in compact
                  ? card.relatedForeshadowing.take(2)
                  : card.relatedForeshadowing)
            Text(
              hint,
              maxLines: compact ? 1 : null,
              overflow: compact ? TextOverflow.ellipsis : null,
              style: theme.textTheme.labelMedium,
            ),
        ],
        if (card.details.isNotEmpty) ...[
          const SizedBox(height: AppDesignTokens.space8),
          for (final detail in compact ? card.details.take(3) : card.details)
            Text(
              detail,
              maxLines: compact ? 1 : null,
              overflow: compact ? TextOverflow.ellipsis : null,
              style: theme.textTheme.labelMedium,
            ),
        ],
      ],
    );
  }
}

class WorkbenchContextSourceLabel extends StatelessWidget {
  const WorkbenchContextSourceLabel({super.key, required this.provenance});

  final ContextEntityProvenance provenance;

  @override
  Widget build(BuildContext context) {
    final origin = switch (provenance.kind) {
      ContextProvenanceKind.authorBible => '作者设定',
      ContextProvenanceKind.committedProse => '已定稿正文',
    };
    final sceneLabel = provenance.sourceSceneLabel.trim();
    final label = sceneLabel.isEmpty || sceneLabel == origin
        ? '来源：$origin'
        : '来源：$sceneLabel · $origin';
    return Text(
      label,
      style: Theme.of(context).textTheme.labelMedium,
    );
  }
}

class _EntityTag extends StatelessWidget {
  const _EntityTag(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: desktopPalette(context).subtle,
        borderRadius: AppDesignTokens.borderRadiusSmall,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDesignTokens.space8,
          vertical: AppDesignTokens.space4,
        ),
        child: Text(label, style: Theme.of(context).textTheme.labelMedium),
      ),
    );
  }
}
