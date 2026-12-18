# 最新架构图

更新日期：2026-12-18

## 1. 总览

```mermaid
flowchart LR
    subgraph Routes["UI Routes / Pages"]
        Shelf["shelf\nProjectListPage"]
        Workbench["workbench\nWorkbenchShellPage"]
        Characters["characters\nCharacterLibraryPage"]
        World["worldbuilding\nWorldbuildingPage"]
        Scenes["scenes\nSceneManagementPage"]
        Style["style\nReferenceMaterialsPage"]
        ImportExport["import_export\nProjectImportExportPage"]
        Settings["settings\nSettingsShellPage"]
        WorkSettings["work_settings_hub\nWorkSettingsHubPage"]
        Reading["reading\nReadingModePage"]
        FulltextSearch["fulltext_search\nFulltextSearchPage"]
    end

    subgraph State["App State / Stores"]
        Workspace["AppWorkspaceStore"]
        Draft["AppDraftStore"]
        VersionsStore["AppVersionStore"]
        Context["AppSceneContextStore"]
        Outline["StoryOutlineStore"]
        Generation["StoryGenerationStore"]
        RunStore["StoryGenerationRunStore"]
        SettingsStore["AppSettingsStore"]
        Simulation["AppSimulationStore"]
        EventLog["AppEventLog"]
    end

    subgraph Providers["Riverpod Provider Surface"]
        ProviderScope["ProviderScope override"]
        RegistryProvider["serviceRegistryProvider"]
        StoreProviders["NotifierProvider store adapters"]
        InfraProviders["AppEventBus/AppEventLog/LLM providers"]
    end

    subgraph Runtime["Runtime / Services"]
        Registry["ServiceRegistry bridge"]
        Orchestrator["PipelineStageRunnerImpl"]
        Roleplay["SceneRoleplayRuntime"]
        Resolver["SceneStateResolver"]
        Review["SceneReviewCoordinator"]
        Transfer["ProjectTransferService"]
        Llm["AppLlmClient + provider adapters"]
        Memory["Story / Character / Roleplay memory stores"]
    end

    subgraph Storage["Local Persistence"]
        Authoring["authoring.db / project stores"]
        SettingsFile["settings.json + key material"]
        Telemetry["telemetry.db + JSONL"]
        Files["export package / local files"]
    end

    External["External model endpoints"]

    Routes --> State
    Routes --> Providers
    ProviderScope --> RegistryProvider
    RegistryProvider --> Registry
    StoreProviders --> RegistryProvider
    InfraProviders --> RegistryProvider
    StoreProviders --> State
    InfraProviders --> Runtime
    State --> Storage
    Draft --> Orchestrator
    Context --> Orchestrator
    Generation --> Orchestrator
    RunStore --> Orchestrator
    Orchestrator --> Roleplay
    Orchestrator --> Resolver
    Orchestrator --> Review
    Orchestrator --> Memory
    Orchestrator --> Llm
    Llm --> External
    Transfer --> Files
    Transfer --> Authoring
    EventLog --> Telemetry
    SettingsStore --> SettingsFile
```

## 2. Route Surface Catalog

### 2.1 Core Writing Flow

| Route | Page Class | 用途 |
| --- | --- | --- |
| `shelf` | `ProjectListPage` | 项目入口、项目切换、新建项目 |
| `workbench` | `WorkbenchShellPage` | 正文编辑、AI 写作、主工作入口 |
| `scenes` | `SceneManagementPage` | 场景维护与切换 |
| `characters` | `CharacterLibraryPage` | 角色资料维护 |
| `worldbuilding` | `WorldbuildingPage` | 世界与规则维护 |
| `style` | `ReferenceMaterialsPage` | 参考资料与风格资料入口 |

### 2.2 Supporting / Utility Flow

| Route | Page Class | 用途 |
| --- | --- | --- |
| `import_export` | `ProjectImportExportPage` | 工程迁移与导出 |
| `settings` | `SettingsShellPage` | Provider、密钥与全局设置 |
| `work_settings_hub` | `WorkSettingsHubPage` | 工作流相关设置中心 |
| `reading` | `ReadingModePage` | 低干扰通读 |
| `fulltext_search` | `FulltextSearchPage` | 项目正文全文检索 |

