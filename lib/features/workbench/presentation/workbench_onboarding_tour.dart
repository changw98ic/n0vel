import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.title,
    required this.description,
    required this.tag,
  });

  final String title;
  final String description;
  final String tag;
}

const _onboardingSlides = <_OnboardingSlide>[
  _OnboardingSlide(
    tag: '01 · 写作与 AI 协同',
    title: '左稿纸，右 AI 助手',
    description: '正文自动按中文小说首行空两格排版，顶栏「排版」一键整理缩进与段距；右侧 AI 随时陪你推演剧情、续写与润色。',
  ),
  _OnboardingSlide(
    tag: '02 · 精准改稿',
    title: '划词标注，AI 批量修订',
    description: '选中任意句子右键或按 ⌘+点击写下批注；切到右侧「批改」后，AI 会逐条生成修改建议并支持对比采纳。',
  ),
  _OnboardingSlide(
    tag: '03 · 长篇连贯',
    title: '多章对照，设定随时查',
    description: '点右侧「对照」可边写边翻前文任意章节；「设定」面板随时记录本场目标、人物关系与世界观，长篇不吃书。',
  ),
  _OnboardingSlide(
    tag: '04 · 精修与隐私',
    title: '对白精修，原稿不外泄',
    description: '「对白」自动提取全章台词并按角色筛选；AI 默认不联网以保护未公开原稿，只有手动开启「联网查证」才会搜索外部资料。',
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

    return Dialog(
      key: _OnboardingCarouselDialog.dialogKey,
      backgroundColor: palette.elevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: AppDesignTokens.borderRadiusLarge,
        side: BorderSide(color: palette.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 4,
                    height: 16,
                    decoration: BoxDecoration(
                      color: appImpastoVermilion,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'n0vel 快速上手',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: AppDesignTokens.weightBold,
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
              const SizedBox(height: 16),
              SizedBox(
                height: 316,
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _onboardingSlides.length,
                  onPageChanged: (index) => setState(() => _pageIndex = index),
                  itemBuilder: (context, index) {
                    final slide = _onboardingSlides[index];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SlideIllustration(index: index),
                        const SizedBox(height: 18),
                        Text(
                          slide.tag,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: appImpastoVermilion,
                            fontWeight: AppDesignTokens.weightSemibold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          slide.title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: AppDesignTokens.weightBold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          slide.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.secondaryText,
                            height: 1.55,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: isFirst
                          ? TextButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('跳过'),
                            )
                          : OutlinedButton(
                              onPressed: () => _goToPage(_pageIndex - 1),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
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
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              width: i == _pageIndex ? 20 : 7,
                              height: 7,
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
                    width: 96,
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
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(isLast ? '开始写作' : '下一步'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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
      height: 184,
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(color: palette.border),
      ),
      child: switch (index) {
        0 => _buildSplitWritingMock(context, palette),
        1 => _buildQuickMarkDiffMock(context, palette),
        2 => _buildCompareGoalMock(context, palette),
        _ => _buildDialoguePrivacyMock(context, palette),
      },
    );
  }

  Widget _buildSplitWritingMock(BuildContext context, DesktopPalette palette) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          flex: 6,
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
                    Text(
                      '第一章 · 潮起',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: AppDesignTokens.weightSemibold,
                      ),
                    ),
                    const Spacer(),
                    _miniTag(palette, theme, '排版', highlight: false),
                  ],
                ),
                const SizedBox(height: 10),
                _mockLine(palette, indent: true, widthFactor: 0.92),
                const SizedBox(height: 6),
                _mockLine(palette, indent: false, widthFactor: 0.78),
                const SizedBox(height: 10),
                _mockLine(palette, indent: true, widthFactor: 0.88),
                const SizedBox(height: 6),
                _mockLine(palette, indent: false, widthFactor: 0.64),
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
                    const Icon(
                      Icons.auto_awesome,
                      size: 13,
                      color: appImpastoVermilion,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'AI 对话',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: AppDesignTokens.weightSemibold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: palette.elevated,
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    '帮我接着这段码头对峙，把紧张感推高一点…',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.secondaryText,
                      height: 1.4,
                    ),
                  ),
                ),
                const Spacer(),
                Row(
                  children: [
                    _miniTag(palette, theme, '续写', highlight: true),
                    const SizedBox(width: 6),
                    _miniTag(palette, theme, '改写', highlight: false),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickMarkDiffMock(BuildContext context, DesktopPalette palette) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          flex: 5,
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
                Text(
                  '划词批注',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: palette.tertiaryText,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: appImpastoVermilion.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '“他慢慢转过身，叹了口气。”',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: AppDesignTokens.weightMedium,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '批注：动作太松，改成克制但紧绷的反应',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: appImpastoVermilion,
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
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.elevated,
              borderRadius: AppDesignTokens.borderRadiusSmall,
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI 修订建议',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: AppDesignTokens.weightSemibold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '“他没有回头，只把指节按在冰凉的铁栏杆上。”',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.success,
                    height: 1.4,
                  ),
                ),
                const Spacer(),
                Row(
                  children: [
                    _miniTag(palette, theme, '采纳', highlight: true),
                    const SizedBox(width: 6),
                    _miniTag(palette, theme, '跳过', highlight: false),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompareGoalMock(BuildContext context, DesktopPalette palette) {
    final theme = Theme.of(context);
    return Row(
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
                Text(
                  '正在写作 · 第 5 章',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: AppDesignTokens.weightSemibold,
                  ),
                ),
                const SizedBox(height: 10),
                _mockLine(palette, indent: true, widthFactor: 0.9),
                const SizedBox(height: 6),
                _mockLine(palette, indent: false, widthFactor: 0.8),
                const Spacer(),
                _miniTag(palette, theme, '本场目标：揭示船票来源', highlight: true),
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
                Text(
                  '对照参考 · 第 1 章',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: palette.secondaryText,
                    fontWeight: AppDesignTokens.weightSemibold,
                  ),
                ),
                const SizedBox(height: 10),
                _mockLine(palette, indent: true, widthFactor: 0.86),
                const SizedBox(height: 6),
                _mockLine(palette, indent: false, widthFactor: 0.72),
                const Spacer(),
                Wrap(
                  spacing: 6,
                  children: [
                    _miniTag(palette, theme, '林澄', highlight: false),
                    _miniTag(palette, theme, '北栈房', highlight: false),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDialoguePrivacyMock(
    BuildContext context,
    DesktopPalette palette,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _miniTag(palette, theme, '全部对白 (6)', highlight: false),
            const SizedBox(width: 6),
            _miniTag(palette, theme, '林澄 (3)', highlight: true),
            const SizedBox(width: 6),
            _miniTag(palette, theme, '陈督察 (3)', highlight: false),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFDCEAD8),
            borderRadius: AppDesignTokens.borderRadiusSmall,
          ),
          child: Text(
            '林澄：“账本不在海关库房，我绕去北栈房核了一遍。”',
            style: theme.textTheme.bodySmall?.copyWith(
              color: const Color(0xFF1F2A1E),
              fontWeight: AppDesignTokens.weightMedium,
            ),
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: palette.elevated,
            borderRadius: AppDesignTokens.borderRadiusSmall,
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              Icon(Icons.lock_outline, size: 14, color: palette.success),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '默认离线保护原稿 · 需要查资料时再手动开启「联网查证」',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: palette.secondaryText,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mockLine(
    DesktopPalette palette, {
    required bool indent,
    required double widthFactor,
  }) {
    return Padding(
      padding: EdgeInsets.only(left: indent ? 18 : 0),
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: 7,
          decoration: BoxDecoration(
            color: palette.borderStrong.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }

  Widget _miniTag(
    DesktopPalette palette,
    ThemeData theme,
    String label, {
    required bool highlight,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight
            ? appImpastoVermilion.withValues(alpha: 0.14)
            : palette.elevated,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: highlight ? appImpastoVermilion : palette.border,
        ),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: highlight ? appImpastoVermilion : palette.secondaryText,
          fontWeight: highlight
              ? AppDesignTokens.weightSemibold
              : AppDesignTokens.weightRegular,
        ),
      ),
    );
  }
}
