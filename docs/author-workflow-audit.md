# Novel 桌面端作者交互审查

作者能顺利写下第一句。更需要优先修复的是写成几章以后的事：查一句旧稿要到对的位置，改稿后要知道保存了什么，交稿时要拿到文件。即使作者从头到尾只手写，这三件事也应成立。

## 范围与证据

覆盖书架、工作台、设置及 16 个功能页面，也包括工作台侧栏和可选试写插件。以本次审查时的工作区为准。首次使用流程由真实 Flutter 桌面组件、空测试书库和未连接 AI 的状态走查，分辨率为 1440 × 900。其余结论来自页面按钮及其实际调用的代码。未使用作者的私人稿件，未做作者访谈、读屏测试或跨平台可用性测试。表中的优先级是按任务是否中断、是否涉及稿件、是否需要返工做出的判断。[主页面登记](../lib/app/navigation/core_routes.dart) · [功能页面登记](../lib/app/navigation/feature_routes.dart)

## 第一次写下正文

| 步骤 | 实际操作与结果 | 判断 |
|---|---|---|
| 1 | 打开空书架，看到「新建作品」，下方还有教程、导入和 AI 设置。[画面](assets/author-workflow/01-shelf.png) | 新建入口清楚。 |
| 2 | 点「新建作品」，默认打开「完整开书」，焦点在书名，提供题材、灵感和 AI 共创。[画面](assets/author-workflow/02-create.png) | 先做企划的作者顺手；只有一句灵感的作者需要另选模式。 |
| 3 | 切到「仅创建草稿」，书名可留空。[画面](assets/author-workflow/03-draft-mode.png) | 支持先写后命名，这项能力值得直接放到书架。 |
| 4 | 点「立即开写」，正文自动获得焦点；未连接 AI 的侧栏和排版教程同时展开。[画面](assets/author-workflow/04-workbench.png) | 手写可以直接开始。此时最醒目的辅助操作是配置 AI 和排版，容易被误读为前置步骤。 |
| 5 | 输入测试句，约两秒后状态栏显示「14 字」「已保存」。[画面](assets/author-workflow/05-writing.png) | 输入、字数、保存反馈构成了完整的一步。应保留。 |

## 从开书到交稿的交互地图

