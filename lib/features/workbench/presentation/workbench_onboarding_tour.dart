import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';

class _TutorialStepItem {
  const _TutorialStepItem({
    required this.num,
    required this.action,
    required this.detail,
  });

  final String num;
  final String action;
  final String detail;
}

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.tabLabel,
    required this.title,
    required this.summary,
    required this.steps,
  });

  final String tabLabel;
  final String title;
  final String summary;
  final List<_TutorialStepItem> steps;
}

const _onboardingSlides = <_OnboardingSlide>[
  _OnboardingSlide(
    tabLabel: '1. 开书与写作',
    title: '开书与写作',
    summary: '两种方式新建作品，正文自带中文排版和专注写作。AI 是可选能力，需要时再连接。',
    steps: [
      _TutorialStepItem(
        num: '①',
        action: '新建作品',
        detail: '选「先写草稿」直接开写，或选「构建完整作品」先规划大纲和设定。',
      ),
      _TutorialStepItem(
        num: '②',
        action: '排版与专注',
        detail: '顶栏「排版」统一首行缩进和段间距；「专注」隐藏边栏，按 Esc 退出。',
      ),
      _TutorialStepItem(
        num: '③',
        action: '按需连接 AI',
        detail: '不连接也能正常写作；需要 AI 改稿时，再到设置里连接模型。',
      ),
    ],
  ),
  _OnboardingSlide(
    tabLabel: '2. 划词批改',
    title: '划词批改',
    summary: '在正文里标出想改的句子，让 AI 给出逐条建议，确认后再写回正文。',
    steps: [
      _TutorialStepItem(
        num: '①',
        action: '添加标注',
        detail: '选中句子后右键或 Control+点击，选「快速标注」，写下修改意见。',
      ),
      _TutorialStepItem(
        num: '②',
        action: 'AI 批量修订',
        detail: '打开右侧「批改」，点「AI 批量修订」生成修改方案。',
      ),
      _TutorialStepItem(
        num: '③',
        action: '逐条对比采纳',
        detail: '红删绿增对照原文，勾选满意改动后点「接受变更」写回。',
      ),
    ],
  ),
  _OnboardingSlide(
    tabLabel: '3. 对照、资料与快照',
    title: '对照、资料与快照',
    summary: '长篇常用的对照、上下文、对白和版本快照，都在右侧工具栏和「更多」菜单里。',
    steps: [
      _TutorialStepItem(
        num: '①',
        action: '分屏对照',
        detail: '打开右侧「对照」，一边写当前章，一边翻看前文。',
      ),
      _TutorialStepItem(
        num: '②',
        action: '上下文、对白与分场',
        detail: '「上下文」随时查人物、世界观和本场目标；「更多」里的「对白」按角色筛选台词，「分场」保存局部审阅。',
      ),
      _TutorialStepItem(
        num: '③',
        action: '版本快照',
        detail: '按 ⌘S 或打开「更多」里的「版本快照」保存当前正文，可对比改动并恢复。',
      ),
    ],
  ),
];

Future<void> showOnboardingCarouselDialog(
  BuildContext context, {
  VoidCallback? onFinished,
}) {
  return showDialog<void>(
    context: context,
    barrierLabel: '关闭新手教程',
    builder: (dialogContext) =>
        _OnboardingCarouselDialog(onFinished: onFinished),
  ).whenComplete(() => onFinished?.call());
}

class _OnboardingCarouselDialog extends StatefulWidget {
  const _OnboardingCarouselDialog({this.onFinished});

  static const dialogKey = ValueKey<String>('onboarding-carousel-dialog');

  final VoidCallback? onFinished;

  @override
  State<_OnboardingCarouselDialog> createState() =>
      _OnboardingCarouselDialogState();
}

