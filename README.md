# n0vel

<p align="center">
  <img src="docs/assets/n0vel-black-hole-wordmark.jpg" width="720" alt="n0vel">
</p>

<h2 align="center">把落笔权留给作者的本地 AI 长篇小说工作台</h2>

<p align="center">
  <strong>支持单句标注精修、分屏对照前文与多章连载推进——用 AI 提速，但不向塑料文本妥协。</strong>
</p>

<p align="center">
  <a href="https://github.com/changw98ic/n0vel/releases/latest"><strong>下载桌面版</strong></a>
  ·
  <a href="docs/openai-compatible-providers.md">模型接入说明</a>
  ·
  <a href=".github/ISSUE_TEMPLATE/author-feedback.yml">作者反馈</a>
</p>

<p align="center"><img src="docs/assets/n0vel-v2.0.0-workbench-linux.png" width="960" alt="n0vel v2.0.0 写作台：章节列表、正文编辑器与写作助手"></p>
<p align="center"><sub>n0vel v2.0.0 · Linux 实机 · 《月潮档案》样例</sub></p>

<details>
<summary>查看章节大纲与操作演示</summary>

<p align="center"><img src="docs/assets/n0vel-v2.0.0-outline-linux.png" width="960" alt="n0vel v2.0.0 章节大纲"></p>

<p align="center"><img src="docs/assets/n0vel-desktop-walkthrough.gif" width="960" alt="n0vel 桌面端从空书架到导出作品的交互演示"></p>

</details>

---

## 为什么做 n0vel？

写长篇小说时，通用笔记软件管不好几十万字的人物台词、伏笔与前文对照；而市面上的“一键写书”工具又把作者挤到一边，用无法卒读的流水线文本直接覆盖原稿。

**n0vel 为真正看重成稿质量的创作者而设计：**

* **边界分明的改稿与生成**：你可以选中句子打上批注、逐条勾选采纳修改；可以针对单场戏生成候选稿、整稿决定去留；也可以勾选多章按序批量推进——所有自动写入均留存版本快照，一旦遇到你的手动改稿即刻让路。
* **专为连载打造的正文现场**：左边推进当前章，右边随时分屏翻阅前文、按角色筛选全部对白、核对待回收的伏笔，或按起点、番茄等网文赛道检查对白占比与套话密度。
* **零配置开写，本机 Agent 即连即用**：有灵感时跳过一切设定秒进纯净编辑器，需要筹备长篇时再通过对话整理开书方案。自动识别本机已有的 **Claude Code、Codex、Antigravity (agy)、Cursor、Workbuddy、DeepSeek Harness** 等工具，无需重复翻找密钥；同样支持接入本地 Ollama 或使用自有密钥连接任意 OpenAI 兼容模型服务。
* **100% 本地掌控**：稿件、设定集与历史版本全部保存在本地硬盘，断网照常码字，随时按章或整书导出为 Markdown / TXT / ZIP。

---

## 工作台能力一览

| 创作场景 | n0vel 提供什么 |
| :--- | :--- |
| **沉浸码字与前文核对** | 正文居中写作；支持分屏对照历史章节，或按单一角色筛选台词，统一人物语气。 |
| **设定同库与伏笔追踪** | 集中维护大纲、人物小传、世界观与文风（可作用于全书或单章）；写作时随手回看上一场结尾与待回收伏笔。 |
| **边写边聊的审稿搭档** | 在侧栏直接就当前稿件追问人设逻辑与叙事节奏，需要考据背景时可手动开启联网查询。 |
| **批注精修与候选审阅** | 原文划线写下修改要求，批量处理后逐项勾选采纳；整场景续写独立生成候选稿，满意再合入。 |
| **多章批量推进** | 勾选章节按序生成并自动留存版本记录，支持进度追踪、中断续跑与手改稿冲突保护。 |
| **量化体检与赛道评分** | 快速定位文本问题并统计对白占比、套话密度；支持按起点、番茄等赛道标准评估当前场景。 |
| **无损版本回溯** | 随时对比当前正文与任意历史快照的差异，恢复旧版前自动为当前稿件留底备份。 |

---

## 下载与开始

前往 [**GitHub Releases**](https://github.com/changw98ic/n0vel/releases/latest) 获取安装包（附 SHA-256 校验）：

* **macOS (Apple Silicon)**：下载 `.dmg` 拖入「应用程序」*(未公证预览版首次打开若受阻，请在「系统设置 - 隐私与安全性」中点击仍要打开)*。
* **Windows (x64)**：下载 `-windows-x64-setup.exe` 安装，或解压 Portable ZIP 即开即用。
* **Linux (Debian / Ubuntu，amd64)**：下载 `_amd64.deb`，执行 `sudo apt install ./文件名.deb`。

安装后直接新建作品即可动笔。若本机未安装可自动发现的 AI 工具，在设置中选择服务商预设或填入接口地址与密钥，输入或自动发现模型后保存即可（详见 [模型接入说明](docs/openai-compatible-providers.md)）。

---

## 隐私与共建

* 所有小说工程数据均存储在你的本地设备；仅在主动调用 AI 或联网查证时，相关上下文才会发送至你所选的模型服务提供方。
* 欢迎在日常连载中挑刺——任何打断心流的设计或想法，请直接提交至 [作者反馈](.github/ISSUE_TEMPLATE/author-feedback.yml)。
* 架构与构建参考：[架构说明](docs/architecture.md) · [产品需求文档](docs/prd.md) · [桌面构建说明](docs/desktop-preview-builds.md)

---

<p align="center">
  <strong>n0vel</strong> — 故事属于作者，工具退居幕后。
</p>
