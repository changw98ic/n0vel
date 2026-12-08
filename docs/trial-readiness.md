# 试用准备与已知问题

本文档帮助你从零开始跑起 n0vel，并解决试用过程中最常见的问题。

## 最快启动路径：下载桌面版

普通试用推荐直接下载桌面安装包，不需要安装 Flutter。**[打开 GitHub Releases，下载最新桌面版](https://github.com/changw98ic/n0vel/releases/latest)**，在发布页的 **Assets** 中选择对应平台（当前最新版为 v2.0.0）：

| 平台 | 下载与安装 |
| --- | --- |
| macOS（Apple Silicon / M 系列） | 下载 `n0vel-2.0.0-macos-arm64.dmg`，打开后将 n0vel 拖到「应用程序」。当前安装包未经过 Apple 公证。 |
| Windows（x64） | 下载 `n0vel-2.0.0-windows-x64-setup.exe` 并按向导安装；也可下载 `n0vel-2.0.0-windows-x64-portable.zip`，解压后运行 `novel_writer.exe`。 |
| Linux（Debian / Ubuntu，amd64） | 下载 `n0vel_2.0.0_amd64.deb`，在下载目录使用 `sudo apt install` 并传入下载的文件路径，例如 `sudo apt install ./n0vel_2.0.0_amd64.deb`。 |

发布页同时提供 SHA-256 校验值。

启动后打开「设置」→「AI 连接」，选择一种 AI 连接方式（见下方 [AI 连接配置](#ai-连接配置)），然后就可以在「书架」新建作品、和 AI 对话、开始写作。

## 从源码启动

没有适合你平台的安装包，或想参与开发时，可以从源码运行。

前提：你的电脑已安装 CI 当前固定的 Flutter stable 3.41.9。若 CI 版本更新，以工作流中的固定版本为准。如果还没有，见下方 [Flutter 安装](#flutter-安装)。

```bash
git clone https://github.com/changw98ic/n0vel.git
cd n0vel
flutter pub get
flutter run -d macos   # Windows 换 windows，Linux 换 linux
```

启动后打开「设置」→「AI 连接」，选择一种 AI 连接方式（见下方 [AI 连接配置](#ai-连接配置)），然后就可以在「书架」新建作品、和 AI 对话、开始写作。

## Flutter 安装

n0vel 是 Flutter 桌面应用。推荐使用 CI 当前固定的 Flutter stable 3.41.9，并确保 SDK 满足 `pubspec.yaml` 中的 Flutter/Dart 约束。

1. 前往 [flutter.dev/docs/get-started/install](https://flutter.dev/docs/get-started/install) 选择你的操作系统。
2. 按指引解压并加入 `PATH`。
3. 运行 `flutter doctor`，确认 Desktop 支持已开启。

```bash
flutter doctor
# 确认输出中有 ✓ 的 macOS / Windows / Linux develop 条目
```

如果 `flutter doctor` 显示桌面支持未开启，运行：

```bash
flutter config --enable-macos-desktop   # 或 --enable-windows-desktop / --enable-linux-desktop
```

### 平台命令速查

| 平台 | 启动命令 | 备注 |
| --- | --- | --- |
| macOS | `flutter run -d macos` | 需要 Xcode 及 Command Line Tools |
| Windows | `flutter run -d windows` | 需要 Visual Studio 桌面开发工作负载 |
| Linux | `flutter run -d linux` | 需要 GTK3、pkg-config 等系统依赖，见 `flutter doctor` 提示 |

### 为什么不推荐 Web / Chrome

当前 n0vel 使用 `sqlite3` 通过 `dart:ffi` 做本地存储，这个依赖在 Web/Chrome 上需要额外的 WASM 适配，尚未完成。桌面端是目前唯一稳定的试用路径。

## AI 连接配置

打开「设置」，进入「AI 连接」标签，在「AI 连接方式」里选择一种：

| AI 连接方式 | 适合谁 | 怎么配置 |
| --- | --- | --- |
| 自有密钥 | 已经有模型服务账号和密钥的作者 | 在「默认模型」里填写下方字段，点「保存配置」 |
| 本地 AI 工具 | 电脑上已经装好并登录了 Codex、Claude Code、OpenCode、Cursor 等 AI 工具的作者 | 选择要使用的本地 AI 工具，点「检测连接与模型」确认能连上，再点「保存本地工具设置」。仅支持桌面系统 |
| n0vel 免费账号 | 想先免配置试用的作者 | 点「登录或注册」登录后使用免费额度；已登录时可点「管理账号与额度」查看剩余次数 |

桌面版启动时，如果你还没有配置任何 AI 连接，「书架」会自动探测本机已登录的本地 AI 工具，找到后自动切换到「本地 AI 工具」并提示「已自动配置 …」。

### 「自有密钥」配置清单

| 步骤 | 字段 | 填写说明 |
| --- | --- | --- |
| 1 | 模型服务 | 给服务起个名字，如 `OpenAI 兼容服务`；也可以点选 DeepSeek、OpenAI、Moonshot (Kimi)、硅基流动、Ollama 本地等常用服务自动填入地址 |
| 2 | 接口地址 | API 接口地址，**注意是否需要以 `/v1` 结尾**（大部分服务需要） |
| 3 | 模型 | 服务商提供的模型 ID，如 `gpt-4o`、`deepseek-chat`，必须和后台完全一致；也可以点「自动发现模型」从接口拉取可用模型列表 |
| 4 | 密钥 | 你的密钥 |
| 5 | 保存 | 点「保存配置」 |

「测试连接」不是默认模型表单上的按钮，它是「高级设置」标签 →「多模型服务配置」里每条额外模型服务上的图标按钮，用来单独测试那条服务。

「高级设置」标签里还有「按场景分配模型」和「请求节奏（超时与并发）」。首次试用只需配置「AI 连接」里的一种连接方式，不需要配置这些高级选项。

### 常见 AI 连接问题

| 现象 | 先检查 |
| --- | --- |
| AI 请求立刻失败 | 「自有密钥」：密钥是否填写并保存；「本地 AI 工具」：所选工具是否已安装并登录（可点「检测连接与模型」）；「n0vel 免费账号」：是否已登录、免费额度是否已用完 |
| 连接超时 | 接口地址是否可达（可在浏览器直接访问试一下）；公司网络是否需要代理 |
| 提示模型不存在 | 模型字段是否和服务商后台的模型 ID 完全一致，注意大小写 |
| 请求成功但返回空 | 接口地址路径是否正确，部分服务不需要 `/v1` 后缀 |
| 生成内容质量差 | 模型是否支持中文；是否使用了过小的模型；角色/世界观资料是否已填写 |

## 数据与隐私

- **本地优先**：所有项目资料（角色、世界观、场景、正文、版本）保存在本机 SQLite 数据库中。
- **AI 请求**：使用 AI 功能时，应用会将请求提示词和必要上下文（角色资料、世界观规则、场景摘要、相关正文片段）发送给你选择的模型服务（自有密钥）、本地 AI 工具或 n0vel 免费账号服务。
- **不发送的内容**：未参与当前请求的项目资料不会被发送。
- **密钥存储**：API key 保存在本地应用配置中，并仅在调用你配置的模型服务时作为认证信息使用。

选择模型服务时，建议了解服务商的数据处理政策。

## 已知限制

- 桌面安装包目前提供 macOS（Apple Silicon）、Windows（x64）和 Linux（Debian / Ubuntu，amd64）；其他平台需要从源码运行。
- Web / Chrome 端暂不可用（sqlite3 dart:ffi 限制）。
- AI 对话不会直接覆盖正文；作者明确要求改写示例、补写片段或展开大纲时，AI 可以在对话里给出参考文本，由作者决定是否放进正文。「AI 批量修订」的改动要作者点「接受变更」才写回。章节目录里的「批量生成」会自动保存到对应章节，但不会覆盖作者已手动修改的正文。
- 运行中修改角色或世界观，当前进行中的 AI 任务可能仍使用启动时的快照；需要最新资料时重新发起生成。
- 「导入与导出」可以导入 `.zip`、文件夹或 `.md` / `.txt` 文件；导出默认为 Markdown 压缩包（`.zip`），「导出单文件」可选 Markdown（`.md`）、纯文本（`.txt`）或网页（`.html`）。暂不支持 Scrivener、Obsidian 等专用格式。

## 遇到问题？

1. 先查阅上方对应章节。
2. 如果是安装或启动问题：使用安装包时确认下载的文件与你的平台一致；从源码运行时确认 `flutter doctor` 全部通过。
3. 如果是 AI 相关问题：「自有密钥」可在「高级设置」→「多模型服务配置」里对额外模型服务点「测试连接」；「本地 AI 工具」可点「检测连接与模型」；「n0vel 免费账号」确认已登录且仍有免费额度。
4. 仍无法解决？请使用 [Author feedback issue 模板](https://github.com/changw98ic/n0vel/issues/new?template=author-feedback.yml) 反馈，我们会跟进。

---

本文档为推广文档/元数据，不涉及应用代码变更。CI 流水线通常只覆盖 lib/ 和 test/ 路径，本文档变更不会触发 CI 运行。
