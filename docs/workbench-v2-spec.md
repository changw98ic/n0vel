# Workbench V2 Product Specification — n0vel · Focus-first Writing Studio

- 状态：V2.1 Proposed / Ready for Review（本 Spec 为规划文档，不代表功能已实现）
- 更新日期：2026-12-02
- 关联 Issue：[#110](https://github.com/changw98ic/n0vel/issues/110)
- 配套技术设计文档：
  - Phase 1 纯净写作工作台与插件边界：[workbench-v2-phase1-tech-design.md](workbench-v2-phase1-tech-design.md)
  - 插件化体系与 AI 接入（AGY ACP / 注册登录免费额度）：[workbench-v2-connectivity-and-plugins-design.md](workbench-v2-connectivity-and-plugins-design.md)
- 上游基线与衔接：
  - 延续 [prd.md](prd.md) 的核心原则（本地优先、作者主导、结构化创作、可恢复）。
  - 在工作台默认交互形态上**替代** [execution-roadmap.md](execution-roadmap.md) 中 M1 的“默认常驻三栏工作台”方案，转向 **纯净写作核心 + 可选插件生态**。
  - 既有 [chapter-generation-recovery-spec.md](chapter-generation-recovery-spec.md)（多 Agent 场景生成闭环）与 [literary-quality-system-spec.md](literary-quality-system-spec.md)（V2 分层文学质量引擎）保持合约有效，其中多 Agent / 角色扮演 / 意图揣摩能力通过插件边界按需启用，不再默认耦合进写作主干。

---

## 1. 产品定位与核心战略决策

> **n0vel · Focus-first Writing Studio**  
> **先把纯净、顺手、高频可用的写作工作台搬出来（重中之重）**；复杂的多 Agent 角色扮演与意图推演剥离为按需启用的插件；同时通过 **注册登录免费 AI 额度 + AGY ACP 本地连接 + BYOK** 三模接入，把作者用上 AI 的门槛降到最低。
>
> **最终目标：作者只负责创作决策，n0vel 负责记忆、检查、定位、整理和执行。**

### 1.1 已确认的七项核心决策

| 编号 | 决策项 | 确认结论 |
| --- | --- | --- |
| D1 | 纯净工作台优先（重中之重） | **Phase 1 第一优先级**：默认进入沉浸式写作画布（普通沉浸 / 极致专注两档），隐藏章节树与侧栏工具；补齐中文写作刚需（查找并替换、有效中文字数、首行缩进/段间距、上章结尾与本场目标速瞥、`SceneWritingStatus`）。 |
| D2 | 复杂多 Agent 能力插件化 | **剥离默认核心**：多 Agent 编排、多角色扮演（`SceneRoleplayRuntime`）、角色认知/意图揣摩（`SceneCognitionUpdater`）、沙盒模拟监控剥离为默认关闭的内置可选插件 `multi_agent_story_studio`，避免工作台越来越臃肿。 |
| D3 | 三模 AI 接入 | **同时支持 3 种 AI 连接方式**：① **n0vel 账号注册登录后的免费 AI 请求**（托管代理 + 额度管理）；② **AGY ACP 本地连接**（通过 `agy acp --stdio` 复用用户本机 Antigravity 能力）；③ **既有 BYOK 自定义 API Key**。 |
| D4 | AI 章节评分收敛 | **AI 自动评估，收敛至现有 V2 引擎**：不要求作者手动评分，不新建第三套评分体系；合并精校与评分为「即时本地快检（0 Token）」与「深度 V2 AI 评估/精修」两档，并提供自动/手动开关与 Token 消耗可见性。 |
| D5 | 交互精简与双触发 | **2 视图 + 可叠加图层**（取消 5 个互斥模式）：保留 `writing` / `compare` 两视图，Dialogue Mode（按需开启）、Quick Mark 标注与精校高亮作为可自由叠加的装饰图层；Quick Mark 以 **`Ctrl + 左键`** 和 **右键点击展开** 为主入口。 |
| D6 | 编辑器底层路线 | **自研 `WorkbenchEditor` 抽象 + 增强 `TextEditingController`**：分层 `buildTextSpan` + `UndoHistoryController` + `RenderEditable` 命中测试 + 自定义右键/指针拦截，原生兼容中文 IME 且与 UTF-16 offset 及 CAS 哈希 1:1 对齐。 |
| D7 | 数据主键与离线边界 | 保持 `sceneScopeId = "$projectId::$sceneId"` 兼容 authoring schema V29 触发器；写作画布、版本恢复点、Quick Mark、本地快检与基础对白高亮 **100% 离线可用**，小说项目主数据始终本地优先存储。 |

### 1.2 核心系统 vs. 插件边界

```mermaid
flowchart TB
    subgraph Core["n0vel Core Studio（始终开启 · 轻量纯净）"]
        Canvas["Layer 1 · Focus-first Writing Canvas\n居中正文 · 极致专注 · 查找替换 · 版本恢复点与 Diff"]
        Assist["轻量创作工具（按需唤出）\nQuick Mark · Dialogue 图层 · 本地 0-Token 快检 · 局部行内 AI"]
        Bible["基础故事资产\n角色 · 世界观 · 场景/细纲 · 关键持有物 · 伏笔"]
        Conn["统一 AI 连接层（AppLlmClient）\n① 账号免费额度代理  ② AGY ACP 本地连接  ③ BYOK"]
    end

    subgraph Plugins["Optional Plugins（插件中心按需启用 · 默认关闭）"]
        P1["Plugin: multi_agent_story_studio\n多 Agent 导演 · 多角色扮演 · 认知与意图推演 · 沙盒监控 · 13 阶段试写"]
        P2["Plugin: deep_literary_evaluator（可选扩展）\nV2 全维文学质量自动评分与历史对比"]
    end

    Core <-->|"WorkbenchPluginHost 扩展槽\n(面板 / 命令面板 / 顶栏浮条 / 右键项)"| Plugins
```

---

## 2. 工作台三层注意力架构

放弃固定常驻的三栏布局，重构为三个注意力层级，遵守一条铁律：**Layer 2 和 Layer 3 永远不能强迫 Layer 1 让出注意力。**

```mermaid
flowchart LR
    L1["Layer 1 · Writing Canvas（常驻）\n居中正文 · 章节标题 · 可折叠上章衔接/本场目标 · 极简底栏"]
    L2["Layer 2 · Contextual Intelligence（按需轻显）\n防打扰 Hover 资料卡 · 时间点关键物品与状态 · 伏笔轻提示"]
    L3["Layer 3 · AI & Review Tools（主动唤出）\n局部行内 AI · Quick Mark · Dialogue 图层 · Diff Review · 插件面板"]

    L1 -. "静止悬停 / 快捷键" .-> L2
    L1 -. "Ctrl+左键 / 右键 / Cmd+K" .-> L3
    L2 -. "移出即收，不抢焦点" .-> L1
    L3 -. "关闭后 100% 恢复光标、选区与滚动" .-> L1
```

### 2.1 Layer 1 · Writing Canvas 细节

- **默认可见元素**：
  - 极简顶部条：章节抽屉触发器、当前章节/场景标题、写作状态标（`草稿 / 精修 / 完成`）、少量真实可用入口（撤销/重做、查找替换、恢复点、命令面板、AI 入口）。
  - 可折叠轻速览行（默认收起，单行不占高）：一键展开只读的 **「上一章结尾 300 字」**（接续语气）与 **「本场目标 / 节拍」**（读取 `SceneRecord.summary` / `StoryOutlineStore`）。
  - 居中排版的纯文本画布（可配字号、行高、最大行宽、段间距、首行缩进，适配深浅双色）。
  - 极简底部状态：有效中英文正文字数（剔除换行/空白）、保存状态、极致专注切换。
- **默认隐藏元素**：章节树、项目级导航栏、人物/世界观列表、AI 对话历史、多 Agent 模拟面板（未启用插件时不渲染任何入口）、评分面板。
- **两档专注模式**：
  1. **普通沉浸式（`FocusTier.standard`，默认）**：正文居中，保留极简顶栏与底栏。
  2. **极致专注式（`FocusTier.deep`）**：顶栏、应用壳层头栏与底栏平滑淡出；鼠标移入顶部 24px 热区或按 `Cmd/Ctrl + Shift + F` / `Esc` 临时显现或退出。
- **2 视图 + 可叠加图层**（取代 5 个互斥模式）：
  - 主视图仅分 `WorkbenchView.writing`（正文画布）与 `WorkbenchView.compare`（Diff 对比视图）。
  - `Dialogue` 对白高亮、`Quick Mark` 标注、`Finding` 精校/评分问题、`Search` 查找命中均为独立可叠加的开关图层，作者可同时开启多项并直接编辑正文。

---

## 3. 插件化体系：剥离多 Agent、角色扮演与意图推演

详细技术方案见 [workbench-v2-connectivity-and-plugins-design.md](workbench-v2-connectivity-and-plugins-design.md)。

- **为什么要剥离**：仓库现有的多 Agent 导演、角色扮演运行时（`SceneRoleplayRuntime`）、角色信念/意图推演（`SceneCognitionUpdater`）、多轮评审委员会和 `SandboxMonitorPage` 属于重度实验/高级功能，当前硬编码耦合在 [workbench_orchestrator.dart](../lib/features/workbench/domain/workbench_orchestrator.dart) 与 [workbench_shell_page.dart](../lib/features/workbench/presentation/workbench_shell_page.dart) 中，导致普通写作路径背负沉重的状态与 UI 复杂度。
- **剥离原则（解耦不删资产）**：
  - 建立轻量进程内插件机制 `N0velPlugin` + `WorkbenchPluginHost`（状态持久化在设置中）。
  - 将上述重型能力封装为内置可选插件 **`multi_agent_story_studio`（默认关闭）**。
  - **插件关闭时（默认体验）**：工作台零模拟摘要、零多 Agent 运行卡片、零沙盒噪音；AI 入口只聚焦轻量、响应快的单轮行内改写 / 扩写 / 润色 / 续写与精修。
  - **插件开启时**：在插件中心一键开启后，自动注册「多 Agent 试写」侧栏、命令面板入口、沙盒监控路由与崩溃恢复条，原有 `StoryPipeline` 全部能力与测试 100% 保持可用。

---

## 4. 三模 AI 接入体系（含 AGY ACP 与免费账号额度）

详细协议与接口设计见 [workbench-v2-connectivity-and-plugins-design.md](workbench-v2-connectivity-and-plugins-design.md)。

所有 AI 能力（局部行内改写、批量精修、V2 评分以及多 Agent 插件）统一经由 `AppLlmClient` 契约调用，作者可在「AI 连接」设置中自由切换以下三种模式：

| 连接模式 | 适用人群 | 核心机制 | 数据与隐私边界 |
| --- | --- | --- | --- |
| **1. n0vel 账号免费额度** | 新用户 / 零配置开箱即用 | 用户注册登录 n0vel 账号 → 本地加密保存 Token（复用 `SettingsJsonCipher` + `SettingsKeyManager`）→ 请求经 HTTPS 发送至 n0vel 托管 AI 网关（服务端鉴权、免费配额扣减与防刷限流） | 小说项目库始终留在本地；仅用户显式点击 AI 时发送当前请求上下文；额度耗尽后清晰提示并引导切换 AGY ACP 或 BYOK |
| **2. AGY ACP 本地连接** | 已安装/登录 Antigravity CLI (`agy`) 的桌面作者 | 启动并托管本机 `agy acp --stdio` 子进程，通过标准 ACP JSON-RPC 2.0 协议完成握手、会话与流式推理（`initialize` → `session/new` → `session/prompt` → `session/update`），支持 `session/cancel` 与退出清理 | 纯写作模式默认拒绝文件写盘与终端执行工具权限；提供本机 `agy` 检测与 `agy acp --login` 引导；仅桌面端可用 |
| **3. BYOK 自定义 API Key** | 专业/重度用户 | 完整保留仓库现有 OpenAI / DeepSeek / Kimi / 智谱 / 阿里百炼 / 火山方舟 / MiniMax / Anthropic / Ollama 与多 Profile 路由 | 本地加密保存用户 Key，直连目标端点 |

> 离线保障：未登录账号、未装 `agy` 且未配 API Key 时，工作台全部写作、版本快照、Diff、Quick Mark、本地快检和基础对白高亮均正常离线可用。

---

## 5. Contextual Intelligence（上下文智能系统，Phase 4）

将角色、世界观、关键持有物、前情与伏笔收敛为面向正文的轻量上下文查询引擎，遵守**防打扰、时间点正确、来源可溯**三原则：

- **防打扰触发门槛**：输入文字期间自动锁定静默；鼠标静止悬停 350–450ms（或启用 `Option/Alt + 悬停` 模式）才浮出小型资料卡，避免扫过主角名字时满屏弹窗。
- **收敛为 6 类核心对象**（砍掉重度 RPG 装备耐久与数值背包，保留自定义标签兼容玄幻/系统流）：

| 对象类型 | 展示内容 | 数据源 |
| --- | --- | --- |
| 人物 | 身份、性格、关系摘要、该时间点状态（身体/情绪/目标） | `workspace_characters`、`character_relations` + 时间点投影 |
| 地点 | 地理位置、环境特征、特殊规则 | `workspace_world_nodes`（location） |
| 关键持有物与状态 | 归属者、位置、状态（`held / stored / lost / destroyed`）、自定义备注/标签 | `story_generation_committed_continuity`（前缀重放） |
| 世界观设定 | 规则、代价与边界 | `workspace_world_nodes`（rule） |
| 伏笔 | 埋设章节、当前状态（未回收/已回收/疑似遗忘）、关联事件 | `StoryArcStore` / `story_generation_committed_arcs` |
| 前情提要 | 相关人物与事件的历史摘要 | `story_generation_summary_heads` + `chapter_context_bridge.dart` |

- **两条硬约束**：① **时间点投影**（回到第 5 章仅显示第 5 章时的状态与持有物，绝不用第 20 章覆盖）；② **可溯源与冲突可见**（标注来源章节、最后确认时间与冲突标记，严禁 AI 凭空编造资产）。
- **伏笔非侵入式轻提示**：检测到当前正文可能呼应历史伏笔时，仅在边缘状态区给出可忽略的轻提示，不弹模态框。

---

## 6. Dialogue Mode 与 Revision Studio（智能精修，Phase 3）

### 6.1 Dialogue Mode（按需叠加图层）
- 主动开启，默认关闭；自动识别中英文引号对白，统一淡色背景 + 当前对白聚焦高亮 + 对白序号与上下跳转；
- 提供对白索引抽屉（索引 / 说话人 / 段落）、按人物筛选、人工指定/纠正说话人（绑定 `ReviewAnchor` 持久优先于 AI 推断），以及口吻一致性与生硬对白检查。

### 6.2 Quick Mark（快速标注）与右键双区菜单
- **主触发方式**：
  1. **`Ctrl + 左键`**：选中文字时保留选区不塌陷直接弹出快速标注；未选中时通过 `RenderEditable` 命中所在句/段；
  2. **右键点击展开选择**：在标准编辑项（复制/剪切/粘贴/全选）下展开双区菜单——**「快速标注（9 类预设 + 自定义指令）」** 与 **「AI 局部处理（润色 / 扩写 / 精简 / 改对白）」**；
  3. **跨平台事件收敛**：macOS 上原生将 `Ctrl + 左键` 映射为右键，实现层统一收敛并去重防双弹窗；Windows/Linux 分别捕获 `Ctrl + PrimaryClick` 与 `SecondaryClick`；
  4. **纯键盘备用**：保留 `Cmd/Ctrl + Shift + M`（可自定义）。
- **9 类预设标注**：错别字、表达不自然、人物性格不符、对话需要修改、剧情逻辑问题、节奏问题、需要补充描写、需要删除冗余内容、自定义修改要求。

### 6.3 两档精校与统一 AI 自动章节评分
为避免“精校”与“评分”重复花钱、结论冲突，合并为两档：
1. **即时本地快检（0 Token、离线毫秒级）**：打包 `AiClicheDetector`（套话/重复词/短句堆积）+ `sceneHardGateViolations`（引号/括号闭合、截断、对白占比）+ `CanonKeeper`（硬事实冲突），所有问题生成 `ReviewAnchor` 支持一键跳转。
2. **深度 AI 评估与精修（统一收敛至现有 V2 `LayeredQualityResult`）**：
   - 使用 [literary_quality_models.dart](../lib/features/story_generation/domain/literary_quality_models.dart) 与 [scene_literary_quality_evaluator.dart](../lib/features/story_generation/data/scene_literary_quality_evaluator.dart)：7 维固定加权 `CraftScore` + 独立 `StyleFitResult` + 5 维 `ReaderEffectProbeResult` + 经 UTF-16 校验的 `QualityFinding(TextEvidenceSpan)`。
   - **自动触发与去重**：当章节 `SceneWritingStatus` 标为 `completed` 时（若开启自动评分开关）后台异步评估；内容变更旧报告标 `stale`；按 `(sceneScopeId/chapterKey, contentHash, evaluatorVersion)` 严格去重；展示当次 Token 消耗；**绝不阻断作者继续写作**；支持与上一版本评分对比。
   - **按需定向精修**：作者可选择多条 Quick Mark 或评分发现的问题发起批量修改（复用 `WorkbenchAiController.requestSelectionReviewBlocks`），AI 返回逐条独立建议块，支持全采纳/逐条采纳/改提示词重生。

### 6.4 Diff Review 与强制恢复点
- 接入并升级当前孤立的 [workbench_ai_diff_dialog.dart](../lib/features/workbench/presentation/workbench_ai_diff_dialog.dart)（`diff_match_patch`），支持原文与修改稿红删绿增对比、逐块采纳与撤销。
- 每次批量采纳或版本恢复前，系统自动创建一条 `VersionSnapshotKind.preAiBatch` / `restore` 恢复点（解除当前 5 条硬截断并保留准确时间戳）。

---

## 7. 键盘快捷键体系与命令面板

在现有 [app_shortcuts.dart](../lib/app/keyboard/app_shortcuts.dart) 基础上正式挂载到 `WorkbenchShellPage` 并解决冲突：

| 操作 | 默认快捷键（macOS / Win·Linux） | 替代键位 / 说明 | 阶段 |
| --- | --- | --- | --- |
| 打开命令面板 | `Cmd + K` / `Ctrl + K` | 快搜章节、执行全部命令与插件入口 | Phase 1 |
| 切换章节导航抽屉 | `Cmd + \` / `Ctrl + \` | 避开 macOS `Cmd+M` 最小化冲突 | Phase 1 |
| 切换极致专注模式 | `Cmd + Shift + F` / `Ctrl + Shift + F` | 自动收敛顶栏与底栏 | Phase 1 |
| 章节内查找 / 查找并替换 | `Cmd + F` / `Cmd + H`（Win: `Ctrl + F` / `Ctrl + H`） | 悬浮条不挤压正文；macOS 替换同步支持 `Cmd + Option + F` | Phase 1 |
| 手动保存版本恢复点 | `Cmd + S` / `Ctrl + S` | 生成带时间戳与 Hash 去重的恢复点 | Phase 1 |
| 打开/关闭 AI 助手 | `Cmd + Shift + A` / `Ctrl + Shift + A` | 轻量单轮 AI（插件启用时含多 Agent 页签） | Phase 1 |
| 打开/关闭资料 / 设置面板 | `Cmd + Shift + P` / `Cmd + Shift + ,` | 按需抽屉，关闭恢复焦点 | Phase 1 |
| 上一章/下一章（场景） | `Cmd + Alt + Up/Down` / `Ctrl + Alt + Up/Down` | 修正原 `Cmd/Ctrl+Shift+Up/Down` 选区冲突 | Phase 1 |
| 新建章节/场景 | `Cmd + N` / `Ctrl + N` | 复用 `CreateSceneIntent` | Phase 1 |
| 逐层关闭浮层 / 退出专注 | `Escape` | 弹窗 → 命令面板 → 查找替换 → 抽屉 → 极致专注 | Phase 1 |
| 快速标注（Quick Mark） | `Ctrl + 左键` / `右键点击展开` | 保留选区；macOS 统一去重；纯键盘备用 `Cmd/Ctrl + Shift + M` | Phase 3（Phase 1 预留挂点） |
| 开启/关闭 Dialogue 图层 | `Cmd + Shift + D` / `Ctrl + Shift + D` | 可与其他图层叠加 | Phase 3 |
| 上/下一条对白 / 问题 | `F8` / `Shift + F8`；`F6` / `Shift + F6` | 同步提供无 `Fn` 替代：`Alt + ]/[` 与 `Cmd/Ctrl + Alt + ]/[` | Phase 3 |

---

## 8. 核心数据模型与重排后的四阶段路线图

### 8.1 关键共享模型变更摘要
- `SceneWritingStatus`：`outline | drafting | revising | completed`（V30 新增至 `workspace_scenes.writing_status`）。
- `VersionEntry`：`createdAtMs`、`kind`（`manual | auto | preAiBatch | aiCommit | restore`）、`contentHash`，保留上限由 5 条提升至 50 条（V30 新增列至 `version_entries`）。
- `WorkbenchView`（`writing | compare`）+ `WorkbenchOverlayFlags`（`dialogue`, `annotations`, `findings`, `searchHits`）+ `FocusTier`（`standard | deep`）。
- `ReviewAnchor`（`sceneScopeId`, `quotedText`, `prefixContext`, `suffixContext`, `startOffset`, `endOffset`, `sourceVersionHash`, `matchState: exact | reanchored | needsRelocation`）。
- `N0velPlugin` + `WorkbenchPluginHost`（进程内插件边界，默认关闭 `multi_agent_story_studio`）。
- `AiConnectionMode`：`n0velAccountFree | agyAcp | byok`（统一接入 `AppLlmClient`）。

### 8.2 重排后的四阶段路线图（纯净工作台优先）

```mermaid
flowchart LR
    P1["Phase 1（重中之重）\n纯净写作工作台 + 多 Agent 插件化剥离\nFocus 画布 · 查找替换 · 恢复点 · ReviewAnchor"]
    P2["Phase 2（零门槛 AI）\nAGY ACP 本地连接 + 账号注册登录免费 AI\n轻量行内改写/扩写/润色"]
    P3["Phase 3（智能精修）\nQuick Mark · Dialogue 图层 · 本地快检\nAI 批量改写与 Diff · V2 自动章节评分"]
    P4["Phase 4（上下文智能）\n防打扰 Hover 资料卡 · 时间点持有物与状态\n前情提要 · 伏笔触发轻提示"]

    P1 --> P2 --> P3 --> P4
```

| 阶段 | 优先级 | 核心目标 | 阶段出口标准 |
| --- | --- | --- | --- |
| **Phase 1 · Pure Writing Studio & Plugin Boundary** | **P0（重中之重）** | 交付干净好用的纯净写作工作台（两档沉浸、章节抽屉、命令面板、查找替换、有效字数与中文排版、上章衔接/本场目标速瞥、`SceneWritingStatus`、V30 恢复点与 Diff、`WorkbenchEditor` + `ReviewAnchor`）；同时将多 Agent/角色扮演/意图推演剥离为默认关闭的 `multi_agent_story_studio` 插件 | 无任何多 Agent 噪音即可流畅日更万字；中文 IME 零异常；插件默认关、一键开且原有测试 100% 全绿 |
| **Phase 2 · Zero-Friction AI Connectivity** | **P0/P1** | 接入 **AGY ACP (`agy acp --stdio`)** 与 **n0vel 账号注册登录 + 免费 AI 代理**（保留 BYOK），并在工作台打通轻量行内 AI（右键菜单润色/扩写/精简 + AI 面板单轮续写/改写，与多 Agent 试写彻底分流） | 新用户注册登录即可用免费 AI；本机有 `agy` 的用户一键连 ACP 流式吐字；离线时零报错降级 |
| **Phase 3 · Intelligent Revision & Auto Rating** | **P1** | Quick Mark（`Ctrl+左键`/右键）、Dialogue 图层与人工说话人纠错、0-Token 本地快检、多标注 AI 批量改写 + Diff Review（改前自动 `preAiBatch` 恢复点）、V2 自动章节评分队列 + Hash 去重 + 成本统计 | 标注大改后可重定位或安全降级；每次 AI 改稿 100% 经过 Diff 与恢复点保护；相同正文零重复评分 |
| **Phase 4 · Story Context Intelligence** | **P2** | 防打扰 Hover 资料卡、时间点人物/关键持有物状态投影、前情提要与伏笔触发轻提示、人物对白口吻一致性检查 | 回到历史章节只展示该时间点状态并带来源与冲突标记；输入期零弹窗打扰 |

> 数据库与文档治理：先补齐 [schema-compatibility-matrix.json](schema-compatibility-matrix.json) 当前 V27 → V29 漂移再落地 V30；每阶段持续保持 `make docs-check`（[validate_docs_bundle.py](../scripts/validate_docs_bundle.py)）通过。
