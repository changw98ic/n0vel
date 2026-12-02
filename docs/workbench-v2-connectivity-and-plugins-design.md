# Workbench V2 · 插件化体系与三模 AI 接入技术设计（AGY ACP & 账号免费额度）

- 状态：Proposed / Ready for Review（规划文档，不代表实现已完成）
- 创建日期：2026-12-02
- 关联 Issue：[#110](https://github.com/changw98ic/n0vel/issues/110)
- 上游规格：[workbench-v2-spec.md](workbench-v2-spec.md)
- Phase 1 联动：[workbench-v2-phase1-tech-design.md](workbench-v2-phase1-tech-design.md)

---

## 一、背景与总体架构

为了同时满足两项核心战略诉求：
1. **保持主工作台极致纯净**：把多 Agent 编排、多角色扮演、角色认知/意图揣摩等重型能力剥离为可选插件；
2. **让作者零门槛用上 AI**：在保留既有 BYOK 的同时，新增 **AGY ACP 本地连接** 与 **n0vel 账号注册登录免费 AI 请求**；

系统采用两条正交的解耦边界：
- **功能扩展边界**：`N0velPlugin` + `WorkbenchPluginHost`（进程内模块化插件，默认关闭重型能力）。
- **AI 传输边界**：所有模型调用统一经由既有 [AppLlmClient](../lib/app/llm/app_llm_client_contract.dart) 契约路由，底层按用户所选连接模式分发至 `N0velManagedLlmClient`（账号免费代理）、`AgyAcpLlmClient`（本机 `agy acp --stdio`）或 `IoAppLlmClient`（既有 BYOK）。

```mermaid
flowchart LR
    UI["纯净写作工作台\n(局部 AI / 精修 / 评分 / 插件)"] --> Router["AppLlmConnectionRouter\n(implements AppLlmClient)"]
    Router -->|"Mode 1: 账号免费额度"| Cloud["N0velManagedLlmClient\nHTTPS + Bearer Token + 自动刷新 + 配额感知"]
    Router -->|"Mode 2: AGY ACP"| Acp["AgyAcpLlmClient\nstdio JSON-RPC 2.0 -> agy acp --stdio"]
    Router -->|"Mode 3: BYOK"| Byok["既有 IoAppLlmClient\nOpenAI / DeepSeek / Kimi / Anthropic / Ollama ..."]

    Cloud --> Gateway["n0vel Auth & Free-AI Gateway\n(独立后端服务：鉴权 / 限流 / 免费配额 / 上游代理)"]
    Acp --> LocalAgy["本机 agy CLI 进程\n(复用用户已登录的 Antigravity 订阅)"]
```

---

## 二、Part A · 插件化体系设计（剥离多 Agent / 角色扮演 / 意图推演）

### 2.1 设计原则
- **进程内声明式模块化**（非高风险动态脚本执行）：基于 Dart 接口边界与 Riverpod/ServiceRegistry 组合，确保桌面端稳定、可静态类型检查、跨平台可打包。
- **默认关闭、零视觉残留**：未启用插件时，工作台不渲染该插件的任何面板图标、模拟摘要文案或恢复提示；也不在应用启动阶段热初始化其重型依赖。
- **零资产破坏**：不删除既有 `lib/features/story_generation/` 与 V29 数据库表，保证所有历史项目数据与回归测试完好无损。

### 2.2 核心接口（`lib/app/plugins/`）

```dart
abstract interface class N0velPlugin {
  String get id;
  String get displayName;
  String get description;
  String get category; // e.g. 'ai_orchestration', 'quality_evaluation'
  bool get defaultEnabled;

  /// 插件被启用时按需注册私有服务（幂等）
  void registerServices(ServiceRegistry registry);

  /// 注册独立页面路由（如 sandbox 监控页）
  void registerRoutes();

  /// 向工作台贡献可选右侧工具面板页签
  List<WorkbenchPluginPanelContribution> workbenchPanels();

  /// 向工作台画布顶部贡献可选轻浮条（如未完成多 Agent 运行的恢复提示）
  Widget? buildWorkbenchOverlayBanner(BuildContext context, WidgetRef ref);

  /// 向 Cmd/Ctrl+K 命令面板贡献命令
  List<WorkbenchCommandEntry> commandPaletteEntries(BuildContext context, WidgetRef ref);
}
```

- `WorkbenchPluginHost`：
  - 持有所有内置插件清单与当前 `enabledPluginIds`（持久化于 `AppSettingsSnapshot.enabledPluginIds`，默认空集合 `{}`）；
  - 当用户在「设置 → 插件中心」开启/关闭某个插件时，触发状态变更并安全挂载/卸载工作台 UI 槽位（若关闭时该插件有活跃运行，先提示取消或等待结束）。

### 2.3 `MultiAgentStoryStudioPlugin` 剥离清单

| 能力 | 原耦合位置 | 插件化后归属 |
| --- | --- | --- |
| 13 阶段场景生成 / 导演规划 / 节拍解析 | `WorkbenchOrchestrator.prepareAiGeneration` 默认路径 | `MultiAgentStoryStudioPlugin` 专属「多 Agent 试写」动作 |
| 多角色扮演（`SceneRoleplayRuntime`）与角色意图/信念推演（`SceneCognitionUpdater`） | 默认常驻 `registerFeatureServices` + `AppSimulationStore` | 插件启用后注册并暴露入口 |
| 候选稿面板与崩溃恢复条（`WorkbenchCandidatePanel` / `_RunRecoveryPrompt`） | 硬编码在 `workbench_shell_builders.dart` | 通过 `buildWorkbenchOverlayBanner` 与插件面板槽注入 |
| 模拟摘要展示（`'模拟摘要：...'`） | 硬编码在 `workbench_ai_controller.dart` 与 `workbench_ai_review_dialog.dart` | 改为可选元数据扩展字段，插件未启用时不显示 |
| 沙盒监控页（`SandboxMonitorPage`） | `feature_routes.dart` | 由插件贡献命令面板与工具面板入口（路由保留向后兼容） |

---

## 三、Part B · AGY ACP 本地连接设计（Phase 2）

基于本机实测 `agy acp --help` 验证的官方 CLI 能力：`agy acp --stdio` 提供标准 **Agent Client Protocol (ACP) JSON-RPC 2.0 over stdio** 服务端，且提供 `agy acp --login` 交互式登录子命令。

### 3.1 模块结构（新增 `lib/app/llm/acp/`）

```text
lib/app/llm/acp/
├── acp_json_rpc_codec.dart       // NDJSON / JSON-RPC 2.0 编解码与请求-响应关联器
├── agy_acp_process_manager.dart  // agy 二进制探测、子进程拉起、心跳、崩溃重启、优雅关闭
├── agy_acp_protocol_client.dart  // ACP 握手 (initialize) / session/new / session/prompt / session/cancel
├── agy_acp_llm_client.dart       // 实现 AppLlmClient，将 AppLlmChatRequest 桥接至 ACP 会话
└── agy_acp_llm_client_stub.dart  // 非桌面平台（Web）优雅降级桩
```

### 3.2 协议交互与流式桥接

```mermaid
sequenceDiagram
    participant WB as n0vel Workbench
    participant Client as AgyAcpLlmClient
    participant Proc as agy acp --stdio

    WB->>Client: chatStream(AppLlmChatRequest)
    Client->>Proc: JSON-RPC initialize (clientInfo, capabilities)
    Proc-->>Client: initialized (agentCapabilities, authStatus)
    Client->>Proc: JSON-RPC session/new (cwd: isolatedEmptyDir, model?)
    Proc-->>Client: { sessionId }
    Client->>Proc: JSON-RPC session/prompt (sessionId, compiledSystemAndUserPrompt)
    loop 流式输出
        Proc-->>Client: notification session/update (agent_message_chunk)
        Client-->>WB: emit delta chunk
    end
    Proc-->>Client: response { stopReason: end_turn, usage? }
    Client-->>WB: close stream / return AppLlmChatResult
```

### 3.3 安全、权限与生命周期硬约束

1. **只读纯文本安全隔离（严禁误改本地文件）**：
   - 启动 `agy acp --stdio --sandbox --disable-telemetry`（默认不传 `--dangerously-skip-permissions`）；
   - `session/new` 绑定隔离的空工作目录（不把用户整个小说仓库路径交给 Agent 任意写盘）；
   - 如 `agy acp` 发起任何 `session/request_permission` 工具权限请求（如写文件、执行 Shell），`AgyAcpProtocolClient` **在写作补全模式下默认自动拒绝（reject）**，并提示系统指令“仅以纯文本返回结果，不调用文件/终端工具”。
2. **本机环境检测与一键认证引导**：
   - 设置页「AGY ACP 连接」提供：
     - 自动探测 `$PATH` 中的 `agy`（及支持用户手动选择二进制路径）；
     - 一键「测试连接」：执行 `initialize` 探测登录态与可用模型列表；
     - 未登录时提供清晰引导按钮（调用系统终端执行 `agy acp --login` 或展示命令一键复制），不把 Google 登录凭证经手 n0vel 存储。
3. **取消、超时与防僵尸进程**：
   - 用户点击取消或触发超时时，向 `agy acp` 发送 `session/cancel`；超过宽限期（3s）无响应则回收当前会话进程；
   - 实现 `AppLlmPhysicalDispatchLifecycle.shutdownPhysicalDispatches()`，在应用退出（`NovelWriterApp._beginNormalShutdown`）或用户切换连接模式时发送 `SIGTERM`（超时转 `SIGKILL`），严禁留下孤儿 `agy` 进程；
   - 空闲超过 10 分钟自动回收驻留子进程，按需冷启动复用。
4. **与既有 Formal Dispatch 契约隔离**：
   - `AgyAcpLlmClient` 服务于工作台交互式 AI 请求；实验性 HTTP single-physical-dispatch 合约继续保持严格校验，不放宽已有安全测试约束。

---

## 四、Part C · n0vel 账号注册登录与免费 AI 请求设计（Phase 2）

### 4.1 架构边界提醒（重要）

> 当前 `/Volumes/ORICO/Novel` 仓库为**纯 Flutter 桌面客户端**，尚不包含后端服务代码。  
> **安全铁律**：严禁在 Flutter 客户端内置上游厂商 API Key 来提供“免费 AI”（打包二进制会在数分钟内被逆向提取并盗刷）。免费 AI 请求必须通过独立的轻量后端网关中转签发与限流。

因此将实现明确拆分为 **客户端接入层（本仓库交付）** 与 **后端服务合约（独立后端/云函数实现，客户端可先对接本地 Mock 联调）**。

### 4.2 客户端设计（新增 `lib/features/account/`）

```text
lib/features/account/
├── domain/account_models.dart           // N0velUserProfile, AccountAuthTokens, FreeQuotaSnapshot, AccountStatus
├── data/account_token_storage.dart      // 复用 SettingsJsonCipher + SettingsKeyManager 加密持久化 Token
├── data/account_auth_service.dart       // 注册、邮箱验证码/密码登录、OAuth(可选)、Refresh Token、登出、查配额
├── data/account_session_store.dart      // Riverpod 状态管理（signedOut / signedIn / tokenRefreshing / quotaExhausted）
├── data/n0vel_managed_llm_client.dart   // 复用 OpenAiCompatibleAdapter 协议，自动附带 Bearer Token + 401 自动刷新 + 429/402 额度映射
└── presentation/account_auth_sheet.dart // 轻量登录/注册弹窗 + 额度进度条 + 切换 AGY ACP / BYOK 引导
```

- **登录态与安全存储**：
  - `accessToken`（短期，如 15–60 分钟）与 `refreshToken`（长期可吊销）通过仓库现有 `SettingsJsonCipher` + `SettingsKeyManager` 加密保存于本地独立凭证文件，绝不明文落入 `settings.json` 或 `telemetry.db` 日志。
- **配额透明与优雅降级**：
  - 登录后在设置页与 AI 面板底角轻量展示剩余免费额度（如「今日免费额度 18 / 20 次」或剩余 Token）；
  - 遇到 `402 / 429 quota_exceeded` 时，提示精确的重置时间，并提供一键切换至 **AGY ACP** 或 **BYOK** 的快捷按钮，不中断用户继续离线写作。
- **隐私承诺**：
  - 明确告知用户：账号系统仅用于身份认证与免费 AI 额度核算，小说工程文件、大纲与历史快照不上传云端。

### 4.3 后端网关最小 API 契约（供服务端实现与客户端联调）

建议采用轻量 Serverless / 边缘网关（如 Cloudflare Workers + D1/KV，或 Supabase + Edge Functions，或 Go/Node 单体服务）实现以下 6 个 HTTPS 接口：

| 端点 | 方法 | 职责 | 关键字段 / 状态码 |
| --- | --- | --- | --- |
| `/v1/auth/send-code` | `POST` | 发送邮箱注册/登录验证码（防刷频率限制 + Turnstile/人机校验） | `{ email, purpose }` → `200` / `429` |
| `/v1/auth/register` 或 `/v1/auth/login` | `POST` | 注册或登录签发 JWT | 返回 `{ user: { id, email, tier }, accessToken, refreshToken, expiresAt }` |
| `/v1/auth/refresh` | `POST` | 使用 `refreshToken` 轮换新 `accessToken` | `{ refreshToken }` → 新 token 对；吊销返回 `401` |
| `/v1/auth/logout` | `POST` | 吊销当前设备 `refreshToken` | `Authorization: Bearer ...` → `204` |
| `/v1/account/quota` | `GET` | 查询当前账号免费额度与可用模型列表 | `{ plan, dailyLimit, dailyUsed, remainingTokens, resetsAt, allowedModels }` |
| `/v1/ai/chat/completions` | `POST` | OpenAI-compatible 代理转发（支持 SSE `stream: true`） | 校验 Bearer JWT → 校验模型白名单与最大 `max_tokens` → 原子预扣/结算配额 → 转发上游免费/低成本模型；超额返回 `429` + `{ errorCode: "quota_exceeded", resetsAt }` |

服务端风控最低要求：
- 仅开放白名单轻量/高性价比模型给免费层，限制单次 `max_tokens` 与并发数（如每账号并发 ≤ 2）；
- 邮箱域黑名单（拦截常见一次性临时邮箱）+ IP/设备级滑动窗口限流；
- 上游推理请求**不落盘存储用户小说正文**（仅记录脱敏后的 `userId`、模型名、Token 计数与状态码）。

---

## 五、Phase 2 落地拆解建议（紧接 Phase 1）

| 任务 ID | 范围 | 前置依赖 | 验收要点 |
| --- | --- | --- | --- |
| `W2-P2-01` | `AppLlmConnectionRouter` 与 `AiConnectionMode` 设置重构（三模统一选择与降级） | Phase 1 完成 | 切换免费账号 / AGY ACP / BYOK 无需重启，离线降级清晰 |
| `W2-P2-02` | `AgyAcpProcessManager` + `AgyAcpProtocolClient` + `AgyAcpLlmClient` + 桌面端设置引导 | `W2-P2-01` | 本机 `agy acp --stdio` 流式吐字、取消、拒绝写盘权限、退出零僵尸进程 |
| `W2-P2-03` | `lib/features/account/` 客户端注册登录、加密 Token 存储、配额展示与 `N0velManagedLlmClient`（带本地 Mock Server 集成测试） | `W2-P2-01` | 注册/登录/自动刷新/超额降级全路径单测与集成测试通过 |
| `W2-P2-04` | 工作台轻量行内 AI（右键局部润色/扩写/精简 + AI 面板单轮改写/续写，彻底独立于多 Agent 插件） | `W2-P2-01` | 默认关闭多 Agent 插件时仍可流畅完成选中文字 AI 润色与 Diff 采纳 |
| `W2-P2-05` | n0vel Auth & Free-AI Gateway 后端部署（独立服务或 `server/` 目录，按 4.3 契约交付） | 确认后端托管栈 | 端到端真机联调注册 → 登录 → 免费流式改写 → 超额拦截 |
