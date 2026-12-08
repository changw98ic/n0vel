# n0vel

<p align="center">
  <img src="docs/assets/n0vel-black-hole-wordmark.jpg" width="720" alt="n0vel">
</p>

<h2 align="center">把控每一行文字的本地 AI 长篇小说工作台</h2>

<p align="center">
  <strong>AI 提供草稿与灵感，你决定最终落笔。拒绝流水线黑盒，专为长篇连载与精校创作打造。</strong>
</p>

<p align="center">
  <a href="https://github.com/changw98ic/n0vel/releases/latest"><strong>下载桌面版</strong></a>
  ·
  <a href="docs/sample-project-moon-tide.md">体验示例项目《月潮档案》</a>
  ·
  <a href="docs/openai-compatible-providers.md">模型接入指南</a>
  ·
  <a href=".github/ISSUE_TEMPLATE/author-feedback.yml">反馈与建议</a>
</p>

---

<p align="center">
  <!-- TODO: 替换为真实的 Workbench 截图或 GIF 动图路径 -->
  <img src="docs/assets/workbench-screenshot.png" width="880" alt="n0vel Workbench 候选稿审阅界面">
  <br>
  <em>沉浸式正文编辑 · 设定上下文随手调取 · AI 候选稿双栏对比审阅</em>
</p>

---

## 为什么是 n0vel？

写长篇小说时，通用笔记软件缺少对“人物、场景、设定集”的结构化上下文支撑；而市面上的“一键写书”工具又往往把作者挤到一边，生成大量无法直接阅读的塑料文本污染原稿。

**n0vel 选择站在严肃创作者这一边：**

### 1. 候选稿机制：AI 绝不直接污染你的正文
无论是续写、扩写还是润色，AI 的输出永远先进入**候选稿审阅区（Staging & Review）**。你可以对照原稿逐段审阅、手动改写或挑拣吸收。最终入库的每一个字，都经过你的拍板。

### 2. 上下文同库：告别在十几个设定文档间切屏
人物小传、角色关系、世界观法则、分场细纲与文风参考，全部内嵌在同一个小说工程内。写作时按需侧滑呼出，调用 AI 时自动组装关联设定，避免长篇连载后期“吃书”与人设崩塌。

### 3. 正文绝对居中：不被工具感打断心流
没有满屏复杂的表单和节点连线。打开工作台就是干净的章节正文，工具栏与设定面板平时隐身，需要时一键唤出；写完随时切入低干扰**阅读模式**，以读者视角审视叙事节奏。

### 4. 本地优先 & 自带模型（BYOK）
* **数据完全归你**：所有稿件、设定与历史版本快照均保存在本地硬盘，断网亦可安心码字，支持随时导出备份。
* **不被平台绑架**：无强制订阅，无字数抽成。支持接入任何 OpenAI 兼容接口（DeepSeek、Claude 中转、OpenAI 或本地 Ollama 模型），丰俭由人。

---

## 核心功能一览

| 模块 | 解决什么问题 |
| :--- | :--- |
| **Workbench（创作台）** | 沉浸式章节码字，按需唤出续写、改写与扩写助手 |
| **AI Review（候选审阅）** | 独立隔离 AI 生成草稿，支持原文比对、人工精修后合入正文 |
| **Characters & World** | 集中管理人物卡、阵营组织与世界底层规则，随时检索引用 |
| **Scenes（场景编排）** | 规划章节细纲、场景摘要与叙事顺序，把控长篇结构 |
| **Style（文风锚定）** | 挂载参考语料与行文禁忌，压制常见“AI 腔” |
| **Versions（快照回溯）** | 关键大改前一键留存快照，随时比对差异或无损回滚 |

---

## 3 分钟快速上手

### 第一步：下载安装

前往 [**GitHub Releases**](https://github.com/changw98ic/n0vel/releases/latest) 获取对应平台的安装包（发布页附带 SHA-256 校验值）：

* **Windows (x64)**：下载 `-windows-x64-setup.exe` 安装包，或解压 Portable 绿色版即开即用。
* **macOS (Apple Silicon)**：下载 `.dmg` 并拖入 `Applications` *(注：当前预览版暂未签名公证，首次打开若提示无法验证，请在「系统设置 - 隐私与安全性」中点击仍要打开)*。
* **Linux (Debian / Ubuntu / Pop!_OS)**：下载 `_amd64.deb`，终端执行 `sudo apt install ./文件名.deb`。

### 第二步：接入你的模型

进入「设置」，填入任意 OpenAI 兼容服务的 `Base URL`、`模型名称` 与 `API Key`，点击连接测试即可（主流服务商填写示例见 [模型配置指南](docs/openai-compatible-providers.md)）。

### 第三步：开始连载（或体验官方示例）

新建你的第一部小说工程，或者直接导入内置的 [《月潮档案》示例项目](docs/sample-project-moon-tide.md)，直观看看一部完整小说的设定集、场景与候选稿工作流是如何运转的。

---

## 参与共建与开发文档

n0vel 仍在快速迭代中。如果你在连载或日常码字中有任何觉得卡手、打断心流的地方，欢迎直接[提交作者使用反馈](.github/ISSUE_TEMPLATE/author-feedback.yml)。

对架构实现或本地构建感兴趣的开发者，可参阅：
[架构设计说明](docs/architecture.md) · [产品需求定义](docs/prd.md) · [桌面构建指南](docs/desktop-preview-builds.md) · [已知问题与验收标准](docs/trial-readiness.md)

---

<p align="center">
  <strong>n0vel</strong> — 故事属于作者，工具退居幕后。
</p>
