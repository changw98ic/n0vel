# Workbench V2 · Phase 1 (Pure Writing Studio & Plugin Boundary) 技术设计与验收清单

- 状态：Phase 1 核心已落地，分支 `feat/workbench-v2-phase1` 已延伸实现本机 Agent（Pi Sidecar / ACP）、稿件导入导出、写作状态管理、文风校准与五赛道评分（持续收口中）
- 更新日期：2026-12-04
- 关联 Issue：[#110](https://github.com/changw98ic/n0vel/issues/110) · [#116](https://github.com/changw98ic/n0vel/issues/116)
- 配套文档：
  - 总规格：[workbench-v2-spec.md](workbench-v2-spec.md)
  - 插件体系与 AI 接入（AGY ACP / 注册登录免费额度）：[workbench-v2-connectivity-and-plugins-design.md](workbench-v2-connectivity-and-plugins-design.md)

---

## 1. 目标、范围与非目标

### 1.1 Phase 1 目标（重中之重：先把纯净写作工作台搬出来）
1. **纯净默认沉浸式画布**：进入工作台即见居中正文、章节标题与极简状态；默认隐藏章节树与侧栏；支持普通沉浸 / 极致专注两档，补齐中文排版（字号、行高、最大行宽、段间距、首行缩进、有效中英文正文字数）与顶部可折叠的「上章结尾 300 字 + 本场目标速瞥」。
2. **多 Agent / 角色扮演 / 意图推演插件化剥离**：建立 `N0velPlugin` + `WorkbenchPluginHost` 轻量扩展架构，将 `StoryPipeline`、角色扮演、认知/意图推演、`StoryGenerationRunStore`、`AppSimulationStore` 和 `SandboxMonitorPage` 封装为**默认关闭**的 `multi_agent_story_studio` 插件，解耦 `WorkbenchOrchestrator` / `WorkbenchShellPage` 的硬依赖，让纯净工作台彻底轻量化。
3. **零返工编辑器底层**：落地 `WorkbenchEditor` 抽象层与增强 `WorkbenchTextEditingController`（5 层可叠加 `buildTextSpan`、中文 IME `composing` 保护、`UndoHistoryController`、`RenderEditable` 坐标命中测试、自定义右键菜单与 `Ctrl + 左键` 指针挂点）。
4. **快捷键、命令面板与查找替换**：挂载生产级 `WorkbenchShortcutActions`（解决冲突），实现 `Cmd/Ctrl + K` 命令面板与 `Cmd/Ctrl + F` / `Cmd/Ctrl + H` 章节内查找并替换。
5. **可靠保存守卫、写作状态与版本恢复点**：修复 `_isEditorDirty` 缺陷；V30 迁移新增 `SceneWritingStatus` 与 `version_entries` 元数据（解除 5 条上限、保留时间戳与 `kind`/`contentHash`）；接入孤立的 `WorkbenchAiDiffDialog` 支持快照红绿 Diff 对比与安全恢复。
6. **共享锚点底座**：实现纯 Dart `ReviewAnchor` 与四级确定性重定位算法，为 Phase 2/3/4 打好底。

### 1.2 明确非目标（留待 Phase 2–4）
- Phase 1 不落地 AGY ACP 子进程客户端与 n0vel 账号注册登录 UI（归属 Phase 2，详细设计已前置沉淀在 [workbench-v2-connectivity-and-plugins-design.md](workbench-v2-connectivity-and-plugins-design.md)）。
- Phase 1 不实现 Dialogue Mode 视觉 UI、Quick Mark 9 类弹窗持久化、V2 自动章节评分队列（Phase 3）和 Hover 人物卡片（Phase 4）。
- 不删除既有 `lib/features/story_generation/` 业务代码或破坏 V29 `story_generation_*` 表与触发器（仅做插件边界封装，开启插件即完整可用）。

---

## 2. 架构与详细技术设计

### 2.1 `WorkbenchEditor` 抽象层与自研增强编辑器

#### 模块结构（新增 `lib/features/workbench/editor/`）

```text
lib/features/workbench/editor/
├── workbench_editor_models.dart      // DecorationLayer, TextDecorationSpan, EditorHoverHit, EditorTypographyConfig
├── workbench_editor_controller.dart  // WorkbenchTextEditingController (分层 buildTextSpan + IME 保护)
├── workbench_editor_hit_test.dart    // RenderEditable 坐标 <-> UTF-16 offset & TextRange 矩形查询
├── workbench_editor_port.dart        // 编辑器抽象契约，解耦上层业务与 Flutter EditableText 实现
└── workbench_editor_view.dart        // 统一编辑画布组件（居中版心 + UndoHistory + 右键/Ctrl+左键挂点）
```

#### 关键技术细节

1. **分层可叠加装饰渲染（`WorkbenchTextEditingController extends TextEditingController`）**：
   - 5 个独立装饰层按固定优先级叠加（不再依赖互斥模式）：
     1. `DecorationLayer.dialogue`（Phase 3）
     2. `DecorationLayer.annotation`（Phase 3）
     3. `DecorationLayer.finding`（Phase 3）
     4. `DecorationLayer.searchHit`（Phase 1 查找与替换高亮）
     5. `DecorationLayer.entityHover`（Phase 4）
   - **中文 IME 组合保护铁律**：当 `withComposing && value.composing.isValid && !value.composing.isCollapsed` 时，对 `value.composing` 区间强制保留系统下划线，且绝不在输入回调中同步回写 `controller.value`，保障 macOS/Windows 拼音输入法候选框零闪烁、零吞字。
   - **长章性能快路径**：无装饰且无 composing 时退化为单个 `TextSpan`（零分段开销）；有装饰时按 `(textRevision, decorationRevision)` 缓存分段结果。
2. **原生撤销/重做（`UndoHistoryController`）**：
   - 为每个活跃场景绑定独立 `UndoHistoryController`（切换场景时重置），接通顶栏真实可用的撤销/重做按钮；仅在切章、AI 采纳或快照恢复等显式外部写入时更新 `controller.value`，不破坏平台撤销栈。
3. **坐标命中测试、右键菜单与 `Ctrl + 左键` 挂点**：
   - `workbench_editor_hit_test.dart` 封装 `offsetAtGlobalPosition(Offset)`、`boundingBoxForRange(TextRange)`、`scrollToOffset(int)`。
   - 预留自定义 `contextMenuBuilder` 扩展点（保留复制/剪切/粘贴/全选，并允许上层注入 Quick Mark 与局部 AI 菜单项，且保持既有 `TextSelection` 不塌陷）。
   - 预留 `Ctrl + 左键` 指针拦截钩子 `onQuickMarkTrigger(TextSelection, Offset, int? hitOffset)`：Win/Linux 拦截 `Ctrl + kPrimaryButton` 不丢选区；macOS 与原生 `Ctrl + Click -> secondary click` 统一收敛去重，绝不双弹窗。
   - 内置 `MouseRegion.onHover` 节流钩子（输入期间自动静音，静止 350–450ms 后才触发回调，防止 Phase 4 Hover 骚扰）。
4. **中文排版与有效字数统计**：
   - 居中版心（默认最大宽 `740px`），取消 [workbench_editor_pane.dart:113-118](../lib/features/workbench/presentation/workbench_editor_pane.dart#L113-L118) 硬编码 90px 死边距。
   - 支持可配项：字号（18）、行高（1.75）、最大行宽（740）、视觉段间距、可选首行缩进指示（不往纯文本强行插入多余空格/空行）。
   - 替换 `draftText.length` 为 `countEffectiveManuscriptWords(text)`：统计不含空白/换行符的有效中文汉字 + 英文单词/数字（Hover 或点击底栏字数可查看含标点总字符数）。
   - 消除 `_EditorToolbar` 硬编码浅色（`Color(0xFFFBFAF6)` 等），全量接入 `desktopPalette(context)` 深浅双色，清理 4 个假占位图标。

---

### 2.2 纯净工作台壳层与多 Agent 插件化剥离

#### 1. 轻量插件边界（详细架构见 [workbench-v2-connectivity-and-plugins-design.md](workbench-v2-connectivity-and-plugins-design.md)）
- 新增 `lib/app/plugins/n0vel_plugin.dart` 与 `lib/app/plugins/workbench_plugin_host.dart`：
  - `N0velPlugin` 定义：`id`、`displayName`、`description`、`defaultEnabled`、`registerServices`、`registerRoutes`、`buildWorkbenchToolPanel`、`buildWorkbenchTopBanner`、`commandPaletteEntries`。
  - 在 `AppSettingsSnapshot` 中持久化 `enabledPluginIds`（`Set<String>`，**默认空集合**，即重型插件默认关闭）。
- 新增 `lib/features/story_generation/plugin/multi_agent_story_studio_plugin.dart`：
  - 将 `StoryGenerationRunStore`、`AppSimulationStore`、`WorkbenchCandidatePanel`、`_RunRecoveryPrompt` 和 `SandboxMonitorPage` 入口收口到该插件下。
  - **解耦改造**：[workbench_orchestrator.dart](../lib/features/workbench/domain/workbench_orchestrator.dart) 与 [workbench_shell_page.dart](../lib/features/workbench/presentation/workbench_shell_page.dart) 不再硬持有 `StoryGenerationRunStore` / `AppSimulationStore`；改为接收可选的 `WorkbenchPluginHost`。
  - **插件关闭时（默认纯净态）**：工作台无任何“模拟摘要”、无多 Agent 运行卡片、无重型 13 阶段试写误触发；
  - **插件开启时**：在设置页「插件管理」开关开启后，原有「多 Agent 试写」「候选采纳」「崩溃恢复提示」「沙盒监控」全部无损呈现，且现有 `workbench_shell_test.dart` 中的恢复提示用例通过显式启用插件即可 100% 保留验证。

#### 2. Focus-first 视图模型与两档专注
- [workbench_types.dart](../lib/features/workbench/presentation/workbench_types.dart) 收敛为：
  - `enum WorkbenchView { writing, compare }`
  - `enum FocusTier { standard, deep }`
  - `class WorkbenchOverlayFlags { bool dialogue; bool annotations; bool findings; bool searchHits; }`（可任意组合叠加）
- 章节导航抽屉默认关闭（`_isChapterDrawerOpen = false`），顶栏提供 `WorkbenchShellPage.chapterListToggleKey` 按钮彻底解决“折叠后无法重新打开”缺陷；打开后以左侧叠加抽屉展示按 `SceneLocationParts.chapterOnlyLabel` 分组的章节树，显示每场 `SceneWritingStatus` 状态色点与字数，并补齐「新建章节/场景」按钮。
- **顶部可折叠速览行（默认收起）**：画布正文上方保留极细单行轻入口，支持点击展开只读的：
  1. **「接续上文」**：显示同一项目上一场景的结尾约 300 字（帮助作者接住情绪与节奏）；
  2. **「本场目标」**：显示当前场景 `SceneRecord.summary` 及（如有）`StoryOutlineStore` 对应节拍要点。
- 极致专注模式（`FocusTier.deep`）：平滑收敛顶栏、壳层头栏与底栏；鼠标移入顶部 24px 热区临时显现退出条；`Esc` 按固定层级逐层关闭并把焦点 100% 还给正文编辑器。

---

### 2.3 快捷键挂载、命令面板与查找替换

1. **生产挂载与冲突修复（[app_shortcuts.dart](../lib/app/keyboard/app_shortcuts.dart)）**：
   - 在 `WorkbenchShellPage` 正式挂载 `WorkbenchShortcutActions`。
   - 修复冲突：`SelectPreviousSceneIntent` / `SelectNextSceneIntent` 改为 `Cmd/Ctrl + Alt + Up/Down`；章节抽屉切换改为 `Cmd/Ctrl + \`。
   - 新增 Intent：`OpenCommandPaletteIntent`（`Cmd/Ctrl + K`）、`ToggleDeepFocusIntent`（`Cmd/Ctrl + Shift + F`）、`FindInChapterIntent`（`Cmd/Ctrl + F`）、`ReplaceInChapterIntent`（`Cmd/Ctrl + H` / macOS 同步支持 `Cmd + Option + F`）、`OpenVersionHistoryIntent`（`Cmd/Ctrl + Shift + H`）。
2. **命令面板（`workbench_command_palette.dart`）**：
   - `Cmd/Ctrl + K` 唤出居中搜索框，支持模糊跳转全部章节/场景、切换专注模式/抽屉/阅读模式、保存恢复点、打开查找替换、复制纯文本章节、打开设置/插件管理/全文检索/书架，以及动态展示已启用插件贡献的命令。
3. **章节内查找并替换浮条（`workbench_find_replace_bar.dart`）**：
   - 悬浮于画布右上角不挤压正文；所有命中写入 `DecorationLayer.searchHit` 并区分当前高亮项；
   - 支持大小写开关、`Enter` / `Shift+Enter` 上下跳转平滑滚动、**单个替换**与**全部替换**（替换进入原生撤销栈，全部替换前自动记录保护快照）。

---

### 2.4 自动保存守卫、`SceneWritingStatus` 与 V30 版本恢复点

1. **修复 `_isEditorDirty`（[workbench_shell_page.dart:193-198](../lib/features/workbench/presentation/workbench_shell_page.dart#L193-L198)）**：
   - 综合判断 `draftStore.persistenceStatus != DraftPersistenceStatus.saved || controller.text != store.snapshot.text`；
   - 切章或离页前，若正在 `saving` 则先 `await draftStore.flush()`；若 `failed` 则弹窗提供“重试保存 / 复制正文 / 放弃离开”，绝不静默丢稿。
2. **Schema 基线补齐 + V30 前向迁移**：
   - 先补齐 [schema-compatibility-matrix.json](schema-compatibility-matrix.json) 当前 V27 → V29 基线漂移；
   - 新增 `_migrateAuthoringV30`（全部使用幂等 `_addColumnIfMissing`）：
     - `workspace_scenes` 新增 `writing_status TEXT NOT NULL DEFAULT 'drafting'`（对应 `SceneWritingStatus`：`outline | drafting | revising | completed`）；
     - `version_entries` 新增 `kind TEXT NOT NULL DEFAULT 'auto'` 与 `content_hash TEXT NOT NULL DEFAULT ''`；
     - 登记 `schema_compatibility_contracts` V30 与矩阵条目。
3. **`AppVersionStore` 升级与 Diff 恢复闭环**：
   - 修复 [app_version_storage_io.dart](../lib/app/state/app_version_storage_io.dart) 读取丢弃 `updated_at_ms` 以及全量覆盖时间戳的缺陷；
   - 解除 5 条硬截断，单场景上限升至 **50 条**（优先保留 `manual / preAiBatch / aiCommit / restore`），同步对齐 `GenerationCommitCoordinator._insertNewestVersion`；连续相同 `contentHash` 自动去重；
   - 接通当前孤立的 [workbench_ai_diff_dialog.dart](../lib/features/workbench/presentation/workbench_ai_diff_dialog.dart) 到 `workbench_snapshot_drawer.dart` 与 `VersionHistoryPage`；恢复任意版本前自动为当前正文创建 `restore` 保护快照。

---

### 2.5 `ReviewAnchor` 领域模型与四级重定位算法

新增 `lib/features/workbench/domain/review_anchor.dart` 与 `review_anchor_relocator.dart`（纯 Dart，零 UI 依赖）：
1. **Exact Hash Fast-Path**：`currentHash == sourceVersionHash` 且 `substring(start, end) == quotedText` → `exact`；
2. **Unique Context Match**：唯一匹配 `prefixContext + quotedText + suffixContext` → 更新偏移返回 `reanchored`；
3. **Windowed Fuzzy Match**：复用 `diff_match_patch` 在原偏移 ±2000 字符窗口匹配并校验前后文相似度与次优间隔（防重复台词误挂）→ `reanchored`；
4. **Fail-Safe**：无法唯一可靠定位时返回 `needsRelocation` 并清空偏移，绝不静默错位。
- 提供与 V2 `TextEvidenceSpan` 的无损双向转换器。

---

## 3. 文件变更矩阵（计划）

### 3.1 新增文件

| 文件路径 | 职责 |
| --- | --- |
| `lib/app/plugins/n0vel_plugin.dart` | 插件抽象接口与贡献点定义 |
| `lib/app/plugins/workbench_plugin_host.dart` | 插件注册、启停状态查询与工作台扩展槽聚合 |
| `lib/features/story_generation/plugin/multi_agent_story_studio_plugin.dart` | 将多 Agent 试写、角色扮演、意图推演与沙盒监控封装为默认关闭的可选插件 |
| `lib/features/workbench/domain/review_anchor.dart` | `ReviewAnchor`、`AnchorMatchState` 与 `TextEvidenceSpan` 适配 |
| `lib/features/workbench/domain/review_anchor_relocator.dart` | 四级确定性锚点重定位算法 |
| `lib/features/workbench/editor/workbench_editor_models.dart` | 装饰层、悬停命中与中文排版配置模型 |
| `lib/features/workbench/editor/workbench_editor_port.dart` | 编辑器抽象接口 |
| `lib/features/workbench/editor/workbench_editor_controller.dart` | 5 层 `buildTextSpan` 控制器 + IME 保护 + 缓存 |
| `lib/features/workbench/editor/workbench_editor_hit_test.dart` | `RenderEditable` 坐标命中测试与矩形查询 |
| `lib/features/workbench/editor/workbench_editor_view.dart` | 统一编辑器组件（`UndoHistoryController`、右键/Ctrl+左键挂点、防打扰悬停） |
| `lib/features/workbench/presentation/workbench_command_palette.dart` | `Cmd/Ctrl + K` 命令面板与章节快搜 |
| `lib/features/workbench/presentation/workbench_find_replace_bar.dart` | `Cmd/Ctrl + F` / `Cmd/Ctrl + H` 章节内查找与替换浮条 |
| `lib/features/workbench/presentation/workbench_snapshot_drawer.dart` | 工作台版本快照列表、Diff 预览与安全恢复 |
| `lib/features/workbench/presentation/workbench_context_peek_bar.dart` | 顶部可折叠「上章结尾 300 字 + 本场目标」轻速览条 |
| `test/review_anchor_relocator_test.dart`、`test/workbench_editor_controller_test.dart`、`test/workbench_command_palette_test.dart`、`test/workbench_plugin_host_test.dart` | Phase 1 核心单测套件 |

### 3.2 修改文件

| 文件路径 | 变更内容 |
| --- | --- |
| `docs/schema-compatibility-matrix.json`、`lib/app/state/authoring_db_schema.dart` | 补齐 V28/V29 基线 + V30 迁移（`workspace_scenes.writing_status`、`version_entries.kind/content_hash`） |
| `lib/domain/workspace_models.dart`、`lib/app/state/app_workspace_storage_io.dart`、`lib/app/state/app_workspace_store.dart` | 为 `SceneRecord` 增加 `SceneWritingStatus` 读写与状态流转方法 |
| `lib/app/state/app_version_store.dart`、`lib/app/state/app_version_storage_io.dart`、`lib/features/story_generation/data/generation_commit_coordinator.dart` | 升级 `VersionEntry`、修复时间戳、50 条保留策略与 Hash 去重 |
| `lib/app/state/settings/settings_models.dart`（及 settings 读写） | 新增编辑器排版偏好、默认专注档位与 `enabledPluginIds`（默认空） |
| `lib/app/keyboard/app_shortcuts.dart` | 冲突修正 + 命令面板/专注/查找/替换/抽屉 Intent |
| `lib/features/workbench/presentation/workbench_types.dart`、`lib/features/workbench/domain/workbench_orchestrator.dart` | 2 视图 + 叠加图层、默认关闭章节抽屉、解除对 `StoryGenerationRunStore`/`AppSimulationStore` 的硬依赖 |
| `lib/features/workbench/presentation/workbench_editor_pane.dart`、`workbench_shell_page.dart`、`workbench_shell_builders.dart`、`workbench_shell_components.dart`、`workbench_tool_window_panel.dart` | 接入 `WorkbenchEditor`、纯净两档专注壳层、分组章节抽屉、快捷键挂载、`_isEditorDirty` 修复、顶部速览条、插件扩展槽与设置页插件开关 |
| `lib/features/workbench/presentation/workbench_ai_diff_dialog.dart`、`lib/features/versions/presentation/version_history_page.dart` | 深浅双色适配并接入快照对比恢复 |
| 既有测试文件（`workbench_shell_test.dart`、`app_shortcuts_test.dart`、`version_store_unit_test.dart`、`app_version_storage_io_test.dart`、`db_integrity_test.dart`） | 对齐纯净默认态与插件启停回归覆盖 |

---

## 4. 任务拆解与并行顺序（W2-P1-01 至 W2-P1-08）

```mermaid
flowchart LR
    T1["W2-P1-01\nSchema V30 · SceneWritingStatus · 版本恢复点"]
    T2["W2-P1-02\nReviewAnchor 与重定位算法"]
    T3["W2-P1-03\nWorkbenchEditor 底层与中文排版"]
    T4["W2-P1-04\nN0velPlugin 架构与多 Agent 插件剥离"]
    T5["W2-P1-05\n纯净 Focus 壳层、章节抽屉与上章/目标速览"]
    T6["W2-P1-06\n快捷键挂载、命令面板与查找替换"]
    T7["W2-P1-07\n保存守卫修复与快照 Diff 恢复闭环"]
    T8["W2-P1-08\n全量回归、macOS IME 实测与验收"]

    T1 --> T5
    T1 --> T7
    T3 --> T5
    T4 --> T5
    T5 --> T6
    T5 --> T7
    T2 --> T8
    T6 --> T8
    T7 --> T8
```

> 启动并行度：`W2-P1-01`、`W2-P1-02`、`W2-P1-03`、`W2-P1-04` 四条任务文件边界完全隔离，可由子代理同时并行推进。

- **`W2-P1-01`**：补齐矩阵 V27→V29 + V30 迁移（`writing_status` + `version_entries` 元数据）+ 50 条恢复点与 Hash 去重。验证：`flutter test test/db_integrity_test.dart test/app_version_storage_io_test.dart test/version_store_unit_test.dart`
- **`W2-P1-02`**：`ReviewAnchor` 模型与 `ReviewAnchorRelocator` 纯算法 + `TextEvidenceSpan` 适配。验证：`flutter test test/review_anchor_relocator_test.dart`
- **`W2-P1-03`**：`WorkbenchEditor` 抽象、5 层 `WorkbenchTextEditingController`（IME 保护）、`UndoHistoryController`、命中测试、右键/`Ctrl+左键` 挂点、有效字数与排版偏好。验证：`flutter test test/workbench_editor_controller_test.dart`
- **`W2-P1-04`**：`N0velPlugin` + `WorkbenchPluginHost` + `MultiAgentStoryStudioPlugin` 封装 + 设置页插件开关（默认关闭），解除工作台核心对 `StoryGenerationRunStore`/`AppSimulationStore` 的硬依赖。验证：`flutter test test/workbench_plugin_host_test.dart test/workbench_story_pipeline_entry_test.dart`
- **`W2-P1-05`**：纯净两档沉浸壳层、分组章节抽屉（含状态标与新建按钮、消除折叠死锁）、顶部可折叠「上章结尾 + 本场目标」速览、深浅色适配。验证：`flutter test test/workbench_shell_test.dart`
- **`W2-P1-06`**：挂载 `WorkbenchShortcutActions`、冲突修正、`Cmd/Ctrl+K` 命令面板、`Cmd/Ctrl+F` & `Cmd/Ctrl+H` 查找替换浮条与 `Esc` 焦点恢复。验证：`flutter test test/app_shortcuts_test.dart test/workbench_command_palette_test.dart test/workbench_shell_test.dart`
- **`W2-P1-07`**：修复 `_isEditorDirty` 与切章刷盘守卫、快照抽屉与 `VersionHistoryPage` 接入红绿 Diff 恢复（恢复前自动留保护快照）。验证：`flutter test test/workbench_shell_test.dart test/version_store_unit_test.dart`
- **`W2-P1-08`**：全量 `flutter analyze && make ci-smoke && make docs-check && flutter test`、macOS 中文 IME 真机实测与 Issue `#110` 验收回写。

---

## 5. 验收标准与当前状态（Definition of Done）

### 5.1 机械验收（自动化覆盖）
- [x] `flutter analyze` 零新增 warning/error
- [x] `make ci-smoke`（含作者全流程、评分引擎、Pi Sidecar、ACP 客户端）与 `make docs-check` 均通过
- [x] `docs/schema-compatibility-matrix.json` 与 `authoring_db_schema.dart` 均已演进并经 `db_integrity_test.dart` 校验
- [x] 默认配置启动工作台（`enabledPluginIds` 为空）不渲染多 Agent 模拟摘要/沙盒控件；开启 `multi_agent_story_studio` 插件后原有试写与崩溃恢复用例全绿
- [x] 保存恢复点与「已精校定稿」状态解耦，编辑已完成稿回退为 `revising`；评分面板明确场景范围、按同口径计算历史差值，并在重启时自动恢复中断的 `queued`/`running` 报告（[#116](https://github.com/changw98ic/n0vel/issues/116)）

### 5.2 作者体验与后续阶段待实测项
- [x] 打开工作台首屏即为纯净居中正文，无章节树、无多 Agent 噪音、无失效占位图标（自动化组件测试已验证）
- [x] `Cmd/Ctrl + F` / `Cmd/Ctrl + H` 查找与批量替换准确高亮、支持撤回与恢复点回滚（自动化测试已验证）
- [x] 顶部可一键展开/收起「上章结尾 300 字」与「本场目标」，无需切离画布
- [x] 任意浮层关闭后正文光标、选区与滚动位置还原；离线无 API Key/未登录/未装 ACP 时纯净写作与快照恢复零报错可用
- [ ] macOS 原生中文拼音输入法连续打字、选词、撤回零闪烁/零吞字与万字单章真机流畅度复核
- [ ] 真实桌面包文件选择器、导入导出文件内容与跨平台读屏/无障碍实测
- [ ] 五套网文平台赛道评分（当前作为改稿参考）的同稿盲评与作者反馈校准

---

## 6. 风险与回滚

| 风险 | 缓解措施 | 回滚策略 |
| --- | --- | --- |
| 中文 IME 组合期异常 | 严禁按键回调回写 `controller.value`，强制保护 `composing` 区间 + macOS 实测 | 控制器开关降级至单 `TextSpan` 渲染 |
| 剥离多 Agent 插件误伤既有生成链路 | 零删减 `story_generation` 核心代码，仅经 `WorkbenchPluginHost` 注入；保留恢复提示与管道测试 | 插件注册默认开关改回 `true` 即可瞬时恢复旧入口 |
| SQLite V30 迁移异常 | 全用幂等 `_addColumnIfMissing` + 既有 `FileAutoBackupService` 备份 | 按 V30 契约走 `restore-v29-backup` |
| 查找全部替换误改正文 | 全部替换前自动落 `auto/restore` 保护快照且进入 `UndoHistoryController` | 一键 `Cmd/Ctrl + Z` 或从快照 Diff 回滚 |
