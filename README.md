# n0vel

<p align="center">
  <img src="docs/assets/n0vel-black-hole-wordmark.jpg" width="720" alt="n0vel 字标：黑洞与星河瀑布">
</p>

## 纯净的个人 AI 写作工作台。

**摒除干扰，沉浸创作。**

**让你的故事，如瀑布般奔涌而出。**

[下载桌面版](https://github.com/changw98ic/n0vel/releases/latest)

> n0vel 目前仍处于开发预览阶段。

## 下载桌面版

**[打开 GitHub Releases，下载最新桌面版](https://github.com/changw98ic/n0vel/releases/latest)**。安装包不需要 Flutter；在发布页的 **Assets** 中选择对应平台：

| 平台 | 下载与安装 |
| --- | --- |
| macOS（Apple Silicon / M 系列） | 下载 `.dmg`，打开后将 n0vel 拖到「应用程序」。当前安装包未经过 Apple 公证。 |
| Windows（x64） | 下载 `-windows-x64-setup.exe` 并按向导安装；也可下载 `-windows-x64-portable.zip`，解压后运行 `novel_writer.exe`。 |
| Linux（Debian / Ubuntu，amd64） | 下载 `_amd64.deb`，在下载目录使用 `sudo apt install` 并传入下载的文件路径，例如 `sudo apt install ./n0vel_2.0.0_amd64.deb`。 |

发布页提供 SHA-256 校验值。没有适合你平台的安装包，或想参与开发？见下文[从源码启动](#启动应用)。

![Novel Writer macOS 桌面端 AI 候选审阅截图](docs/assets/real-desktop-ai-review.png)

> **REAL APP SCREENSHOT** — 上图来自 macOS 桌面端运行中的 Workbench，使用临时演示数据和本地演示模型配置，展示 AI 候选稿审阅流程。

## 为心流而设计

默认把注意力留给正文。需要时再唤出人物、设定、伏笔和 AI 工具，不必为了查一条资料离开正在写的章节。

项目保存在本机。按标注改稿时，可先对照候选，再决定采纳哪一处。使用外部模型时，请求会发送完成任务所需的上下文。

## 适合做什么

- 管理多个小说项目。
- 维护角色资料、世界观规则、场景列表和参考材料。
- 在写作工作台中写正文，并让 AI 帮你续写、改写、审阅或润色。
- 在重要改动前保存版本，方便回看或恢复。
- 用阅读模式通读正文，减少编辑界面的干扰。
- 通过导入/导出迁移或备份项目。

## 启动应用

以下是从源码启动的步骤。使用上面的桌面安装包可跳过本节。

1. 安装 CI 当前固定的 Flutter stable 3.41.9；至少需要满足 `pubspec.yaml` 中的 Flutter/Dart 版本约束。
2. 在终端进入本项目目录。
3. 获取依赖：

```bash
flutter pub get
```

4. 在当前电脑上运行：

```bash
flutter run -d macos
```

如果你使用 Windows 或 Linux，把命令里的 `macos` 换成 `windows` 或 `linux`。当前 Web/Chrome 预览仍受本地 `sqlite3`/`dart:ffi` 依赖限制，建议先用桌面端试用。

如需从源码自行打包或了解预览构建的限制，请看 [Desktop Preview Builds](docs/desktop-preview-builds.md)。

## 第一次使用

1. 打开“设置”。
2. 在“默认模型”里填写模型服务：

| 字段 | 填什么 |
| --- | --- |
| 模型服务 | 给服务起一个容易识别的名字，例如 `OpenAI 兼容服务` |
| 接口地址 | 模型服务的接口地址，很多服务需要以 `/v1` 结尾 |
| 模型 | 服务商提供的模型名称 |
| 密钥 | 你的模型服务密钥 |

常见 OpenAI 兼容服务的示例“接口地址”和“模型”值见 [OpenAI-compatible provider examples](docs/openai-compatible-providers.md)。这些示例不会包含真实密钥；你需要使用自己的密钥。

设置页还提供“多模型服务配置”和“路由规则”等高级能力；首次使用只需先填写“默认模型”，无需配置路由。

3. 超时和并发设置先保持默认；只有请求经常超时或服务商有限流时再调整。
4. 点击连接测试，通过后保存。

应用会把项目资料保存在本机。使用 AI 功能时，请求提示词和必要上下文会发送给你配置的模型服务。

想先了解推荐的项目结构，可以查看 `test/fixtures/sample_project_fixture.json`。这个小型虚构示例包含角色、世界规则、场景和风格说明，不含真实密钥、私人文本或受版权保护的原文。

## 示例项目

想看看一部作品的梗概、人物、世界观和章节大纲整理好之后是什么样？看一下 [《月潮档案》示例项目](docs/sample-project-moon-tide.md)，它展示了一个已填充资料的长篇小说工作台。

## 推荐写作流程

1. **开书**：在「书架」点「新建作品」，选择开书方式：
   - **构建完整作品**：和「AI 编辑」对话，一起规划梗概、人物、世界观与章节大纲。讨论得差不多时点「整理开书方案」，看过 AI 整理出的方案后点「创建作品」，作品会带上这些资料。没聊完的讨论会保留，下次可以从讨论列表接着聊。
   - **先写草稿**：跳过前期规划，直接进入稿纸开写，之后随时补全设定。
   - 已有文稿可以用书架上的「导入」（空书架上是「导入作品」）导入 `.zip`、文件夹或 `.md` / `.txt` 文件。
2. **写正文**：进入「编辑」后直接写，正文会自动保存，状态栏显示「已保存」。
3. **和 AI 讨论**：点右侧「对话」打开 AI 对话，可以请它核对本场人物设定、分析节奏与逻辑，或联网查证背景资料。选中一段正文后右键「带入 AI 对话讨论」，就能针对这段提问。AI 对话不会直接覆盖正文；如果你明确要求改写示例、补写片段或展开大纲，它可以在对话里给出参考文本，由你决定是否放进正文。
4. **让 AI 帮忙改稿**：
   - 在正文里选中要改的句子，右键选「快速标注」，写下修改意见。
   - 点右侧「批改」，再点「AI 批量修订」，AI 会结合上下文给出逐条修改方案。
   - 对照修改前后，勾选要保留的改动，点「接受变更」写回正文；不想要就点「拒绝变更」。
5. **按大纲批量生成多章**（可选）：在左侧「正文章节」目录点「批量生成」，勾选章节后点「开始批量生成」。AI 会按章节顺序生成并自动保存到对应章节，每章写入都会保留版本记录，不会覆盖你已手动修改的正文。
6. **回看与备份**：
   - 大改前点右侧「快照」，再点「立即保存快照」，之后可以对比或恢复。
   - 想通读时，在顶栏「更多」里选「阅读模式」。
   - 需要备份或迁移时，使用「导入与导出」。

建书后想查看或补充这些资料，可以到「作品资料」里打开「人物库」「世界观」，或在左侧「正文章节」目录点「大纲管理」。

## 可核验的三章修复样本

仓库保留了一组来自已归档三章生成记录的派生修复稿，用来回归曾经出现的大纲关键情节遗漏、证据设备状态矛盾和跨场景重复表达问题：

- [三章修复稿与来源说明](artifacts/real_validation/three_chapter_repaired/README.md)
- [确定性修复审计](artifacts/real_validation/three_chapter_repaired/reports/deterministic-repair-audit.md)
- [生产 pre-quality 证据](artifacts/real_validation/three_chapter_repaired/reports/production-pre-quality-evidence.json)

这组派生文本的状态是 `unscored_unreleased`。12 个场景已经通过生产代码共用的 provider-free 确定性门禁，但没有继承旧稿分数，也没有伪造外部模型评分、候选证明或发布回执。正式发布评估要求同一最终正文再经过可候选 production polish、final council，并达到综合分 `>= 95`、各适用评分维度 `>= 90`。

## 主要页面

| 页面 | 用途 |
| --- | --- |
| Shelf | 创建、打开和切换项目 |
| Workbench | 正文写作、AI 辅助、反馈和版本操作 |
| Characters | 角色资料和一致性材料 |
| Worldbuilding | 世界观、地点、组织和规则 |
| Scenes | 场景列表、标题、摘要和顺序 |
| Style / References | 参考资料和风格要求 |
| Audit / Review tasks | 检查问题和后续修订项 |
| Versions | 草稿快照和版本回看 |
| Reading | 低干扰通读 |
| Import / Export | 项目迁移和备份 |
| Settings | 模型服务、密钥、主题、超时和路由设置 |

## 常见问题

| 问题 | 先检查什么 |
| --- | --- |
| AI 请求立刻失败 | 密钥是否填写并保存 |
| 连接不上模型服务 | 接口地址是否正确，是否需要 `/v1` |
| 提示模型不存在 | 模型是否和服务商后台里的模型 ID 完全一致 |
| 请求很慢或超时 | 适当调大接收超时，或降低并发上限 |
| AI 没有直接覆盖正文 | 「对话」不会直接覆盖正文，它给出的参考文本需要你自己放进正文；「AI 批量修订」的改动要你点「接受变更」才写回。章节目录里的「批量生成」会自动保存到对应章节，但不会覆盖你已手动修改的正文 |
| 生成时修改了角色或世界观 | 当前运行可能仍使用启动时的快照；需要最新资料时重新发起生成 |

更详细的安装排查、平台差异和模型配置说明见 [试用准备与已知问题](docs/trial-readiness.md)。

## 试用反馈

现阶段最需要验证的是：谁会用、为什么用、能否成功跑起来、是否能生成第一份候选稿、作者是否愿意采纳或继续反馈。

如果你是小说作者或 AI 写作爱好者，欢迎用 [Author feedback issue 模板](.github/ISSUE_TEMPLATE/author-feedback.yml) 反馈：

- 你的写作类型和最大痛点。
- 是否成功安装并创建项目。
- 是否填写角色、世界观或场景。
- 是否完成一次 AI 生成或改写。
- 候选稿确认流程是否比直接覆盖正文更安心。
- 哪个功能最影响你继续使用。

## 给开发者

首次拉取代码后先获取依赖；后续验证使用 `--no-pub`，避免测试过程隐式改变锁文件：

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub -r compact
make docs-check
```

上面的完整 `flutter test` 会包含较长的评估、恢复和 release-evidence 测试；其中真实 provider 用例需要显式授权和完整运行时配置，未授权时会按测试设计跳过。日常快速基线可先运行 `flutter analyze --no-pub` 和 `make docs-check`，再按改动范围选择测试文件。

文本生成质量与三章证据的聚焦回归：

```bash
flutter test --no-pub \
  -r compact \
  test/story_generation_quality_regression_test.dart \
  test/quality_gate_pipeline_adversarial_test.dart \
  test/repaired_three_chapter_artifact_test.dart
```

可选的 `make rag-vector-eval` 会运行 10 万条、64 维确定性向量基准；它用于验证 SQLite LSH 的召回、候选上限、重开行为和写入守恒，不代表高维 embedding 模型的语义质量。独立语料导入/评测工具使用 `VectorEmbeddingProfile` 绑定 provider、model digest 与 dimension；应用默认 RAG 仍使用本地 64 维 fallback。

架构说明在 [docs/architecture.md](docs/architecture.md)，产品需求在 [docs/prd.md](docs/prd.md)。章节恢复与提交契约见 [Chapter Generation Recovery Spec](docs/chapter-generation-recovery-spec.md)，Agent 评估与 release-evidence 边界见 [Agent Engineering Evaluation Spec](docs/agent-engineering-evaluation-spec.md)。

桌面预览构建和本地 macOS 打包说明见 [Desktop Preview Builds](docs/desktop-preview-builds.md)。

macOS 上还可以运行 `make verify-macos` 执行仓库固定的完整桌面验证入口。

开发与验收相关资料：

- [桌面端 E2E 验收清单](docs/e2e-acceptance-checklist.md)
- [n0vel 推广与增长路线图](docs/growth-roadmap.md)
- [开发者与推广资料](docs/developer-and-promotion-notes.md)（推广素材清单与真实性标签、持久化内容的 issue 记录规则）

### 当前工程状态

当前代码已经具备从场景资料到可审阅候选稿的完整生产路径，但产品仍处于开发预览阶段：

| 能力 | 当前实现 |
| --- | --- |
| 候选稿与提交 | 生成过程使用运行级材料快照；候选稿不会直接覆盖正文。候选证明和待批准写入在展示前封存；作者采纳事务会重新校验证明，再原子提交正文、版本、回执和 outbox。派生的 RAG 索引工作可从 outbox 恢复。 |
| 大纲与连续性 | 有效且包含 `evidenceGroups` 的 `requiredOutlineBeats` 会要求最终正文提供原文证据；同时提供 `continuityLedger` 与 `continuityEntityDeclarations` 时会校验 typed 状态，并由后续场景重载已提交结果。formal execution 或显式 require 标记缺少相应契约时 fail closed；未声明契约时，不宣称系统会自动追踪任意情节事实。 |
| 文本质量门 | 作者试写记录综合分，并要求各适用评分维度不低于 90。正式发布评估还要求综合分不低于 95。场内重复、钩子和独立审稿在场景流水线校验；跨场景模板/长片段重复与角色引入由章节级运行和显式质量报告校验，并非所有单场景入口都会自动执行。 |
| 可恢复与审计 | 阶段 checkpoint、REPLAN/修订历史、物理模型调用、并发区间、候选证明、提交回执和失败原因均保留可核验记录。 |
| 本地 Hybrid RAG | 应用默认路径使用 FTS5、中文 unigram/bigram side index 和确定性的 64 维本地 fallback embedding，再经 SQLite LSH 与 cosine 重排。Ollama、LM Studio/llama.cpp、高维 embedding profile 和严格模型/维度绑定目前用于独立语料导入及评测工具，尚不是默认 UI 建库路径。 |

真实生成效果仍取决于模型、材料完整度和作者反馈；涉及外部 KMS、正式签名身份和完整 provider 预算的 release-evaluation 路径默认关闭，不能由本地 smoke、测试夹具或 API key 存在替代。

### 续写与改写流水线说明

无选区的 Continue/Rewrite 会进入可恢复的完整场景流水线；带选区的 Rewrite 走局部改写确认流。完整场景流水线执行当前 brief 已启用的确定性门、独立终审和质量门；质量失败默认最多进行两次定向修订，沿用各适用维度 90 分的要求，耗尽后保留 typed 阻断原因而不生成可提交候选。启用相应硬门的章节级运行还会执行跨场景检查。

## 许可证

本项目采用 [Apache License 2.0](LICENSE) 许可证，版权所有：Copyright 2026 changw98ic。