以上 11 条路由已经注册到应用路由表。默认项目导航只列出书架、作品资料、设定和编辑入口；其余路由通过项目、设定或写作台入口进入，不代表默认一级导航。

### 2.3 Retired Standalone Pages and Retained Data

第一轮页面收敛移除了 8 个独立展示页面及其路由：问题检查中心、修订中心、审阅任务队列、生产看板、版本历史、沙盒监控、故事弧线时间线和写作统计。第二轮清理移除了不再被生产代码引用的旧展示层和写作统计实现：旧版风格面板及其组件与状态、审阅任务面板、生产看板模型、写作统计的 store/service/storage/domain 及启动注册。

- 版本恢复点与“恢复前保护”快照由 `workbench` 侧栏和 `AppVersionStore` 承担。
- `StoryArcStore`、`ReviewTaskStore`、`AppSimulationStore` 以及审计问题数据继续保留，供已有项目导入导出和后续页面整合使用。
- 写作统计的导入批量事件、统计存储和后台采集已移除；草稿更新事件保留给工作台下游审阅和写作质量更新使用。authoring schema V6 保留版本号作为历史迁移占位，新建数据库不再创建统计表。
- 多 Agent 试写面板保留，写作台命令面板只提供面板开关；沙盒监控入口已移除。
- `review_task_panel.dart`、生产看板数据模型、旧版 `StylePanelPage` 及其组件和状态均已删除；`style` 路由由 `ReferenceMaterialsPage` 承担参考资料与风格资料入口。

## 3. 主数据流

### 3.1 项目数据流

1. UI 页面通过 Riverpod provider 读取当前项目上下文：`appWorkspaceStoreProvider`、`appDraftStoreProvider`、`appVersionStoreProvider`、`appSceneContextStoreProvider`、`appSettingsStoreProvider`、`appSimulationStoreProvider`、`storyGenerationRunStoreProvider` 等是当前公开入口。
2. 这些 store 把项目、场景、角色、世界观、草稿和版本写入本地持久化。
3. 项目切换后，project-scoped store 恢复到对应项目快照。

### 3.2 Riverpod 与服务桥接

1. 根 `ProviderScope` 在应用启动时覆盖 `serviceRegistryProvider`，把现有 `ServiceRegistry` 暴露给 Riverpod。
2. `appEventBusProvider`、`appEventLogProvider`、`appLlmClientProvider`、`appLlmRequestPoolProvider`、`roleplaySessionStoreProvider`、`characterMemoryStoreProvider` 等基础 provider 仍从 `ServiceRegistry` 解析实例。
3. 核心 store 通过 `NotifierProvider` 适配现有 `Listenable` store；`RegistryStoreNotifier` 监听 store 变更并驱动 Consumer UI 重建。
4. 已迁移到 Riverpod 的服务注册、事件总线和模拟 store 不再保留旧 Scope 入口；迁移期间仍存在的其他 `InheritedWidget` store scope 只代表尚未完成的局部兼容层。

### 3.3 AI 生成数据流

1. 普通续写/改写由工作台经 `WorkbenchAiController` 发起单次模型请求，结果先进入作者审阅，不直接写正文。
2. 完整场景生成由 `StoryGenerationRunStore` 构建不可变 `ProjectMaterialSnapshot`，再通过 `StoryPipelineFactory` 为本次运行创建新的 `PipelineStageRunnerImpl`。
3. 编排器调用 `SceneRoleplayRuntime`、`SceneStateResolver`、`SceneReviewCoordinator` 和记忆/RAG 层。
4. 外部模型通信统一经 `AppLlmClient + provider adapters` 发出。
5. 运行状态、阶段消息、失败摘要和完成快照通过 `StoryGenerationRunStore` 与事件日志回流到 UI。

### 3.4 本地 Hybrid RAG