class _OnboardingCarouselDialogState extends State<_OnboardingCarouselDialog> {
  final PageController _pageController = PageController();
  int _pageIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final isFirst = _pageIndex == 0;
    final isLast = _pageIndex == _onboardingSlides.length - 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final modalWidth = math.min(
          980.0,
          math.max(640.0, constraints.maxWidth - 96),
        );
        final modalHeight = math.min(
          680.0,
          math.max(520.0, constraints.maxHeight - 96),
        );
        return Dialog(
          key: _OnboardingCarouselDialog.dialogKey,
          insetPadding: const EdgeInsets.all(24),
          backgroundColor: palette.elevated,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: AppDesignTokens.borderRadiusLarge,
            side: BorderSide(color: palette.borderStrong),
          ),
          child: SizedBox(
            width: modalWidth,
            height: modalHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(24, 16, 16, 0),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: palette.border)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 4,
                            height: 18,
                            decoration: BoxDecoration(
                              color: appImpastoVermilion,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'n0vel 使用指南',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: AppDesignTokens.weightBold,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '随时可点击右上角 ? 图标再次查看',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.tertiaryText,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: '关闭',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.of(context).pop(),
                            icon: Icon(
                              Icons.close,
                              size: 18,
                              color: palette.secondaryText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (var i = 0; i < _onboardingSlides.length; i++)
                            InkWell(
                              onTap: () => _goToPage(i),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: i == _pageIndex
                                          ? appImpastoVermilion
                                          : Colors.transparent,
                                      width: 2,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  _onboardingSlides[i].tabLabel,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: i == _pageIndex
                                        ? palette.foregroundPrimary
                                        : palette.secondaryText,
                                    fontWeight: i == _pageIndex
                                        ? AppDesignTokens.weightSemibold
                                        : AppDesignTokens.weightRegular,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: _onboardingSlides.length,
                    onPageChanged: (index) =>
                        setState(() => _pageIndex = index),
                    itemBuilder: (context, index) {
                      final slide = _onboardingSlides[index];
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              slide.title,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: AppDesignTokens.weightBold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              slide.summary,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: palette.secondaryText,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    flex: 6,
                                    child: _SlideIllustration(index: index),
                                  ),
                                  const SizedBox(width: 20),
                                  Expanded(
                                    flex: 4,
                                    child: SingleChildScrollView(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          for (
                                            var i = 0;
                                            i < slide.steps.length;
                                            i++
                                          )
                                            Padding(
                                              padding: EdgeInsets.only(
                                                bottom:
                                                    i < slide.steps.length - 1
                                                    ? 12
                                                    : 0,
                                              ),
                                              child: _StepInstructionCard(
                                                step: slide.steps[i],
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: palette.border)),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: isFirst
                              ? TextButton(
                                  onPressed: () => Navigator.of(context).pop(),
                                  child: const Text('跳过教程'),
                                )
                              : OutlinedButton(
                                  onPressed: () => _goToPage(_pageIndex - 1),
                                  child: const Text('上一步'),
                                ),
                        ),
                      ),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < _onboardingSlides.length; i++)
                              GestureDetector(
                                onTap: () => _goToPage(i),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  width: i == _pageIndex ? 24 : 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: i == _pageIndex
                                        ? appImpastoVermilion
                                        : palette.borderStrong,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton(
                            onPressed: () {
                              if (isLast) {
                                Navigator.of(context).pop();
                              } else {
                                _goToPage(_pageIndex + 1);
                              }
                            },
                            child: Text(isLast ? '开始写作' : '下一步'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StepInstructionCard extends StatelessWidget {
  const _StepInstructionCard({required this.step});

  final _TutorialStepItem step;

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(color: palette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: appImpastoVermilion.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              step.num,
              style: theme.textTheme.labelMedium?.copyWith(
                color: appImpastoVermilion,
                fontWeight: AppDesignTokens.weightBold,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.action,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: AppDesignTokens.weightBold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  step.detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.secondaryText,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SlideIllustration extends StatelessWidget {
  const _SlideIllustration({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(color: palette.border),
      ),
      child: switch (index) {
        0 => _buildCreateAndWriteMock(context, palette),
        1 => _buildQuickMarkDiffMock(context, palette),
        _ => _buildCompareDialogueMock(context, palette),
      },
    );
  }

  Widget _buildCreateAndWriteMock(
    BuildContext context,
    DesktopPalette palette,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _windowBar(
          palette,
          theme,
          title: '第 1 章 · 正文',
          badge: '② 一键排版 · 专注 (Esc)',
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            children: [
              Expanded(
                flex: 6,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: palette.elevated,
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _calloutPin('②'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '自动首行空两格排版',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: AppDesignTokens.weightSemibold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '　　潮水退去之后，码头石阶上留着一层发冷的盐霜。林澄提着煤油灯走过第三根系缆桩。',
                        style: theme.textTheme.bodySmall?.copyWith(height: 1.7),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '　　“你比约定晚了二十分钟。”礁石阴影里有人开口，声音压得很低。',
                        style: theme.textTheme.bodySmall?.copyWith(height: 1.7),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          _calloutPin('③'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'AI 可选，需要时到设置里连接',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: palette.tertiaryText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 4,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.sidebar,
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _calloutPin('①'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '新建作品两种模式',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: AppDesignTokens.weightSemibold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _modeCard(
                        palette,
                        theme,
                        '构建完整作品',
                        '自动生成梗概、人物、世界观与章节大纲',
                        active: true,
                      ),
                      const SizedBox(height: 8),
                      _modeCard(
                        palette,
                        theme,
                        '先写草稿',
                        '跳过规划，一键直接进入稿纸开写',
                        active: false,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuickMarkDiffMock(BuildContext context, DesktopPalette palette) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _windowBar(
          palette,
          theme,
          title: '正文划词标注 → 右侧「批改」',
          badge: '右键「快速标注」或 Control+点击',
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: palette.elevated,
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _calloutPin('①'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '选中句子添加标注',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: AppDesignTokens.weightSemibold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: appImpastoVermilion.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '“他慢慢转过身，叹了口气，显得有些无奈。”',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: AppDesignTokens.weightMedium,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: palette.subtle,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: appImpastoVermilion),
                        ),
                        child: Text(
                          '标注：动作太松散，改成克制但紧绷的反应',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: appImpastoVermilion,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 5,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: palette.elevated,
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _calloutPin('②'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'AI 批量修订 · 修改前后对比',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: AppDesignTokens.weightSemibold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: palette.danger.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '- 他慢慢转过身，叹了口气，显得有些无奈。',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: palette.danger,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: palette.success.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '+ 他没有回头，只把指节按在冰凉的铁栏杆上。',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: palette.success,
                            fontWeight: AppDesignTokens.weightMedium,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _calloutPin('③'),
                          _chip(palette, theme, '采纳写回', active: true),
                          _chip(palette, theme, '跳过保留原稿', active: false),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompareDialogueMock(
    BuildContext context,
    DesktopPalette palette,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _windowBar(
          palette,
          theme,
          title: '右侧工具栏：对照 · 上下文 · 更多',
          badge: '版本快照 · ⌘S',
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.elevated,
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _calloutPin('①'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '分屏对照前文',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: AppDesignTokens.weightSemibold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _modeCard(
                        palette,
                        theme,
                        '左：第 5 章（正在写）',
                        '对照第 1 章埋下的船票印泥细节',
                        active: true,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _calloutPin('②'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '本场目标与设定卡',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: AppDesignTokens.weightSemibold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _chip(palette, theme, '目标：查清内鬼', active: false),
                          _chip(palette, theme, '林澄', active: false),
                          _chip(palette, theme, '北栈房', active: false),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.sidebar,
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _calloutPin('③'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '按角色筛选对白',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: AppDesignTokens.weightSemibold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        children: [
                          _chip(palette, theme, '全部 (6)', active: false),
                          _chip(palette, theme, '林澄 (3)', active: true),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCEAD8),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '林澄：“账本不在海关库房，我绕去北栈房核了一遍。”',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: const Color(0xFF1F2A1E),
                            height: 1.45,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '大改前按 ⌘S 存版本快照，随时查看历史版本对比并恢复',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: palette.tertiaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _windowBar(
    DesktopPalette palette,
    ThemeData theme, {
    required String title,
    required String badge,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: palette.foregroundPrimary,
              fontWeight: AppDesignTokens.weightSemibold,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: palette.elevated,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: palette.border),
          ),
          child: Text(
            badge,
            style: theme.textTheme.labelSmall?.copyWith(
              color: palette.secondaryText,
            ),
          ),
        ),
      ],
    );
  }

  Widget _calloutPin(String num) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: appImpastoVermilion,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        num,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _chip(
    DesktopPalette palette,
    ThemeData theme,
    String label, {
    required bool active,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: active ? palette.surfaceInverse : palette.subtle,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: active ? palette.surfaceInverse : palette.border,
        ),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: active ? palette.foregroundInverse : palette.secondaryText,
          fontWeight: active
              ? AppDesignTokens.weightSemibold
              : AppDesignTokens.weightRegular,
        ),
      ),
    );
  }

  Widget _modeCard(
    DesktopPalette palette,
    ThemeData theme,
    String title,
    String detail, {
    required bool active,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: active
            ? appImpastoVermilion.withValues(alpha: 0.08)
            : palette.elevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: active ? appImpastoVermilion : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: AppDesignTokens.weightBold,
              color: active ? appImpastoVermilion : palette.foregroundPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            style: theme.textTheme.labelSmall?.copyWith(
              color: palette.secondaryText,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