| 作者要做的事 | 当前入口及结果 | 对写作的影响 |
|---|---|---|
| 找回作品，接着写 | 书架搜索、排序或打开作品，回到最近章节。 | 最近写到哪一章会被大纲浏览改变，见下表。 |
| 记灵感、定企划 | 新建向导可先建草稿，或生成梗概、人物、世界和章节，再一起建书。 | 尚未建书的企划留在弹窗里；只想改一个人物或保留部分建议时，需要整案调整或建书后再改。[开书向导](../lib/features/projects/presentation/new_work_wizard_dialog.dart#L460) |
| 搭结构、查资料 | 作品档案汇集章节大纲、人物、世界和文风。故事弧时间线用于看情节线和待回收的伏笔。 | 大纲同时承担浏览与选定当前章。人物和世界条目用章名标签关联场景，故事较长或出现同名章节时，定位成本上升。[大纲](../lib/features/scenes/presentation/scene_management_page.dart#L145) · [人物关联](../lib/features/characters/presentation/character_library_page.dart#L424) · [世界关联](../lib/features/worldbuilding/presentation/worldbuilding_page.dart#L613) · [时间线](../lib/features/story_arc/presentation/story_arc_timeline_page.dart) |
| 写正文、增章、对照 | 工作台支持直接输入、自动保存、选章、排版、专注、对白与资料对照。 | 开书允许无标题，工作台中新建空标题章节却会关闭弹窗且不创建。作者跨章查前文再回来还要重找原句。[新建章节](../lib/features/workbench/presentation/workbench_shell_actions.dart#L248) · [换章位置](../lib/features/workbench/presentation/workbench_shell_page.dart#L386) |
| 让 AI 辅助写作 | 设置中选择自有密钥、本地 ACP 或账号服务。工作台提供对话与选区提问。可选的多角色试写工作室支持启动、取消、查看候选、采纳或拒绝，并提供推演监控。 | 手写可绕过配置，候选稿由作者决定是否采用。长选区提问放进输入框的引文只含开头 200 个文本单元，作者可能以为已引用整段。[选区提问](../lib/features/workbench/presentation/workbench_shell_actions.dart#L1379) · [试写插件](../lib/features/story_generation/plugin/multi_agent_story_studio_plugin.dart#L244) |
| 回读、搜伏笔、回到原句 | 阅读模式可翻页。全文搜索列出匹配项，可点击结果。 | 从搜索跳转时目标章节没有传给阅读页。阅读页「返回写作」执行返回上页，在这个入口实际回到搜索。[搜索跳转](../lib/features/search/presentation/fulltext_search_page.dart#L290) · [阅读导航](../lib/features/reading/presentation/reading_mode_page.dart#L97) |
| 审稿、修订、标记完成 | 修订中心连接一致性检查、改稿任务和进度看板。工作台另有批改、评分与恢复点。 | 一致性检查可跳到场景，工作台批改可回证据位置。独立改稿任务卡却只能读引用、改状态。标为「章节评分」的输入是当前场景正文；多场景章的作者可能误解评分范围。[检查跳转](../lib/features/audit/presentation/audit_center_page.dart#L429) · [改稿卡](../lib/features/review_tasks/presentation/review_task_panel.dart#L151) · [评分输入](../lib/features/workbench/presentation/workbench_shell_actions.dart#L1783) |
| 看产量、排进度 | 写作统计有每日数字与目标；进度页按状态展示场景，并引导到导出。 | 手写完稿可能仍被列为「未开始」。「今日字数」与「今日新增」也容易混淆：昨天写了 3000 字，今天只加 1 字，当天编辑过的这章会分别贡献 3001 和 1。[进度计算](../lib/features/production_board/domain/production_board_models.dart#L234) · [统计计算](../lib/features/writing_stats/data/writing_stats_service.dart#L117) |
| 保存、比较、找回旧稿 | 正文自动保存；支持手动恢复点、版本历史和对比。恢复旧稿前会保护当前稿。异常退出时可选择备份。 | 常用保存键只建立恢复点。异常退出弹窗显示时间和大小，难判断哪份包含昨晚最后写的一段。[恢复点](../lib/features/workbench/presentation/workbench_shell_actions.dart#L340) · [恢复前保护](../lib/features/workbench/presentation/workbench_shell_actions.dart#L416) · [异常退出弹窗](../lib/app/widgets/crash_recovery_dialog.dart#L22) |
| 搬入旧作、交稿、备份工程 | 书架有导入，进度页有导出入口；传输页可选 Markdown、HTML、TXT、JSON 等格式和范围。 | **该页的稿件与工程导出按钮只显示开发中，工程导入按钮只刷新摘要。** 数据层已有转换代码，作者在这个页面仍拿不到文件。[按钮实际行为](../lib/features/import_export/presentation/project_import_export_page.dart#L681) · [格式转换](../lib/features/import_export/data/standard_format_exporter.dart) |

## 优先级与验收

| 顺序 | 现在发生什么 | 建议改动与可复现的验收 |
|---|---|---|
| 1 · 交付被阻断 | 导出走到最后一步仍没有文件，导入操作没有选包和载入结果。 | 先打通最小交稿链路：两章各写一句，导出 TXT，打开文件核对顺序、标题、正文。工程包用另一个空书库实际导入，再核对章节与资料。只有文件写入成功才显示完成。[传输页](../lib/features/import_export/presentation/project_import_export_page.dart#L687) |
| 2 · 错稿 | 在第一章搜索第十章独有的一句，点命中项会打开当前草稿。 | 传递作品、章节和命中位置，打开后高亮原句，提供「在这里修改」。验收包含同章多次命中及从搜索返回。[搜索](../lib/features/search/presentation/fulltext_search_page.dart#L290) · [阅读取稿](../lib/features/reading/presentation/reading_mode_page.dart#L262) |
| 3 · 保存容易误判 | Ctrl/Cmd+S 只写版本库。离开前正文保存失败时，「放弃离开」会实际继续离开。 | 快捷键先完成正文保存，能区分「正文已保存」「恢复点已创建」。用存储写入失败模拟换章，按钮明确为「留在本章」「重试保存」「不保存，仍然离开」。[快捷键](../lib/app/keyboard/app_shortcuts.dart#L94) · [保存](../lib/features/workbench/presentation/workbench_shell_actions.dart#L340) · [离开确认](../lib/features/workbench/presentation/workbench_shell_actions.dart#L169) |
| 4 · 续写位置丢失 | 大纲单击即更新当前写作章及最近位置。切换章节时重建撤销记录，光标落到章末。 | 把「查看」和「去写这章」分开。第三章中间停笔，查看第八章资料后继续写，应回第三章原段。主动换章再回来，也要记住上次编辑位置。另测返回后的撤销范围。[大纲选择](../lib/features/scenes/presentation/scene_management_page.dart#L166) · [写作位置](../lib/app/state/workspace_project_scene_ops.dart#L318) · [编辑器](../lib/features/workbench/presentation/workbench_shell_page.dart#L386) |
| 5 · 手写进度失真 | 作者可以手动标记写完，写作进度页只根据 AI 生成记录判定状态。 | 纯手写两章，手动完成其中一章；看板应如实展示两章的写作状态。AI 是否试写、是否通过评审可另行标记。统计页优先显示「今日净增」，改旧稿也有明确口径。[标记完成](../lib/features/workbench/presentation/workbench_shell_actions.dart#L1737) · [看板](../lib/features/production_board/domain/production_board_models.dart#L234) |
| 6 · 改稿待办缺下一步 | 任务卡有原文引用，作者却要另行搜索才能修改。 | 点引用直接到对应章节和段落。改完返回仍看到同一条任务，可标记完成。复用现有批改抽屉的证据定位行为。[任务卡](../lib/features/review_tasks/presentation/review_task_panel.dart#L151) · [批改抽屉](../lib/features/workbench/presentation/workbench_revision_studio_drawer.dart#L64) |
| 7 · 开书和增章不够连贯 | 快记一句需要先切模式；企划弹窗关闭后，尚未提交的输入与方案会丢失；新章节留空标题点保存又会无提示退出。 | 书架给「直接写」一个独立入口。开书方案可暂存或逐项编辑。空章名默认用下一章序号，或保留弹窗明确提示。验收包含不填书名、误关向导、只接受一个角色。[向导状态](../lib/features/projects/presentation/new_work_wizard_dialog.dart#L66) · [正式建书](../lib/features/projects/presentation/project_list_page.dart#L890) · [增章](../lib/features/workbench/presentation/workbench_shell_actions.dart#L248) |
| 8 · 章与场景含义不一致 | 大纲按章节标签分组，却把组内场景也称作章节；「章节评分」实际只收到当前场景正文。 | 用一个含两场景的章节做验收：目录应显示「1 章、2 场景」；评分明确覆盖当前场景或整章；关联人物时能按章名与场景名区分同名项。[目录计数](../lib/features/scenes/presentation/scene_management_page.dart#L153) · [评分](../lib/features/workbench/presentation/workbench_shell_actions.dart#L1783) |

## 需要作者试用来决定的事

- **即兴写作者与先列大纲的作者。** 让两组人从空书架开始，分别记下一句灵感、搭好三章企划。观察首次输入要找几个入口，以及默认展示 AI 和教程是否妨碍他们。现有测试已证明手写可用，作者偏好还需实测。
- **长篇作者。** 用含重复章名、上百场景的测试书，把人物关联到某一幕，再从改稿任务回到那一幕。记录是否需要记编号或手动再搜。此场景也能检验资料标签是否需要搜索。
- **恢复稿件。** 准备两份字节数相近、末段不同的备份，请作者选出昨晚写完的一份。可尝试补充作品、章节与末段预览，观察能否减少猜测。
- **键盘和辅助阅读。** 正文自动获得焦点是实测优点。首屏部分工具采用图标，保存状态和教程提示文字较小；应另测纯键盘操作、系统放大和读屏名称。截图无法证明读屏可用性。

值得保留的行为包括无标题起稿、正文自动获得焦点、字数与保存反馈、AI 候选由作者采纳，以及恢复旧稿前先留一份当前稿。这些行为让作者随时能开始写，也能放心试改。

## 修复进展同步（关联 #113 / #116）

以下审查项已在 `feat/workbench-v2-phase1` 分支代码层落地并补充自动化测试覆盖：
- **文件导入导出**：传输页已接通真实文件写入与工程包读取（[project_import_export_page.dart:428](../lib/features/import_export/presentation/project_import_export_page.dart#L428)）。
- **搜索跳转目标场景**：全文搜索点击命中项时已将目标场景传入阅读页（[fulltext_search_page.dart:291](../lib/features/search/presentation/fulltext_search_page.dart#L291)）。
- **恢复点与定稿解耦**：保存手动恢复点不再将草稿自动标为「已精校定稿」或触发自动评分；编辑已完成稿时自动回退为「修订中」（[#116](https://github.com/changw98ic/n0vel/issues/116)）。
- **评分范围、赛道与中断恢复**：面板明确标注「评分范围：当前场景正文」，切换赛道时明确提示旧报告所属原赛道，仅对同口径历史报告计算改稿差值，并在重启时自动恢复异常中断的 `queued`/`running` 报告（[#116](https://github.com/changw98ic/n0vel/issues/116)）。

以下事项仍需在真实桌面安装包上手工走查确认：
- 文件选择器弹窗交互、导出文件实查与跨书库导入复核；
- 搜索命中原句精准定位与从阅读页返回写作的导航体验；
- 键盘导航、系统字体缩放与读屏无障碍实测。

[追踪记录 #113](https://github.com/changw98ic/n0vel/issues/113) · [集中修复记录 #116](https://github.com/changw98ic/n0vel/issues/116)