1. `StoryMemoryStorageIO` 与 `HybridRetriever` 共用 `authoring.db`；完整场景生成的上下文增强阶段会持久化材料分块并执行检索。
2. 关键词召回使用 FTS5。中文文本按单篇文档完整写入稳定的 unigram/bigram FTS5 side index（查询 token 数仍有界），避免长章节尾部漏召回，也避免以 `%LIKE%` 扫描正文表。
3. 向量以 little-endian Float32 BLOB 保存；`project_id`、`tier`、`dimension` 是可索引列，不再藏在 metadata JSON 中。
4. 语义候选由 16 组 14-bit 随机超平面 LSH 签名生成，SQLite B-tree 桶索引负责候选召回。查询先使用 Hamming radius 1，候选不足时扩展到 radius 2；碰撞聚合、确定性排序和候选上限在 SQLite 内完成，Dart 只物化有界候选，再做精确 cosine top-k 重排。
5. 单一过滤作用域不超过 2048 条时保留精确检索；大作用域禁止全表向量解码。项目替换同步在同一 SQLite 数据库中原子更新 FTS、向量主表和 LSH 桶，embedding 以每批 128 条生成并写入，不再把整个项目的向量副本同时留在 Dart 内存中。
6. 旧 JSON embedding 由 authoring schema migration 转换为 Float32 BLOB 并重建 LSH；admission/tag、FTS 与 CJK side index 也使用持久化 migration marker，只在版本变化时回填，Dart 侧回填按 rowid 每批 256 条读取。已填充数据库的正常重开不得重写 document/vector/tag/FTS/LSH 行；旧版本、丢失或显式失效的 side index，以及部分缺失/旧版本的 LSH 桶仍会触发自修复。`make rag-vector-eval` 使用 10 万条确定性语料验证召回率、候选边界、p95、重开耗时、零写入 churn 和行数守恒；2026-07-14 的独占 100k×64 归档为 1,600,000 条 LSH 行、177,926,144 bytes、首次构建 40.418 秒、正常重开 135.329 ms 且 0 次 SQLite 写入、recall@10=1.0、查询 p95=171.481 ms，单次最多物化 4,149 个候选。10 万条规模先受首次构建、全项目重新 embedding 和约 1.6M 桶行磁盘写入影响；百万级以上还应转向专用 ANN、分片或离线增量索引。

### 3.5 配置与导出数据流

1. `AppSettingsStore` 管理 provider、模型、密钥、主题和超时。
2. 设置数据写入本地设置文件，不混入项目正文数据。
3. `ProjectTransferService` 负责导入导出，把项目数据组织为导出包。

## 4. 边界规则

- Local-first：项目主数据、运行快照和配置均可在本地恢复。
- Author-in-the-loop：任何会改动正文的 AI 结果都必须先回到作者确认。
- Feedback-driven closure：工作流结束后优先由用户反馈或用户主动发起的规则检查来决定下一步，只有少数复杂问题才进入后续跟踪。
- Snapshot is adjacent：版本恢复点抽屉是工作台内的视图，正文真源仍由 `workbench` 与 `AppDraftStore` 承担；恢复前必须先生成保护快照。
- Story arc data is retained：`StoryArcStore` 的数据继续由工作台故事上下文和数据层使用，独立时间线页面已下线。
- Reading is adjacent：`reading` 是低干扰消费视图，不承担编辑真源职责。
- External AI only：外部端点负责推理与生成，不负责持久化项目主状态。

## 5. 工作流运行合约

### 5.1 运行生命周期

```mermaid
stateDiagram-v2
    [*] --> draft : 作者启动
    draft --> candidate : 编排器生成候选
    candidate --> feedback : 展示给作者
    feedback --> check : 作者主动发起规则检查
    feedback --> commit : 作者采纳写入
    feedback --> candidate : 作者反馈后重跑
    check --> feedback : 检查结果回到作者
    check --> commit : 作者确认写入
    commit --> [*] : 写入完成 + 自动快照
    draft --> fail : 编排器失败
    candidate --> fail : 生成失败
    feedback --> cancel : 作者取消
    fail --> resume : 作者选择恢复
    cancel --> [*] : 运行丢弃
    resume --> candidate : 继续运行
```

阶段定义：

| 阶段 | 含义 | 正文状态 |
| --- | --- | --- |
| `draft` | 工作流已启动，编排器准备中 | 不变 |
| `candidate` | 编排器产出候选正文 | 不变，候选独立保存 |
| `feedback` | 候选已展示，等待作者决策 | 不变 |
| `check` | 作者发起规则检查，检查结果保留在运行内 | 不变 |
| `commit` | 作者采纳候选，写入正文并自动快照 | 更新为采纳内容 |
| `fail` | 运行中途失败，保存已完成的中间状态 | 不变 |
| `cancel` | 作者主动取消，运行临时数据可丢弃 | 不变 |
| `resume` | 作者选择从 `fail` 恢复，继续未完成的运行 | 不变 |

### 5.2 持久化模型

| 数据类别 | 持久化时机 | 可恢复性 | 说明 |
| --- | --- | --- | --- |
| 项目主数据（角色/世界观/场景/参考资料） | 立即 | 永久 | `authoring.db` |
| 正式草稿 | 立即 | 永久，带版本 | `authoring.db` |
| 自动快照 | 写入后立即 | 永久 | `authoring.db` |
| 配置（provider/密钥/主题/超时） | 立即 | 永久 | `settings.json` |
| 运行快照（run metadata + phase + candidate ref） | 阶段转换时立即 | 可恢复至最近阶段 | `authoring.db` |
| 候选正文 | 生成后立即 | 运行生命周期内可恢复 | `authoring.db`（run-scoped） |
| 规则检查结果 | 检查完成后立即 | 运行生命周期内可恢复 | `authoring.db`（run-scoped） |
| 运行日志/事件 | 实时追加 | 可追溯 | `telemetry.db + JSONL` |
| 设置/资料快照（运行启动时读入） | 不持久化 | 一次性 | 运行内存态，运行结束后释放 |

### 5.3 数据隔离模型

```
项目主数据 ──────────────────────────────────────
│  角色 / 世界观 / 场景 / 参考资料 / 正式草稿
│  ← 写入唯一路径：作者采纳(candidate) → commit
│  ← 读取路径：运行启动时快照读入
└──────────────────────────────────────────────────

运行 A（章节 3）         运行 B（章节 5）
├─ candidate_A           ├─ candidate_B
├─ check_result_A        ├─ check_result_B
├─ log_A                 ├─ log_B
└─ snapshot_A（阶段状态） └─ snapshot_B（阶段状态）
     ↑                        ↑
     范围：run A + 章节 3      范围：run B + 章节 5
```

隔离规则：

1. 候选正文、规则检查结果、运行日志的作用域为单个运行 + 单个章节/项目，不同运行之间互不可见。
2. 项目主数据的唯一写入路径是作者在 `commit` 阶段采纳候选；运行内任何中间产物不直接修改主数据。
3. 设置和项目资料在工作流启动时以快照形式读入运行内存，运行期间不受作者中途修改的影响。
4. 同一章节同一时刻只允许一个活跃运行；新运行必须在前一运行到达 `commit`、`cancel` 或 `fail`（作者选择丢弃）后才能启动。

### 5.4 边界情况处理

| 场景 | 系统行为 | 作者体验 |
| --- | --- | --- |
| 反馈后重跑 | 创建新候选，旧候选保留在运行历史中，不覆盖 | 看到新候选，可对比历史候选 |
| 中途关闭应用 | 运行快照已持久化，重新打开时检测到未完成运行 | 看到恢复提示，选择继续或丢弃 |
| 规则检查失败 | 检查结果保留在运行结束态，标记失败项 | 看到失败摘要，自行决定是否继续写入 |
| 源内容在运行期间被外部修改 | 运行使用启动时的快照继续，`commit` 前检测源变更 | 看到源已变更提示，确认后才写入 |
| 取消运行 | 运行进入 `cancel`，临时数据标记为可清理 | 取消确认后返回草稿编辑 |
| 从失败恢复 | 从最近持久化的阶段快照恢复，已完成的步骤不重跑 | 看到恢复进度，从断点继续 |
| 多个并发运行 | 系统拒绝在同一章节启动第二个运行 | 提示需先处理当前运行 |

## 6. UI Source of Truth

- 当前唯一 UI 稿：`editor.pen`
- 本文档与 [最新 PRD](prd.md) 一起定义产品事实来源。
